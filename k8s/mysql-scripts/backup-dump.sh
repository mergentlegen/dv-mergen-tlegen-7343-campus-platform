#!/bin/bash
# Step 1 of the backup (mysql image): consistent logical dump of `campus` as admin.
set -euo pipefail
umask 077
: "${DB_HOST:?}" "${MYSQL_ADMIN_PASSWORD:?}"
printf '[client]\nhost=%s\nuser=admin\npassword=%s\n' "$DB_HOST" "$MYSQL_ADMIN_PASSWORD" > /tmp/admin.cnf
name="campus-$(date -u +%Y%m%dT%H%M%SZ).sql.gz"
mysqldump --defaults-extra-file=/tmp/admin.cnf --single-transaction --no-tablespaces \
  --routines --triggers --set-gtid-purged=OFF campus | gzip -9 > "/backup/$name"
( cd /backup && sha256sum "$name" > "$name.sha256" )
echo "$name" > /backup/NAME
echo "dump ok: $name $(stat -c %s "/backup/$name") bytes"
