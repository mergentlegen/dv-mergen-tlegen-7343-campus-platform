#!/bin/bash
# Deploy from zero: everything above Terraform, on a freshly applied node.
#   0. terraform -chdir=terraform apply           (VPC, node with k3s via user data, ECR, S3, IAM, SSM placeholders)
#   1. the owner sets the real SSM values         (see README "Deploy from zero"; this script checks it)
#   2. ops/bootstrap.sh                            (this script)
#
# usage: ops/bootstrap.sh
# Steps: wait for SSM + k3s → kubeconfig via SSM + API tunnel → Helm: External Secrets, kube-prometheus-stack,
# Fluent Bit → GitHub variables NODE_INSTANCE_ID/APP_URL → CD workflow (builds the image, deploys k8s/)
# → MySQL roles/policy job → restart app → ops/healthcheck.sh
# exit: 0 healthy | 1 a step failed | 2 usage | 3 missing tool / AWS access / secrets not set
set -euo pipefail
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$SELF")"
# shellcheck source=ops/lib.sh
. ./lib.sh

[ $# -eq 0 ] || { sed -n '2,13p' "$SELF" | sed 's/^# \{0,1\}//'; exit 2; }
need kubectl helm gh
need_aws
REPO=mergentlegen/dv-mergen-tlegen-7343-campus-platform
KUBECONFIG_FILE="$HOME/.kube/$PREFIX.yaml"
LOCAL_PORT=16443

log "node $NODE_INSTANCE_ID, $APP_URL"

# 1. secrets must be real values (Terraform creates version 1 = placeholder)
placeholders=$(aws ssm describe-parameters --parameter-filters "Key=Name,Option=BeginsWith,Values=/$PREFIX/" \
  --query 'Parameters[?Version==`1`].Name' --output text)
[ -z "$placeholders" ] || { echo "SSM parameters still hold placeholders: $placeholders" >&2; exit 3; }

# 2. node reachable over SSM and k3s ready
for _ in $(seq 1 60); do
  [ "$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$NODE_INSTANCE_ID" \
      --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null)" = Online ] && break
  sleep 10
done
log "waiting for k3s"
node_run 900 "until kubectl get nodes 2>/dev/null | grep -q ' Ready'; do sleep 5; done" "kubectl get nodes -o wide" \
  || fail "k3s not ready"

# 3. kubeconfig (stays in ~/.kube, mode 0600) and the API tunnel through SSM (6443 is never opened)
mkdir -p "$HOME/.kube"
( umask 077; node_run 60 "cat /etc/rancher/k3s/k3s.yaml" \
  | sed -e "s#https://127.0.0.1:6443#https://127.0.0.1:$LOCAL_PORT#" -e "s#: default\$#: $PREFIX#" > "$KUBECONFIG_FILE" )
export KUBECONFIG=$KUBECONFIG_FILE
aws ssm start-session --target "$NODE_INSTANCE_ID" --document-name AWS-StartPortForwardingSession \
  --parameters "portNumber=6443,localPortNumber=$LOCAL_PORT" >/dev/null 2>&1 &
tunnel=$!
trap 'kill $tunnel 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do kubectl get --raw /readyz >/dev/null 2>&1 && break; sleep 2; done
kubectl get --raw /readyz >/dev/null || fail "API tunnel not working"
log "kubectl through the SSM tunnel works"

# 4. platform components (versions pinned, values from git)
helm repo add external-secrets https://charts.external-secrets.io >/dev/null 2>&1 || true
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null 2>&1 || true
helm repo add fluent https://fluent.github.io/helm-charts >/dev/null 2>&1 || true
helm repo update >/dev/null
helm upgrade --install "$PREFIX-eso" external-secrets/external-secrets --version 2.15.0 \
  -n "$PREFIX-eso" --create-namespace -f ../k8s/platform/external-secrets-values.yaml --wait --timeout 10m
# Grafana waits for its admin Secret, which ESO creates once k8s/monitoring/ is applied by the CD
helm upgrade --install "$PREFIX-monitoring" prometheus-community/kube-prometheus-stack --version 96.3.1 \
  -n "$PREFIX-monitoring" --create-namespace -f ../k8s/monitoring/kube-prometheus-stack-values.yaml --timeout 10m
helm upgrade --install "$PREFIX-logging" fluent/fluent-bit --version 0.59.0 \
  -n "$PREFIX-logging" --create-namespace -f ../k8s/logging/fluent-bit-values.yaml --wait --timeout 10m
log "helm releases installed"

# 5. CD targets the new node
gh variable set NODE_INSTANCE_ID -R "$REPO" --body "$NODE_INSTANCE_ID"
gh variable set APP_URL -R "$REPO" --body "$APP_URL"

# 6. app + MySQL + monitoring objects through the normal pipeline (image built and tagged with the SHA)
started=$(date -u +%Y-%m-%dT%H:%M:%SZ)
gh workflow run cd.yml -R "$REPO" --ref main
run=""
for _ in $(seq 1 30); do
  run=$(gh run list -R "$REPO" --workflow cd.yml --event workflow_dispatch --limit 5 --json databaseId,createdAt \
    --jq "[.[] | select(.createdAt >= \"$started\")][0].databaseId // empty")
  [ -n "$run" ] && break
  sleep 5
done
[ -n "$run" ] || fail "CD run did not start"
log "CD run https://github.com/$REPO/actions/runs/$run"
gh run watch "$run" -R "$REPO" --interval 15 --exit-status >/dev/null || fail "CD run $run failed"

# 7. MySQL roles, users and validate_password (the image created only root + app_rw on first boot)
kubectl -n "$NS" rollout status "sts/$PREFIX-mysql" --timeout=600s
for job in mysql-init-job mysql-discard-old-passwords-job; do
  j=$(kubectl create -f "../k8s/jobs/$job.yaml" -o name)
  kubectl -n "$NS" wait --for=condition=complete "$j" --timeout=300s || { kubectl -n "$NS" logs "$j"; fail "$job failed"; }
done
kubectl -n "$NS" rollout restart "deploy/$PREFIX-app" "deploy/$PREFIX-mysql-exporter"
kubectl -n "$NS" rollout status "deploy/$PREFIX-app" --timeout=300s
kubectl -n "$PREFIX-monitoring" rollout status "deploy/$PREFIX-monitoring-grafana" --timeout=300s

log "platform deployed. Next: restore data (ops/restore.sh --key <backup> --target campus --yes), then ops/backup.sh"
# full healthcheck also wants a backup younger than 26 h, which a fresh bucket does not have yet
./healthcheck.sh --http-only
