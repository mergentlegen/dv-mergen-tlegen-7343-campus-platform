#!/bin/bash
# Shared helpers for ops/*.sh. Sourced, not executed.
# Cluster commands run ON the node through SSM Run Command (no SSH, no open 6443),
# with the operator's AWS profile (default dv-mergen).
#
# Exit codes used by all ops scripts:
#   0 ok | 1 check / operation failed | 2 usage error | 3 missing tool or AWS access

export AWS_PROFILE="${AWS_PROFILE:-dv-mergen}"
export AWS_REGION="${AWS_REGION:-eu-central-1}"
PREFIX=dv-mergen-tlegen-7343
NS=$PREFIX
NODE_INSTANCE_ID="${NODE_INSTANCE_ID:-i-09b59c7bfc56fdf56}"
APP_URL="${APP_URL:-http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com}"
BACKUP_BUCKET="${BACKUP_BUCKET:-$PREFIX-db-backups}"

log()  { printf '%s %s\n' "$(date -u +%H:%M:%SZ)" "$*"; }
fail() { log "FAIL: $*" >&2; exit 1; }

need() {
  local t
  for t in "$@"; do command -v "$t" >/dev/null 2>&1 || { echo "missing tool: $t" >&2; exit 3; }; done
}

need_aws() {
  need aws jq
  aws sts get-caller-identity --query Arn --output text >/dev/null 2>&1 \
    || { echo "no AWS access with profile $AWS_PROFILE" >&2; exit 3; }
}

# node_run <timeout-seconds> <shell commands...>
# Runs the commands as root on the node (bash, KUBECONFIG set), prints stdout/stderr,
# returns 0 only if the remote commands succeeded.
node_run() {
  local timeout=$1; shift
  local script params cmd status out err
  script=$(printf '%s\n' 'set -euo pipefail' 'export KUBECONFIG=/etc/rancher/k3s/k3s.yaml' "$@")
  params=$(jq -nc --arg b64 "$(printf '%s' "$script" | base64 -w0)" --arg t "$timeout" \
    '{commands: ["echo \($b64) | base64 -d > /tmp/ops-$$.sh", "bash /tmp/ops-$$.sh; rc=$?; rm -f /tmp/ops-$$.sh; exit $rc"], executionTimeout: [$t]}')
  cmd=$(aws ssm send-command --instance-ids "$NODE_INSTANCE_ID" --document-name AWS-RunShellScript \
    --comment "$PREFIX ops" --parameters "$params" --query Command.CommandId --output text)
  status=Pending
  while :; do
    sleep 3
    status=$(aws ssm get-command-invocation --command-id "$cmd" --instance-id "$NODE_INSTANCE_ID" \
      --query Status --output text 2>/dev/null || echo Pending)
    case $status in Pending|InProgress|Delayed) ;; *) break ;; esac
  done
  out=$(aws ssm get-command-invocation --command-id "$cmd" --instance-id "$NODE_INSTANCE_ID" --query StandardOutputContent --output text)
  err=$(aws ssm get-command-invocation --command-id "$cmd" --instance-id "$NODE_INSTANCE_ID" --query StandardErrorContent --output text)
  [ -z "$out" ] || printf '%s\n' "$out"
  [ -z "$err" ] || [ "$err" = None ] || printf '%s\n' "$err" >&2
  [ "$status" = Success ]
}
