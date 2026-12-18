#!/bin/bash
# Find one request in the central logs (CloudWatch Logs Insights) by its request_id,
# the value of the X-Request-Id response header.
#
# usage: ops/find-request.sh <request_id> [minutes-back, default 60]
#   example: id=$(curl -si "$APP_URL/api/routes" | awk -F': ' 'tolower($1)=="x-request-id"{print $2}' | tr -d '\r')
#            sleep 20; ops/find-request.sh "$id"
# exit: 0 found | 1 not found | 2 usage | 3 missing tool / AWS access
set -euo pipefail
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$SELF")"
# shellcheck source=ops/lib.sh
. ./lib.sh

usage() { sed -n '2,8p' "$SELF" | sed 's/^# \{0,1\}//'; exit 2; }
[ $# -ge 1 ] && [ $# -le 2 ] || usage
id=$1; minutes=${2:-60}
[[ "$id" =~ ^[A-Za-z0-9-]{6,64}$ ]] || usage
[[ "$minutes" =~ ^[0-9]+$ ]] || usage
need_aws

group=$PREFIX-k8s-containers
query="fields @timestamp, kubernetes.pod_name as pod, level, msg, method, path, status, duration_ms | filter request_id = \"$id\" | sort @timestamp desc"
now=$(date +%s)
log "Logs Insights on $group, last $minutes min:"
echo "  $query"
qid=$(aws logs start-query --log-group-name "$group" --start-time $((now - minutes * 60)) --end-time $((now + 60)) \
  --query-string "$query" --query queryId --output text)
for _ in $(seq 1 30); do
  res=$(aws logs get-query-results --query-id "$qid" --output json)
  [ "$(jq -r .status <<<"$res")" = Complete ] && break
  sleep 2
done
n=$(jq -r '.results | length' <<<"$res")
jq -r '.results[] | map({(.field): .value}) | add | del(.["@ptr"]) | to_entries | map("\(.key)=\(.value)") | join("  ")' <<<"$res"
[ "$n" -gt 0 ] || { log "not found (logs arrive in ~10-20 s; try again or widen the window)"; exit 1; }
log "OK $n record(s)"
