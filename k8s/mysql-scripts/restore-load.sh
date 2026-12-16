#!/bin/bash
# Step 2 of the restore (mysql image): load the dump into TARGET_DB as admin and compare
# every table with `campus` (row count + CHECKSUM TABLE).
# TARGET_DB=campus_restore (default) is a non-destructive drill; TARGET_DB=campus is a real restore.
set -euo pipefail
umask 077
: "${DB_HOST:?}" "${MYSQL_ADMIN_PASSWORD:?}" "${TARGET_DB:=campus_restore}"
printf '[client]\nhost=%s\nuser=admin\npassword=%s\n' "$DB_HOST" "$MYSQL_ADMIN_PASSWORD" > /tmp/admin.cnf
q() { mysql --defaults-extra-file=/tmp/admin.cnf -N -B "$@"; }
name=$(cat /backup/NAME)
q -e "CREATE DATABASE IF NOT EXISTS \`$TARGET_DB\`"
start=$(date +%s)
gunzip -c "/backup/$name" | q "$TARGET_DB"
echo "restored $name into $TARGET_DB in $(( $(date +%s) - start ))s"
printf '%-12s %10s %10s %14s %14s\n' table rows_src rows_dst checksum_src checksum_dst
for t in $(q -e "SELECT table_name FROM information_schema.tables WHERE table_schema='$TARGET_DB' ORDER BY 1"); do
  printf '%-12s %10s %10s %14s %14s\n' "$t" \
    "$(q -e "SELECT COUNT(*) FROM campus.\`$t\`")" "$(q -e "SELECT COUNT(*) FROM \`$TARGET_DB\`.\`$t\`")" \
    "$(q -e "CHECKSUM TABLE campus.\`$t\`" | cut -f2)" "$(q -e "CHECKSUM TABLE \`$TARGET_DB\`.\`$t\`" | cut -f2)"
done
