#!/bin/bash
# Runs ON the k3s node as root, started by GitHub Actions through SSM Run Command
# (no SSH, no open 6443). Deploys the manifests of one exact commit with one image tag.
#
# usage: deploy-on-node.sh <git-sha-40> <image-tag>
#   image-tag: short git SHA (deploy from main) or semver (release from a v* tag)
# exit codes: 0 deployed; 1 rollout failed (automatically rolled back); 2 usage error
set -euo pipefail

usage() { echo "usage: $0 <git-sha-40> <image-tag>" >&2; exit 2; }
[ $# -eq 2 ] || usage
SHA=$1 TAG=$2
[[ $SHA =~ ^[0-9a-f]{40}$ ]] || usage
[[ $TAG =~ ^[0-9A-Za-z][0-9A-Za-z._-]{0,63}$ ]] || usage
[ "$TAG" != latest ] || { echo "refusing to deploy the tag 'latest'" >&2; exit 2; }

REPO=mergentlegen/dv-mergen-tlegen-7343-campus-platform
NS=dv-mergen-tlegen-7343
DEPLOY=dv-mergen-tlegen-7343-app
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl -fsSL "https://codeload.github.com/$REPO/tar.gz/$SHA" | tar -xz -C "$work" --strip-components=1
cd "$work/k8s"

# The image tag and the version shown by /info come from the pipeline, never "latest".
sed -E -i "s/^(    newTag: ).*/\1\"$TAG\"/" kustomization.yaml
sed -E -i "/name: APP_VERSION$/{n;s/value: .*/value: \"$TAG\"/}; /name: GIT_SHA$/{n;s/value: .*/value: \"${SHA:0:7}\"/}" app-deployment.yaml
grep -q "newTag: \"$TAG\"" kustomization.yaml

echo "== deploying $TAG (commit ${SHA:0:7})"
# change-cause is copied into the new ReplicaSet -> visible in `kubectl rollout history`
kubectl -n "$NS" annotate deploy "$DEPLOY" --overwrite kubernetes.io/change-cause="cd: image $TAG, commit ${SHA:0:7}" >/dev/null 2>&1 || true
kubectl apply -k .
if kubectl get crd prometheusrules.monitoring.coreos.com >/dev/null 2>&1; then
  kubectl apply -k monitoring/
fi

if ! kubectl -n "$NS" rollout status "deploy/$DEPLOY" --timeout=300s; then
  echo "== rollout of $TAG failed: automatic rollback to the previous ReplicaSet" >&2
  kubectl -n "$NS" rollout undo "deploy/$DEPLOY"
  kubectl -n "$NS" annotate deploy "$DEPLOY" --overwrite kubernetes.io/change-cause="automatic rollback after failed $TAG" >/dev/null
  kubectl -n "$NS" rollout status "deploy/$DEPLOY" --timeout=300s || true
  exit 1
fi

echo "== deployed"
kubectl -n "$NS" get deploy "$DEPLOY" -o jsonpath='image={.spec.template.spec.containers[0].image} ready={.status.readyReplicas}/{.spec.replicas}{"\n"}'
kubectl -n "$NS" rollout history "deploy/$DEPLOY" | tail -4
