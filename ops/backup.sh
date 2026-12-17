#!/bin/bash
# On-demand MySQL backup to S3, using the same Job as the nightly CronJob
# (CronJob dv-mergen-tlegen-7343-mysql-backup, "26 2 * * *" UTC, retention 14 days in S3).
#
# usage: ops/backup.sh
# exit: 0 backup uploaded and verified | 1 failed | 2 usage | 3 missing tool / AWS access
set -euo pipefail
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$SELF")"
# shellcheck source=ops/lib.sh
. ./lib.sh

[ $# -eq 0 ] || { sed -n '2,6p' "$SELF" | sed 's/^# \{0,1\}//'; exit 2; }
need_aws

job="$PREFIX-mysql-backup-manual-$(date -u +%Y%m%d%H%M%S)"
log "starting $job from the CronJob"
node_run 600 \
  "kubectl -n $NS create job --from=cronjob/$PREFIX-mysql-backup $job" \
  "kubectl -n $NS wait --for=condition=complete job/$job --timeout=480s || { kubectl -n $NS logs job/$job --all-containers --tail=20; exit 1; }" \
  "kubectl -n $NS logs job/$job -c dump" \
  "kubectl -n $NS logs job/$job -c upload" \
  || fail "backup job $job failed"

key=$(aws s3api list-objects-v2 --bucket "$BACKUP_BUCKET" --prefix mysql/campus- \
  --query 'sort_by(Contents[?ends_with(Key, `.sql.gz`)], &LastModified)[-1].Key' --output text)
size=$(aws s3api head-object --bucket "$BACKUP_BUCKET" --key "$key" --query ContentLength --output text)
aws s3api head-object --bucket "$BACKUP_BUCKET" --key "$key.sha256" >/dev/null || fail "checksum file missing for $key"
[ "$size" -gt 0 ] || fail "empty backup $key"
log "OK s3://$BACKUP_BUCKET/$key ($size bytes, sha256 alongside)"
