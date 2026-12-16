#!/bin/bash
# Step 2 of the backup (aws-cli image): upload to S3 with the node's instance role.
# The bucket's lifecycle rule deletes backups after 14 days (variant).
set -euo pipefail
: "${BUCKET:?}"
name=$(cat /backup/NAME)
aws s3 cp --only-show-errors "/backup/$name" "s3://$BUCKET/mysql/$name"
aws s3 cp --only-show-errors "/backup/$name.sha256" "s3://$BUCKET/mysql/$name.sha256"
aws s3api head-object --bucket "$BUCKET" --key "mysql/$name" --query '{key:`'"mysql/$name"'`,bytes:ContentLength,sse:ServerSideEncryption}' --output text
echo "backup uploaded: s3://$BUCKET/mysql/$name"
