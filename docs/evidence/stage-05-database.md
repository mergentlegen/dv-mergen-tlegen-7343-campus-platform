# Stage 5 evidence — MySQL roles, password policy, backups, restore

Captured: 2026-12-16. Files: [`k8s/mysql-scripts/`](../../k8s/mysql-scripts/), [`k8s/mysql-backup-cronjob.yaml`](../../k8s/mysql-backup-cronjob.yaml), [`k8s/jobs/`](../../k8s/jobs/). Passwords come from SSM via ESO and are never printed (option files with mode 0600 inside the pods).

## Roles, users and validate_password (Job `mysql-init`, idempotent)
Privileges are granted to roles; each user only holds one role as its default role.

| User | Role | Privileges |
|---|---|---|
| `admin` | `campus_admin` | ALL on `campus.*` and `campus_restore.*` (restore drills); nothing global |
| `app_rw` | `campus_rw` | SELECT, INSERT, UPDATE, DELETE, CREATE, INDEX on `campus.*` (CREATE/INDEX: the app creates its tables on an empty DB) |
| `app_ro` | `campus_ro` | SELECT on `campus.*` |

```
$ kubectl create -f k8s/jobs/mysql-init-job.yaml && kubectl logs job/<name>
validate_password component installed
== validate_password
validate_password.changed_characters_percentage	0
validate_password.check_user_name	ON
validate_password.dictionary_file	
validate_password.length	13
validate_password.mixed_case_count	1
validate_password.number_count	1
validate_password.policy	MEDIUM
validate_password.special_char_count	0
== grants
GRANT USAGE ON *.* TO `admin`@`%`
GRANT `campus_admin`@`%` TO `admin`@`%`
GRANT USAGE ON *.* TO `app_rw`@`%`
GRANT `campus_rw`@`%` TO `app_rw`@`%`
GRANT USAGE ON *.* TO `app_ro`@`%`
GRANT `campus_ro`@`%` TO `app_ro`@`%`
GRANT USAGE ON *.* TO `campus_admin`@`%`
GRANT ALL PRIVILEGES ON `campus`.* TO `campus_admin`@`%`
GRANT ALL PRIVILEGES ON `campus_restore`.* TO `campus_admin`@`%`
GRANT USAGE ON *.* TO `campus_rw`@`%`
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, INDEX ON `campus`.* TO `campus_rw`@`%`
GRANT USAGE ON *.* TO `campus_ro`@`%`
GRANT SELECT ON `campus`.* TO `campus_ro`@`%`
mysql init done
```

## Least privilege proof (each statement run as that user from a pod in the cluster)
```
## app_ro (role campus_ro: SELECT on campus.*)
app_ro  SELECT COUNT(*) FROM campus.routes                             -> OK (2)
app_ro  INSERT INTO campus.routes(title,description,created_at) VALUES('x','x',NOW()) -> DENIED: INSERT command denied to user 'app_ro'@'10.42.0.36' for table 'routes'
app_ro  DELETE FROM campus.routes                                      -> DENIED: DELETE command denied to user 'app_ro'@'10.42.0.36' for table 'routes'
app_ro  SELECT COUNT(*) FROM mysql.user                                -> DENIED: SELECT command denied to user 'app_ro'@'10.42.0.36' for table 'user'
## app_rw (role campus_rw: SELECT/INSERT/UPDATE/DELETE/CREATE/INDEX on campus.*)
app_rw  INSERT INTO campus.routes(title,description,created_at) VALUES('Trolleybus 7: privilege test','tmp',NOW()) -> OK 
app_rw  UPDATE campus.routes SET description='tmp2' WHERE title='Trolleybus 7: privilege test' -> OK 
app_rw  DELETE FROM campus.routes WHERE title='Trolleybus 7: privilege test' -> OK 
app_rw  DROP TABLE campus.routes                                       -> DENIED: DROP command denied to user 'app_rw'@'10.42.0.36' for table 'routes'
app_rw  ALTER TABLE campus.routes ADD COLUMN x INT                     -> DENIED: ALTER command denied to user 'app_rw'@'10.42.0.36' for table 'routes'
app_rw  TRUNCATE TABLE campus.routes                                   -> DENIED: DROP command denied to user 'app_rw'@'10.42.0.36' for table 'routes'
app_rw  GRANT SELECT ON campus.* TO 'app_ro'@'%'                       -> DENIED: Access denied for user 'app_rw'@'%' to database 'campus'
app_rw  CREATE USER 'intruder'@'%' IDENTIFIED BY 'Intruder2026x'       -> DENIED: Access denied; you need (at least one of) the CREATE USER privilege(s) for this operation
app_rw  SELECT COUNT(*) FROM mysql.user                                -> DENIED: SELECT command denied to user 'app_rw'@'10.42.0.36' for table 'user'
app_rw  CREATE DATABASE other_db                                       -> DENIED: Access denied for user 'app_rw'@'%' to database 'other_db'
## admin (role campus_admin: ALL on campus.* and campus_restore.*, nothing global)
admin   CREATE TABLE campus.admin_probe(id INT); DROP TABLE campus.admin_probe -> OK 
admin   SELECT COUNT(*) FROM mysql.user                                -> DENIED: SELECT command denied to user 'admin'@'10.42.0.36' for table 'user'
admin   CREATE USER 'intruder'@'%' IDENTIFIED BY 'Intruder2026x'       -> DENIED: Access denied; you need (at least one of) the CREATE USER privilege(s) for this operation
admin   CREATE DATABASE other_db                                       -> DENIED: Access denied for user 'admin'@'%' to database 'other_db'
admin   SET GLOBAL max_connections = 500                               -> DENIED: Access denied; you need (at least one of) the SUPER or SYSTEM_VARIABLES_ADMIN privilege(s) for this operation
```

## validate_password: same rule as the app and CI (min 13, upper+lower+digit, symbol not required)
```
## validate_password (variant: length >= 13, symbol not required), checked as root
root    CREATE USER 'pw_probe'@'localhost' IDENTIFIED BY 'Tram12Route4' -> DENIED: Your password does not satisfy the current policy requirements
root    CREATE USER 'pw_probe'@'localhost' IDENTIFIED BY 'tram12route45' -> DENIED: Your password does not satisfy the current policy requirements
root    CREATE USER 'pw_probe'@'localhost' IDENTIFIED BY 'TRAM12ROUTE45' -> DENIED: Your password does not satisfy the current policy requirements
root    CREATE USER 'pw_probe'@'localhost' IDENTIFIED BY 'TramRouteBusX' -> DENIED: Your password does not satisfy the current policy requirements
root    CREATE USER 'pw_probe'@'localhost' IDENTIFIED BY 'Tram12Route45' -> OK 
root    CREATE USER 'pw_probe'@'localhost' IDENTIFIED BY 'Metro7LineAlmaty2026' -> OK 
```

## NetworkPolicy: only labelled pods reach 3306 inside the cluster
```
# NetworkPolicy: pod WITHOUT label dv-mergen-tlegen-7343/db-access=true
$ kubectl run netpol-test --image=mysql:8.4.6 -- mysqladmin ping -h dv-mergen-tlegen-7343-mysql --connect-timeout=5
mysqladmin: connect to server at 'dv-mergen-tlegen-7343-mysql' failed
error: 'Can't connect to MySQL server on 'dv-mergen-tlegen-7343-mysql:3306' (111)'
Check that mysqld is running on dv-mergen-tlegen-7343-mysql and that the port is 3306.
You can check this by doing 'telnet dv-mergen-tlegen-7343-mysql 3306'
exit code: 1
# same pod WITH the label
mysqladmin: connect to server at 'dv-mergen-tlegen-7343-mysql' failed
error: 'Access denied for user 'root'@'10.42.0.38' (using password: NO)'
exit code: 0
```
"Access denied (using password: NO)" in the second case means the TCP connection was accepted: only the label differs.

## Scheduled backup to S3 (CronJob `26 2 * * *` UTC) — run on demand from the CronJob
```
$ kubectl get cronjob
NAME                                 SCHEDULE     TIMEZONE   SUSPEND   ACTIVE   LAST SCHEDULE   AGE
dv-mergen-tlegen-7343-mysql-backup   26 2 * * *   Etc/UTC    False     0        <none>          3m47s

$ kubectl create job --from=cronjob/dv-mergen-tlegen-7343-mysql-backup dv-mergen-tlegen-7343-mysql-backup-manual-1
job.batch/dv-mergen-tlegen-7343-mysql-backup-manual-1 created
job.batch/dv-mergen-tlegen-7343-mysql-backup-manual-1 condition met
$ kubectl logs job/... -c dump
dump ok: campus-20261216T084753Z.sql.gz 943 bytes
$ kubectl logs job/... -c upload
943	mysql/campus-20261216T084753Z.sql.gz	AES256
backup uploaded: s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-20261216T084753Z.sql.gz

$ aws s3 ls s3://dv-mergen-tlegen-7343-db-backups/mysql/
2026-12-16 13:48:09        943 campus-20261216T084753Z.sql.gz
2026-12-16 13:48:12         97 campus-20261216T084753Z.sql.gz.sha256
```
Retention: S3 lifecycle rule `expire-backups-after-14-days` on `dv-mergen-tlegen-7343-db-backups` (Terraform, stage 3). The node role can Put/Get/List but not Delete backups.

## Restore test from S3 (checksum verified, then table-by-table comparison)
Default target `campus_restore` makes the drill non-destructive; a real restore sets `TARGET_DB=campus`.
```
$ kubectl create -f k8s/jobs/mysql-restore-job.yaml   # BACKUP_KEY=latest, TARGET_DB=campus_restore
job.batch/dv-mergen-tlegen-7343-mysql-restore-pmjlz created
job.batch/dv-mergen-tlegen-7343-mysql-restore-pmjlz condition met
$ kubectl logs job.batch/dv-mergen-tlegen-7343-mysql-restore-pmjlz -c fetch
campus-20261216T084753Z.sql.gz: OK
fetched s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-20261216T084753Z.sql.gz
$ kubectl logs job.batch/dv-mergen-tlegen-7343-mysql-restore-pmjlz -c load
restored campus-20261216T084753Z.sql.gz into campus_restore in 0s
table          rows_src   rows_dst   checksum_src   checksum_dst
routes                2          2      367458060      367458060
```
Rows and `CHECKSUM TABLE` of the restored copy are identical to the live table.
