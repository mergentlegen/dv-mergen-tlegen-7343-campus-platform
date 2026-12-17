#!/bin/bash
# Runs in GitHub Actions (OIDC role credentials). Sends deploy-on-node.sh to the node with
# SSM Run Command, waits for it and prints the node's output. Fails when the deploy fails.
#
# usage: ssm-deploy.sh <git-sha-40> <image-tag>
# env:   NODE_INSTANCE_ID, AWS_REGION
set -euo pipefail
[ $# -eq 2 ] || { echo "usage: $0 <git-sha-40> <image-tag>" >&2; exit 2; }
SHA=$1 TAG=$2
: "${NODE_INSTANCE_ID:?}" "${AWS_REGION:?}"
URL="https://raw.githubusercontent.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/$SHA/scripts/cd/deploy-on-node.sh"

# The SSM document runs /bin/sh (dash): only POSIX options here, the script itself runs in bash.
params=$(jq -nc --arg url "$URL" --arg sha "$SHA" --arg tag "$TAG" \
  '{commands: ["set -eu", "f=$(mktemp)", "curl -fsSL \($url) -o $f", "bash $f \($sha) \($tag)"], executionTimeout: ["900"]}')
cmd=$(aws ssm send-command --instance-ids "$NODE_INSTANCE_ID" --document-name AWS-RunShellScript \
  --comment "dv-mergen-tlegen-7343 deploy $TAG" --parameters "$params" --query Command.CommandId --output text)
echo "SSM command $cmd sent to $NODE_INSTANCE_ID"

status=Pending
for _ in $(seq 1 120); do
  sleep 5
  status=$(aws ssm get-command-invocation --command-id "$cmd" --instance-id "$NODE_INSTANCE_ID" --query Status --output text 2>/dev/null || echo Pending)
  case $status in Pending|InProgress|Delayed) ;; *) break ;; esac
done
aws ssm get-command-invocation --command-id "$cmd" --instance-id "$NODE_INSTANCE_ID" --query StandardOutputContent --output text
err=$(aws ssm get-command-invocation --command-id "$cmd" --instance-id "$NODE_INSTANCE_ID" --query StandardErrorContent --output text)
[ -z "$err" ] || [ "$err" = None ] || echo "$err" >&2
echo "SSM status: $status"
[ "$status" = Success ]
