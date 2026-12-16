#!/bin/bash
# Idempotent MySQL setup, run as root by the dv-mergen-tlegen-7343-mysql-init Job:
#  - validate_password component with the variant policy (min 13, symbol not required)
#  - roles campus_admin / campus_rw / campus_ro and users admin / app_rw / app_ro
#  - (re)sets user passwords from the ESO-managed Secret -> re-running it applies a rotation;
#    the old password is retained until k8s/jobs/mysql-discard-old-passwords-job.yaml runs
# Passwords are never printed: they go to mysql through a 0600 option file and stdin.
set -euo pipefail
umask 077
: "${DB_HOST:?}" "${MYSQL_ROOT_PASSWORD:?}" "${MYSQL_ADMIN_PASSWORD:?}" "${MYSQL_APP_RW_PASSWORD:?}" "${MYSQL_APP_RO_PASSWORD:?}" "${MYSQL_EXPORTER_PASSWORD:?}"

cnf=/tmp/root.cnf
printf '[client]\nhost=%s\nuser=root\npassword=%s\n' "$DB_HOST" "$MYSQL_ROOT_PASSWORD" > "$cnf"
q() { mysql --defaults-extra-file="$cnf" -N -B "$@"; }

for _ in $(seq 1 60); do q -e 'SELECT 1' >/dev/null 2>&1 && break; sleep 2; done

if [ "$(q -e "SELECT COUNT(*) FROM mysql.component WHERE component_urn='file://component_validate_password'")" = 0 ]; then
  q -e "INSTALL COMPONENT 'file://component_validate_password'"
  echo "validate_password component installed"
fi

q <<SQL
-- Variant password policy: length >= 13, upper+lower case, a digit, no symbol required.
SET PERSIST validate_password.policy = 'MEDIUM';
SET PERSIST validate_password.length = 13;
SET PERSIST validate_password.mixed_case_count = 1;
SET PERSIST validate_password.number_count = 1;
SET PERSIST validate_password.special_char_count = 0;
SET PERSIST validate_password.check_user_name = ON;

CREATE DATABASE IF NOT EXISTS campus;

-- Roles carry the privileges; users only get a role (reset every run -> exact grants).
CREATE ROLE IF NOT EXISTS 'campus_admin', 'campus_rw', 'campus_ro', 'campus_monitor';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'campus_admin', 'campus_rw', 'campus_ro', 'campus_monitor';
-- admin: owns the app schema, used for backups and restores (campus_restore = restore drills)
GRANT ALL PRIVILEGES ON campus.* TO 'campus_admin';
GRANT ALL PRIVILEGES ON campus_restore.* TO 'campus_admin';
-- app_rw: data read/write; CREATE/INDEX only because the app creates its tables on an empty DB.
-- No DROP, ALTER, GRANT, user management or access to other databases.
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, INDEX ON campus.* TO 'campus_rw';
-- app_ro: read only (reporting, debugging)
GRANT SELECT ON campus.* TO 'campus_ro';
-- exporter (mysqld-exporter): server status only, no access to application data
GRANT PROCESS, REPLICATION CLIENT ON *.* TO 'campus_monitor';
GRANT SELECT ON performance_schema.* TO 'campus_monitor';

-- Rotation without downtime (MySQL dual passwords): the new password becomes primary and
-- the previous one stays valid until discard-old-passwords.sh runs after the app rollout.
CREATE USER IF NOT EXISTS 'admin'@'%' IDENTIFIED BY '${MYSQL_ADMIN_PASSWORD}';
CREATE USER IF NOT EXISTS 'app_rw'@'%' IDENTIFIED BY '${MYSQL_APP_RW_PASSWORD}';
CREATE USER IF NOT EXISTS 'app_ro'@'%' IDENTIFIED BY '${MYSQL_APP_RO_PASSWORD}';
CREATE USER IF NOT EXISTS 'exporter'@'%' IDENTIFIED BY '${MYSQL_EXPORTER_PASSWORD}' WITH MAX_USER_CONNECTIONS 3;
ALTER USER 'admin'@'%' IDENTIFIED BY '${MYSQL_ADMIN_PASSWORD}' RETAIN CURRENT PASSWORD;
ALTER USER 'app_rw'@'%' IDENTIFIED BY '${MYSQL_APP_RW_PASSWORD}' RETAIN CURRENT PASSWORD;
ALTER USER 'app_ro'@'%' IDENTIFIED BY '${MYSQL_APP_RO_PASSWORD}' RETAIN CURRENT PASSWORD;
ALTER USER 'exporter'@'%' IDENTIFIED BY '${MYSQL_EXPORTER_PASSWORD}' RETAIN CURRENT PASSWORD;

-- Drop any direct grant (e.g. ALL on campus given to MYSQL_USER by the image on first boot).
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'admin'@'%', 'app_rw'@'%', 'app_ro'@'%', 'exporter'@'%';
GRANT 'campus_admin' TO 'admin'@'%';
GRANT 'campus_rw' TO 'app_rw'@'%';
GRANT 'campus_ro' TO 'app_ro'@'%';
GRANT 'campus_monitor' TO 'exporter'@'%';
SET DEFAULT ROLE 'campus_admin' TO 'admin'@'%';
SET DEFAULT ROLE 'campus_rw' TO 'app_rw'@'%';
SET DEFAULT ROLE 'campus_ro' TO 'app_ro'@'%';
SET DEFAULT ROLE 'campus_monitor' TO 'exporter'@'%';
SQL

echo "== validate_password"
q -e "SHOW VARIABLES LIKE 'validate_password.%'"
echo "== grants"
q -e "SHOW GRANTS FOR 'admin'@'%'; SHOW GRANTS FOR 'app_rw'@'%'; SHOW GRANTS FOR 'app_ro'@'%'; SHOW GRANTS FOR 'exporter'@'%';"
q -e "SHOW GRANTS FOR 'campus_admin'; SHOW GRANTS FOR 'campus_rw'; SHOW GRANTS FOR 'campus_ro'; SHOW GRANTS FOR 'campus_monitor';"
echo "mysql init done"
