#!/bin/bash
# Health of the dv-mergen-tlegen-7343 platform.
#
# usage: ops/healthcheck.sh [--http-only] [--url URL]
#   default: HTTP checks + cluster checks via SSM + age of the last backup in S3
#   --http-only: only the public HTTP checks (used by the scheduled GitHub workflow)
#   the URL comes from --url, $APP_URL or the running instance (AWS lookup)
# exit: 0 healthy | 1 a check failed | 2 usage | 3 missing tool / AWS access
set -euo pipefail
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$SELF")"
# shellcheck source=ops/lib.sh
. ./lib.sh

usage() { sed -n '2,9p' "$SELF" | sed 's/^# \{0,1\}//'; exit 2; }
HTTP_ONLY=0
while [ $# -gt 0 ]; do
  case $1 in
    --http-only) HTTP_ONLY=1 ;;
    --url) [ $# -ge 2 ] || usage; APP_URL=$2; shift ;;
    -h|--help) usage ;;
    *) echo "unknown argument: $1" >&2; usage ;;
  esac
  shift
done
need curl jq
[ -n "$APP_URL" ] || need_aws # looks up the URL of the running node

failed=0
check() { # check <name> <command...>
  local name=$1; shift
  if out=$("$@" 2>&1); then log "OK   $name ${out:+- $out}"; else log "FAIL $name ${out:+- $out}"; failed=1; fi
}

http_json() { curl -fsS --max-time 10 "$APP_URL$1"; }
c_healthz() { http_json /healthz >/dev/null; }
c_readyz()  { local r; r=$(http_json /readyz) && echo "$r" | jq -e '.ready == true' >/dev/null && echo "$r" | jq -c .checks; }
c_info()    { http_json /info | jq -r '"version=\(.version) db=\(.db_engine) storage=\(.storage_backend)"'; }
c_latency() {
  local t; t=$(curl -fsS -o /dev/null --max-time 10 -w '%{time_total}' "$APP_URL/api/routes") || return 1
  awk -v t="$t" 'BEGIN { ms = t * 1000; printf "GET /api/routes %.0f ms (limit 500)\n", ms; exit (ms > 500) }'
}

log "healthcheck $APP_URL"
check "liveness  /healthz" c_healthz
check "readiness /readyz" c_readyz
check "version   /info" c_info
check "latency   /api/routes" c_latency

if [ "$HTTP_ONLY" = 0 ]; then
  need_aws
  c_cluster() {
    node_run 120 \
      "kubectl get nodes --no-headers | awk '{print \"node \" \$1 \" \" \$2}'" \
      "kubectl -n $NS get deploy $PREFIX-app -o jsonpath='app ready {.status.readyReplicas}/{.spec.replicas}{\"\n\"}'" \
      "test \"\$(kubectl -n $NS get deploy $PREFIX-app -o jsonpath='{.status.readyReplicas}')\" -ge 2" \
      "kubectl -n $NS get sts $PREFIX-mysql -o jsonpath='mysql ready {.status.readyReplicas}/{.spec.replicas}{\"\n\"}'" \
      "test \"\$(kubectl -n $NS get sts $PREFIX-mysql -o jsonpath='{.status.readyReplicas}')\" = 1" \
      "bad=\$(kubectl get pods -A --no-headers | grep -vE 'Running|Completed' || true); [ -z \"\$bad\" ] || { echo \"pods not running:\"; echo \"\$bad\"; exit 1; }" \
      | tr '\n' ' '
  }
  c_backup() {
    local last age
    last=$(aws s3api list-objects-v2 --bucket "$BACKUP_BUCKET" --prefix mysql/campus- \
      --query 'sort_by(Contents[?ends_with(Key, `.sql.gz`)], &LastModified)[-1].[Key,LastModified]' --output text)
    [ "$last" != None ] || { echo "no backups"; return 1; }
    age=$(( ($(date +%s) - $(date -d "$(echo "$last" | cut -f2)" +%s)) / 3600 ))
    echo "last $(echo "$last" | cut -f1) (${age} h ago, limit 26 h)"
    [ "$age" -le 26 ]
  }
  check "cluster   (via SSM)" c_cluster
  check "backup    s3://$BACKUP_BUCKET" c_backup
fi

if [ "$failed" = 0 ]; then log "HEALTHY"; else log "UNHEALTHY"; exit 1; fi
