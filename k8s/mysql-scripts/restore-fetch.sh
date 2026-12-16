#!/bin/bash
# Step 1 of the restore (aws-cli image): download a backup and verify its checksum.
# BACKUP_KEY=latest picks the newest object under mysql/.
set -euo pipefail
: "${BUCKET:?}" "${BACKUP_KEY:=latest}"
if [ "$BACKUP_KEY" = latest ]; then
  BACKUP_KEY=$(aws s3api list-objects-v2 --bucket "$BUCKET" --prefix mysql/campus- \
    --query 'sort_by(Contents[?ends_with(Key, `.sql.gz`)], &LastModified)[-1].Key' --output text)
fi
name=$(basename "$BACKUP_KEY")
aws s3 cp --only-show-errors "s3://$BUCKET/$BACKUP_KEY" "/backup/$name"
aws s3 cp --only-show-errors "s3://$BUCKET/$BACKUP_KEY.sha256" "/backup/$name.sha256"
( cd /backup && sha256sum -c "$name.sha256" )
echo "$name" > /backup/NAME
echo "fetched s3://$BUCKET/$BACKUP_KEY"
