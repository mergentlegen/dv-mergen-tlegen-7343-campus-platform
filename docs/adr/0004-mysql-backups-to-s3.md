# 0004. MySQL backups: nightly mysqldump CronJob → S3 with 14-day lifecycle

- Status: accepted (2026-12-16)
- Variant: `backup_cron_utc: "26 2 * * *"`, `backup_retention_days: 14`

## Context

The DB is self-hosted on one node with local-path storage, so losing the node loses the data. Backups must run on a schedule, go to object storage with retention, and be restorable on demand. Restore was required to be demonstrated, not just assumed.

## Decision

- **CronJob** `dv-mergen-tlegen-7343-mysql-backup` (`k8s/mysql-backup-cronjob.yaml`):
  - schedule `26 2 * * *` with `timeZone: Etc/UTC`;
  - `concurrencyPolicy: Forbid`.
- **Backup steps**:
  - The init container runs `mysqldump --single-transaction --routines --triggers campus` as the `admin` user (credentials in a temp option file, not on the command line), then gzips it and writes a `sha256` file.
  - The main container (`amazon/aws-cli`) uploads both to `s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-<UTC ts>.sql.gz`.
  - The upload uses the node role. No keys.
- **Bucket** (Terraform):
  - private, TLS-only policy, SSE-S3, versioning;
  - lifecycle rule on the whole bucket: expire objects after **14 days** (`var.backup_retention_days`); noncurrent versions and unfinished uploads after 1 day.
- **Restore**: Job `k8s/jobs/mysql-restore-job.yaml`, wrapped by `ops/restore.sh`.
  - The default is a **non-destructive drill** into `campus_restore`. It compares row counts and `CHECKSUM TABLE` with `campus`.
  - `--target campus --yes` restores in place. It scales the app to 0 first, so nobody writes during the load.
- **Monitoring**: alerts `BackupFailed` (last Job failed) and `BackupMissing` (no successful backup for 26 h). `ops/healthcheck.sh` checks the age of the newest object.

## Alternatives considered

| Option | Why not |
|---|---|
| EBS snapshots (DLM) | crash-consistent only, tied to the volume and the AZ; restoring means a new volume and a reattach. A logical dump is portable and testable |
| Percona XtraBackup | faster for big DBs, more complex; the DB here is kilobytes |
| Binlog shipping / point-in-time recovery | best RPO, but much more to run. Accepted RPO = 24 h |
| S3 Object Lock | stops deletion even by admin, but `terraform destroy` must be able to clean up. Not needed for a course project |

## Consequences

- RPO ≤ 24 h, RTO about 1 min for the data (restore Job, 38 s app downtime). After a full node loss, add the rebuild time (ADR 0001).
- Restore tested three times ([stage-05](../evidence/stage-05-database.md), [stage-10](../evidence/stage-10-ops.md), [stage-11-destroy-apply](../evidence/stage-11-destroy-apply.md)):
  - a drill into `campus_restore`, checksums equal;
  - a real restore after deleting all routes;
  - a restore into a freshly rebuilt cluster.
- The bucket has `force_destroy` so that the teardown works. Before a destroy, the latest dump is copied off-cloud. That is documented in the destroy evidence.
