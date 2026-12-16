#!/bin/bash
# Last step of a password rotation: after every client uses the new password,
# drop the retained (old) passwords so they stop working.
set -euo pipefail
umask 077
: "${DB_HOST:?}" "${MYSQL_ROOT_PASSWORD:?}"
printf '[client]\nhost=%s\nuser=root\npassword=%s\n' "$DB_HOST" "$MYSQL_ROOT_PASSWORD" > /tmp/root.cnf
mysql --defaults-extra-file=/tmp/root.cnf -N -B <<'SQL'
ALTER USER 'admin'@'%' DISCARD OLD PASSWORD;
ALTER USER 'app_rw'@'%' DISCARD OLD PASSWORD;
ALTER USER 'app_ro'@'%' DISCARD OLD PASSWORD;
ALTER USER 'exporter'@'%' DISCARD OLD PASSWORD;
SELECT user, IF(JSON_EXTRACT(user_attributes, '$.additional_password') IS NULL, 'no old password', 'OLD PASSWORD STILL VALID')
  FROM mysql.user WHERE user IN ('admin', 'app_rw', 'app_ro', 'exporter') ORDER BY user;
SQL
echo "old passwords discarded"
