#!/bin/bash
# Restore MySQL database `campus` from an S3 backup (Job k8s/jobs/mysql-restore-job.yaml).
#
# usage: ops/restore.sh [--key mysql/campus-<ts>.sql.gz | --key latest] [--target campus_restore | --target campus --yes]
#   default: --key latest --target campus_restore  (non-destructive drill + comparison with campus)
#   --target campus: REAL restore. Replaces the tables of the live database: the app is stopped
#                    during the restore and started again afterwards. Needs --yes.
# exit: 0 restored | 1 failed | 2 usage | 3 missing tool / AWS access
set -euo pipefail
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$SELF")"
# shellcheck source=ops/lib.sh
. ./lib.sh

usage() { sed -n '2,9p' "$SELF" | sed 's/^# \{0,1\}//'; exit 2; }
KEY=latest TARGET=campus_restore YES=0
while [ $# -gt 0 ]; do
  case $1 in
    --key) [ $# -ge 2 ] || usage; KEY=$2; shift ;;
    --target) [ $# -ge 2 ] || usage; TARGET=$2; shift ;;
    --yes) YES=1 ;;
    -h|--help) usage ;;
    *) echo "unknown argument: $1" >&2; usage ;;
  esac
  shift
done
case $TARGET in campus_restore) ;; campus) [ "$YES" = 1 ] || { echo "--target campus replaces live data: add --yes" >&2; exit 2; } ;; *) usage ;; esac
[[ $KEY == latest || $KEY =~ ^mysql/campus-[0-9]{8}T[0-9]{6}Z\.sql\.gz$ ]] || usage
need_aws
manifest=../k8s/jobs/mysql-restore-job.yaml
[ -f "$manifest" ] || { echo "missing $manifest" >&2; exit 3; }

if [ "$KEY" != latest ]; then
  aws s3api head-object --bucket "$BACKUP_BUCKET" --key "$KEY" >/dev/null 2>&1 || fail "no such backup s3://$BACKUP_BUCKET/$KEY"
fi
job_yaml=$(sed -E -e "s#(name: BACKUP_KEY, value: )[^ }]+#\1$KEY#" -e "s#(name: TARGET_DB, value: )[^ }]+#\1$TARGET#" "$manifest")
b64=$(printf '%s' "$job_yaml" | base64 -w0)

app=deploy/$PREFIX-app
pre=() post=()
if [ "$TARGET" = campus ]; then
  # app stopped so nobody writes while tables are replaced (the HPA stays idle at 0 replicas)
  pre=("kubectl -n $NS scale $app --replicas=0" "kubectl -n $NS wait --for=delete pod -l app.kubernetes.io/name=$PREFIX-app --timeout=120s || true")
  post=("kubectl -n $NS scale $app --replicas=2" "kubectl -n $NS rollout status $app --timeout=180s")
fi

log "restore $KEY -> $TARGET"
node_run 900 \
  "${pre[@]}" \
  "job=\$(echo $b64 | base64 -d | kubectl create -f - -o name)" \
  "echo \"\$job\"" \
  "ok=1; kubectl -n $NS wait --for=condition=complete \$job --timeout=600s || ok=0" \
  "kubectl -n $NS logs \$job -c fetch || true" \
  "kubectl -n $NS logs \$job -c load || true" \
  "${post[@]}" \
  "[ \$ok = 1 ]" \
  || fail "restore failed"
log "OK restored into $TARGET"
