# Stage 10 evidence — ops scripts, schedules, troubleshooting

Captured: 2026-12-17. Scripts: [`ops/`](../../ops/). Docs: the "Operations" and "Troubleshooting" sections in the [README](../../README.md). They run from the operator laptop with AWS profile `dv-mergen`, and cluster commands go through SSM Run Command (`ops/lib.sh: node_run`). Every script uses `set -euo pipefail`. Exit codes: 0 ok · 1 failed · 2 usage · 3 missing tool/AWS access.

## Schedules
- **Backup**: CronJob `26 2 * * *` UTC. The first scheduled run happened on its own tonight; `ops/healthcheck.sh` showed `last mysql/campus-20261217T022601Z.sql.gz (6 h ago)` (below).
- **External health check**: `.github/workflows/healthcheck.yml`, hourly at `:17`, `ops/healthcheck.sh --http-only`.
- **Alerts**: Prometheus rules every 30 s (stage 7).

## Exit codes
```
## exit codes on bad input
$ ops/healthcheck.sh --bogus
exit code: 2 (unknown argument: --bogusHealth of the dv-mergen-tlegen-7343 platform.)
$ ops/backup.sh extra
exit code: 2 (On-demand MySQL backup to S3, using the same Job as the nightly CronJob)
$ ops/restore.sh --target campus
exit code: 2 (--target campus replaces live data: add --yes)
$ ops/restore.sh --key ../etc/passwd
exit code: 2 (Restore MySQL database `campus` from an S3 backup (Job k8s/jobs/mysql-restore-job.yaml).)
$ AWS_PROFILE=does-not-exist ops/backup.sh
exit code: 3 (no AWS access with profile does-not-exist)
$ ops/healthcheck.sh --http-only --url http://127.0.0.1:9   # nothing listens there
  09:14:34Z healthcheck http://127.0.0.1:9
  09:14:34Z FAIL liveness  /healthz - curl: (7) Failed to connect to 127.0.0.1 port 9 after 0 ms: Couldn't connect to server
  09:14:34Z FAIL readiness /readyz - curl: (7) Failed to connect to 127.0.0.1 port 9 after 0 ms: Couldn't connect to server
  09:14:34Z FAIL version   /info - curl: (7) Failed to connect to 127.0.0.1 port 9 after 0 ms: Couldn't connect to server
  09:14:34Z FAIL latency   /api/routes - curl: (7) Failed to connect to 127.0.0.1 port 9 after 0 ms: Couldn't connect to server
  09:14:34Z UNHEALTHY
exit code: 1
```

## `ops/healthcheck.sh` (full mode)
```
09:14:13Z healthcheck http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com
09:14:14Z OK   liveness  /healthz 
09:14:14Z OK   readiness /readyz - {"db":true,"storage":true}
09:14:14Z OK   version   /info - version=09e5552 db=mysql storage=s3
09:14:14Z OK   latency   /api/routes - GET /api/routes 191 ms (limit 500)
09:14:22Z OK   cluster   (via SSM) - node dv-mergen-tlegen-7343-k3s-node-1 Ready app ready 2/2 mysql ready 1/1 
09:14:23Z OK   backup    s3://dv-mergen-tlegen-7343-db-backups - last mysql/campus-20261217T022601Z.sql.gz (6 h ago, limit 26 h)
09:14:23Z HEALTHY
exit code: 0
```

## `ops/backup.sh` and the non-destructive `ops/restore.sh` drill
```
$ ops/backup.sh
09:14:41Z starting dv-mergen-tlegen-7343-mysql-backup-manual-20261217091441 from the CronJob
job.batch/dv-mergen-tlegen-7343-mysql-backup-manual-20261217091441 created
job.batch/dv-mergen-tlegen-7343-mysql-backup-manual-20261217091441 condition met
dump ok: campus-20261217T091443Z.sql.gz 976 bytes
976	mysql/campus-20261217T091443Z.sql.gz	AES256
backup uploaded: s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-20261217T091443Z.sql.gz
09:15:03Z OK s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-20261217T091443Z.sql.gz (976 bytes, sha256 alongside)
exit code: 0

$ ops/restore.sh   # latest backup -> campus_restore, compared with campus
09:15:04Z restore latest -> campus_restore
job.batch/dv-mergen-tlegen-7343-mysql-restore-kxntj
job.batch/dv-mergen-tlegen-7343-mysql-restore-kxntj condition met
campus-20261217T091443Z.sql.gz: OK
fetched s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-20261217T091443Z.sql.gz
restored campus-20261217T091443Z.sql.gz into campus_restore in 0s
table          rows_src   rows_dst   checksum_src   checksum_dst
routes                3          3     3481535508     3481535508
09:15:28Z OK restored into campus_restore
exit code: 0
```

## Restore into the live database after a simulated data loss (approved by the owner)
```

## 1. state before
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes | jq '[.[]|{id,title,attachment_name}]'
[{"id":1,"title":"Bus 12: Airport - Center","attachment_name":"timetable.txt"},{"id":2,"title":"Tram 4: Station - University","attachment_name":null},{"id":5,"title":"Metro 1: Raiymbek - Alatau","attachment_name":null}]

## 2. fresh backup
$ ops/backup.sh
dump ok: campus-20261217T091740Z.sql.gz 977 bytes
09:18:01Z OK s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-20261217T091740Z.sql.gz (977 bytes, sha256 alongside)
exit code: 0

## 3. simulated incident: every route deleted through the API
$ curl -X DELETE http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes/1 -> 204
$ curl -X DELETE http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes/2 -> 204
$ curl -X DELETE http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes/5 -> 204
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes
[]

## 4. restore mysql/campus-20261217T091740Z.sql.gz into campus
$ ops/restore.sh --key mysql/campus-20261217T091740Z.sql.gz --target campus --yes
09:18:08Z restore mysql/campus-20261217T091740Z.sql.gz -> campus
deployment.apps/dv-mergen-tlegen-7343-app scaled
pod/dv-mergen-tlegen-7343-app-67d5df744f-5ksr4 condition met
pod/dv-mergen-tlegen-7343-app-67d5df744f-l9c6z condition met
job.batch/dv-mergen-tlegen-7343-mysql-restore-jjkp5
job.batch/dv-mergen-tlegen-7343-mysql-restore-jjkp5 condition met
campus-20261217T091740Z.sql.gz: OK
fetched s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-20261217T091740Z.sql.gz
restored campus-20261217T091740Z.sql.gz into campus in 1s
table          rows_src   rows_dst   checksum_src   checksum_dst
routes                3          3     3481535508     3481535508
deployment.apps/dv-mergen-tlegen-7343-app scaled
Waiting for deployment "dv-mergen-tlegen-7343-app" rollout to finish: 0 of 2 updated replicas are available...
Waiting for deployment "dv-mergen-tlegen-7343-app" rollout to finish: 0 of 2 updated replicas are available...
Waiting for deployment "dv-mergen-tlegen-7343-app" rollout to finish: 0 of 2 updated replicas are available...
deployment "dv-mergen-tlegen-7343-app" successfully rolled out
09:18:46Z OK restored into campus
exit code: 0

## 5. state after
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes | jq '[.[]|{id,title,attachment_name}]'
[{"id":1,"title":"Bus 12: Airport - Center","attachment_name":"timetable.txt"},{"id":2,"title":"Tram 4: Station - University","attachment_name":null},{"id":5,"title":"Metro 1: Raiymbek - Alatau","attachment_name":null}]
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes/1/attachment   # attachment metadata restored, file still in S3
Mon-Fri 06:00-23:00

$ ops/healthcheck.sh
09:18:47Z healthcheck http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com
09:18:47Z OK   liveness  /healthz 
09:18:47Z OK   readiness /readyz - {"db":true,"storage":true}
09:18:48Z OK   version   /info - version=09e5552 db=mysql storage=s3
09:18:48Z OK   latency   /api/routes - GET /api/routes 498 ms (limit 500)
09:18:56Z OK   cluster   (via SSM) - node dv-mergen-tlegen-7343-k3s-node-1 Ready app ready 2/2 mysql ready 1/1 
09:18:57Z OK   backup    s3://dv-mergen-tlegen-7343-db-backups - last mysql/campus-20261217T091740Z.sql.gz (0 h ago, limit 26 h)
09:18:57Z HEALTHY
exit code: 0
```
All 3 routes, their ids and the attachment link came back from the S3 backup. The app was down for about 38 s while the tables were replaced (it is scaled to 0 so nobody writes during the restore), and the healthcheck is green afterwards. In a real restore the checksum table compares `campus` with itself, so the proof here is the API state before and after.
