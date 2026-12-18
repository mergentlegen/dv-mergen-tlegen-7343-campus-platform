# CSS4003 · Final Project Report — Transport routes (dv-mergen-tlegen-7343)

| | |
|---|---|
| Student | Mergen Tlegen (`dv-mergen-tlegen-7343`) |
| Repository | https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform |
| Final commit / tag | `final` → https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/releases/tag/final (commit shown on the tag page) |
| Track | AWS, own account (Paid plan with credits), eu-central-1 |
| Demo video | https://youtu.be/rVV4EdsiWak |
| Live URL (if still running) | http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com (until the defence, 2026-12-19) |

Evidence is command output saved as text in [docs/evidence/](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/tree/main/docs/evidence), plus links to files, PRs and pipeline runs. Checklist by rubric: [docs/PROGRESS.md](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/PROGRESS.md).

## 0. My variant

| Field | My value | Where it is applied (file / screenshot) |
|---|---|---|
| theme | Transport routes | `APP_NAME` in [k8s/app-configmap.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/app-configmap.yaml), README title, `/api/routes` ([stage-04](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-04-k8s.md)) |
| resource_prefix | dv-mergen-tlegen-7343 | `var.prefix` in [terraform/variables.tf](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/terraform/variables.tf) (every AWS name + tag `Project`), namespaces and all k8s objects |
| vpc_cidr | 10.96.0.0/16 | `var.vpc_cidr`; `terraform output` in [stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md) |
| db_engine | mysql (self-hosted 8.4.6) | [k8s/mysql-statefulset.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/mysql-statefulset.yaml) |
| clickhouse_required | no | not deployed (`CLICKHOUSE_URL` unset) |
| cluster | k3s-1-node | [terraform/templates/user-data.sh.tftpl](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/terraform/templates/user-data.sh.tftpl), `kubectl get nodes` in [stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md) |
| logging_stack | cloud-logging-fluentbit | [k8s/logging/fluent-bit-values.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/logging/fluent-bit-values.yaml) → CloudWatch Logs |
| password_min_length | 13 | MySQL `validate_password.length=13` ([init-users.sh](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/mysql-scripts/init-users.sh)), app `PASSWORD_MIN_LENGTH=13` ([app-deployment.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/app-deployment.yaml)), CI [check-password-policy.sh](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/scripts/ci/check-password-policy.sh) |
| password_require_symbol | false | `validate_password.special_char_count=0`, `PASSWORD_REQUIRE_SYMBOL=false`, same CI script |
| hpa_cpu_target | 50 | [k8s/app-hpa.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/app-hpa.yaml) `averageUtilization: 50` |
| alert_error_rate_pct | 1 | [k8s/monitoring/alert-rules.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/monitoring/alert-rules.yaml) `HighErrorRate` (> 1 for 2m) |
| alert_p95_ms | 500 | same file, `HighLatencyP95` (> 500 for 5m); `ops/healthcheck.sh` latency limit 500 ms |
| backup_cron_utc | 26 2 * * * | [k8s/mysql-backup-cronjob.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/mysql-backup-cronjob.yaml) `schedule` + `timeZone: Etc/UTC` |
| backup_retention_days | 14 | `var.backup_retention_days` → S3 lifecycle rule in [terraform/s3.tf](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/terraform/s3.tf) |

## 1. Architecture

The diagram (Mermaid, rendered on GitHub) is in [README → Architecture](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform#architecture).

| Zone | What runs there |
|---|---|
| **Public**: internet → Elastic IP → SG 80/443 | Traefik Ingress on the k3s node |
| **Private, inside the node / cluster network** | app pods (2–5, HPA); MySQL StatefulSet with a ClusterIP Service only; External Secrets Operator; backup CronJob; Prometheus, Alertmanager, Grafana; mysqld-exporter; Fluent Bit |
| **AWS managed** | ECR (images), SSM Parameter Store (secrets), S3 (backups, attachments), CloudWatch Logs |
| **CI/CD** | GitHub Actions → OIDC role → ECR push + SSM Run Command on the node |

What runs where and why:
- The variant gives one k3s node, so the app, MySQL, monitoring and log shipping all run on one EC2 t3.large in the public subnet of VPC `10.96.0.0/16`.
- Only Traefik (80/443) is reachable from outside. MySQL has no public port at all: a ClusterIP Service behind a NetworkPolicy, and the security group has no 3306, 22 or 6443.
- Everything that must outlive the node lives in AWS managed storage, reached through the node's **instance role**: images, secrets, backups, attachments, logs.
- GitHub reaches AWS only through a short-lived **OIDC** role, and deploys by asking SSM to run `kubectl` on the node. So there are no keys and no open API port.
- NAT, ALB and EKS were left out on purpose: about $130/month more for no extra protection ([ADR 0001](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/adr/0001-k3s-single-node-public-subnet.md)).

## 2. Linux operations

- **Scripts**:
  - [ops/backup.sh](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/ops/backup.sh), [ops/restore.sh](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/ops/restore.sh), [ops/healthcheck.sh](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/ops/healthcheck.sh);
  - [ops/bootstrap.sh](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/ops/bootstrap.sh), which deploys from zero;
  - shared helpers: [ops/lib.sh](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/ops/lib.sh).
  - All use `set -euo pipefail`, print a usage text, and exit with 0 ok / 1 failed / 2 usage / 3 missing tool or AWS access.
  - They reach the cluster through SSM Run Command, without SSH.
- **Schedule (`backup_cron_utc` = `26 2 * * *`)**:
  - CronJob [k8s/mysql-backup-cronjob.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/mysql-backup-cronjob.yaml) with `timeZone: Etc/UTC`. The scheduled run on 2026-12-17 at 02:26 UTC produced `campus-20261217T022601Z.sql.gz` ([stage-10](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-10-ops.md)).
  - Hourly external check: [.github/workflows/healthcheck.yml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/.github/workflows/healthcheck.yml) (run [50046217216](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/50046217216): HEALTHY).
- **VM bootstrap**: [terraform/templates/user-data.sh.tftpl](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/terraform/templates/user-data.sh.tftpl) installs the pinned k3s and the ECR credential provider at first boot. After the rebuild the node was Ready with no manual step ([stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md)).
- **Evidence** — [stage-10-ops.md](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-10-ops.md):
  - every exit code;
  - a full healthcheck that is HEALTHY;
  - `ops/backup.sh` with the S3 object and its sha256;
  - a restore drill (checksums equal);
  - a real restore after deleting all routes (data back, 38 s downtime).

  The troubleshooting table is in [README → Troubleshooting](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform#troubleshooting).

## 3. Git workflow

- **Branch protection on `main`** ([stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md), [stage-01](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-01-repo-setup.md)):
  - a PR is required;
  - 6 required checks: `test`, `gitleaks`, `pip-audit`, `iac-scan`, `image-scan`, `password-policy` (strict);
  - `enforce_admins: true`, force-push and deletion disabled;
  - squash merge only;
  - secret scanning and push protection enabled.
- **PRs**: 19 merged, from #12 to #31 (#29 is an Issue), on 2026-12-14, 16, 17 and 18. Each comes from an Issue and a branch, with a conventional-commit title: [closed PRs](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/pulls?q=is%3Apr+is%3Amerged).
- **Releases**: [v1.0.0](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/releases/tag/v1.0.0), [v1.1.0](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/releases/tag/v1.1.0), [v1.2.0](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/releases/tag/v1.2.0), plus the tag `final`. Each was approved in Environment `prod`. Changes are listed in [CHANGELOG.md](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/CHANGELOG.md).
- **gitleaks on full history**:
  - The CI job `gitleaks` runs on every PR and push with `fetch-depth: 0`.
  - A local run over `main` scanned 16 commits: `no leaks found`, exit 0 ([stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md)).

## 4. Cloud & network

- **VPC / subnets** with `vpc_cidr`:
  - VPC `10.96.0.0/16`;
  - public `10.96.1.0/24` (route to the IGW);
  - private `10.96.2.0/24` (no route to the internet).

  `terraform output` is in [stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md) and the code in [terraform/network.tf](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/terraform/network.tf).
- **Firewall rules** (SG `dv-mergen-tlegen-7343-node-sg`; the default SG has no rules):

| Rule | Source | Port | Why |
|---|---|---|---|
| inbound HTTP | 0.0.0.0/0 | 80/tcp | public app through the Traefik Ingress |
| inbound HTTPS | 0.0.0.0/0 | 443/tcp | Traefik TLS entrypoint (HTTPS bonus not done) |
| inbound anything else | — | — | denied: no 22 (SSM instead), no 6443 (SSM port forwarding), no 3306 |
| outbound all | node → 0.0.0.0/0 | any | no NAT or VPC endpoints: the node pulls from ECR and calls SSM, S3, CloudWatch, k3s/Helm over HTTPS. Accepted exception AWS-0104 in [docs/security-gates.md](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/security-gates.md) |
| in-cluster 3306 | pods labelled `db-access=true` only | 3306 | [k8s/mysql-networkpolicy.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/mysql-networkpolicy.yaml) |

- **DB not public**:
  - A real `mysql` client from the laptop to `<node IP>:3306` fails with `ERROR 2003 … (110)` ([stage-04](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-04-k8s.md)).
  - A port check after the rebuild: 22/3306/6443 closed, 443 open ([stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md)).
  - Inside the cluster, a pod without the label is refused ([stage-05](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-05-database.md)).
- **No keys on VMs** ([stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md)):
  - IMDSv1 → 401;
  - IMDSv2 `iam/info` → `instance-profile/dv-mergen-tlegen-7343-node-profile`;
  - no `~/.aws`, and 0 files containing an access key;
  - a pod given no credentials is `assumed-role/dv-mergen-tlegen-7343-node-role/i-06611a51eec739124`.

## 5. Docker & registry

- **Dockerfile**: [Dockerfile](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/Dockerfile), multi-stage (venv builder → `python:3.12-slim`).
  - Final image ≈ 111 MiB.
  - Runs as `uid=10001(app) gid=10001(app)` (`id` in a pod: [stage-04](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-04-k8s.md)), with a read-only root FS and all capabilities dropped.
  - Layer history is clean ([stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md)).
- **Registry**: ECR `dv-mergen-tlegen-7343-campus-app`, `IMMUTABLE` tags, never `latest`.
  - `main` pushes `:<short sha>`, and a release re-tags the same digest as `:X.Y.Z` (`describe-images` in [stage-09-cd](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-09-cd.md)).
- **Compose**: [compose.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/compose.yaml) works locally with MySQL ([stage-01-compose-local](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-01-compose-local.md)).

## 6. Orchestration (cluster)

- **Cluster (`k3s-1-node`)**: `kubectl get nodes -o wide` → `dv-mergen-tlegen-7343-k3s-node-1 Ready v1.37.3+k3s1 10.96.1.20 Ubuntu 24.04.5` ([stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md)).
- **Manifests**: [k8s/](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/tree/main/k8s), Kustomize. Monitoring and logging Helm values are in the same folder.
- **`kubectl get deploy,sts,svc,ingress,hpa,pvc,cronjob`**, plus `helm list -A`: [stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md).
- **Probes and limits**:
  - liveness `/healthz`, readiness `/readyz` (DB and S3);
  - requests 100m/128Mi, limits 500m/256Mi;
  - 2 replicas, `maxUnavailable: 0`, PDB, preStop hook ([k8s/app-deployment.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/app-deployment.yaml)).
- **HPA at 50 %**: under `hey` load, 2 → 5 replicas at 353 % CPU, then back to 2 ([stage-04](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-04-k8s.md)).
- **Node failure drill**: it applies to 2-node or managed clusters, and the variant is 1 node.
  - Instead, a pod was killed under load: replaced at once, **0 errors in 5412 requests** ([stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md)).
  - A full node loss was rehearsed as `terraform destroy` + `apply` + restore ([stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md)).
- **Rolling update with zero errors, and rollback**: 3731e7c → d65d383, 5017 requests all 200; `rollout undo`, 4680 requests all 200 ([stage-04](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-04-k8s.md)). Automatic rollback of a broken release under load: 17162×200 ([stage-09](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-09-cd.md)).

## 7. Database: roles, policy, backups

- **Engine and where it runs**: MySQL 8.4.6, StatefulSet with a 5 Gi PVC on the k3s node, ClusterIP only. Not RDS.
- **Roles and grants**: [k8s/mysql-scripts/init-users.sh](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/mysql-scripts/init-users.sh).

| Role | User | Privileges |
|---|---|---|
| `campus_admin` | `admin` | ALL on `campus` |
| `campus_rw` | `app_rw` | SELECT, INSERT, UPDATE, DELETE, CREATE, INDEX |
| `campus_ro` | `app_ro` | SELECT |

  Proof ([stage-05](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-05-database.md)):
  - `app_ro`: INSERT and DELETE → `command denied`;
  - `app_rw`: DROP, ALTER, TRUNCATE, GRANT, CREATE USER → denied;
  - `admin` has no global privileges.
- **Password policy in the DB**: `validate_password` MEDIUM, length 13, `special_char_count=0`.
  - Rejected: `Tram12Route4` (12 chars), no upper case, no digit.
  - Accepted: `Tram12Route45` ([stage-05](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-05-database.md)).
- **Policy via `/api/admin/check-password`**: 13 characters, no symbol required ([stage-01-compose-local](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-01-compose-local.md)). The CI job `password-policy` fails if the app policy differs from the variant.
- **Backups in object storage**: `s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-<ts>.sql.gz` with a `.sha256` next to each.
  - Retention `backup_retention_days` = 14: an S3 lifecycle rule expires objects after 14 days ([terraform/s3.tf](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/terraform/s3.tf)).
  - Alerts `BackupFailed` and `BackupMissing` watch the job.
- **Restore test**, three times:
  1. Into `campus_restore`: row counts and `CHECKSUM TABLE` equal ([stage-05](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-05-database.md)).
  2. Into live `campus` after deleting all 3 routes through the API: all routes back with their attachment ([stage-10](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-10-ops.md)).
  3. Into a freshly rebuilt cluster ([stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md)).
- **ClickHouse**: not required by the variant.

## 8. Secret management

- **Where secrets live**: SSM Parameter Store, 7 × `SecureString` under `/dv-mergen-tlegen-7343/`, KMS `alias/aws/ssm`. The listing shows names and versions, never values ([stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md)).
  - Terraform creates placeholders with `ignore_changes = [value]`, so real values never reach state or git.
  - The owner sets the values.
- **How they reach pods**: External Secrets Operator (`SecretStore` with the node role) → `ExternalSecret` (refresh 1m) → Kubernetes Secret → mounted as **files** (`SECRET_KEY_FILE`, `DB_PASSWORD_FILE`) ([k8s/secrets.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/secrets.yaml), [ADR 0003](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/adr/0003-secrets-ssm-external-secrets.md)).
- **Rotation** of the `app_rw` password, v2 → v3 ([stage-06](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-06-secrets.md)):
  1. ESO synced the new value in about 40 s (Secret fingerprint changed);
  2. MySQL dual password, then rollout;
  3. the old password was rejected after `DISCARD OLD PASSWORD`;
  4. **14495 requests, all 200**, under load during the rotation.

  After the rebuild, `SECRET_KEY` was rotated again (v3) and re-synced by ESO ([stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md)).
- **Proof nothing is in git or images** ([stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md)):
  - gitleaks: full history of `main` clean, and the CI gate passes on every PR;
  - `trivy image --scanners secret` on the ECR image: exit 0;
  - layer history has no secret ARG or ENV.

## 9. Security checks (CI gates)

| Gate | Tool | Workflow file | Blocking? |
|---|---|---|---|
| Secrets | gitleaks 8.30.1, full history | [.github/workflows/ci.yml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/.github/workflows/ci.yml), job `gitleaks` | yes, required check |
| Image | Trivy 0.77.0, HIGH/CRITICAL with a fix | same file, job `image-scan` | yes |
| Dependencies | pip-audit 2.10.1 | same file, job `pip-audit` | yes |
| IaC | `trivy config` (Terraform, k8s YAML, Dockerfile) | same file, job `iac-scan` | yes |
| Password policy | [scripts/ci/check-password-policy.sh](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/scripts/ci/check-password-policy.sh) | same file, job `password-policy` | yes |

- **A PR blocked by a gate, and its fix**: PR [#14](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/pull/14).
  - Run [49743161300](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/49743161300): `pip-audit` failed on pytest < 9.0.3 (GHSA-6w46-j5rx-g56g), and the merge was blocked.
  - The fix bumped pytest, and run [49743420304](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/49743420304) was green ([stage-02](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-02-ci-gates.md)).
- **Accepted exceptions** (with reasons, in [docs/security-gates.md](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/security-gates.md)):
  - `--ignore-unfixed` for Debian base packages that have no fix yet;
  - AWS-0104: open egress, because there is no NAT;
  - AWS-0132: SSE-S3 instead of a customer-managed KMS key.

## 10. Monitoring

- **Prometheus targets up**: kube-prometheus-stack 96.3.1 (retention 3d / 3 GB, trimmed limits). On the rebuilt cluster every target is up:
  - the app (every replica);
  - mysqld-exporter;
  - node-exporter, kubelet, kube-state-metrics, apiserver;
  - Fluent Bit, Grafana, Alertmanager.

  Evidence: [stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md), [stage-07](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-07-monitoring.md).
- **Grafana dashboard (JSON in repo)**: [k8s/monitoring/dashboards/dv-mergen-tlegen-7343-red.json](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/monitoring/dashboards/dv-mergen-tlegen-7343-red.json).
  - RED: request rate, errors (5xx %), duration (p50/p95/p99) per route, plus saturation, DB and backup panels.
  - Provisioned by the Grafana sidecar. The admin password comes from SSM through ESO.
- **Alert rules** ([k8s/monitoring/alert-rules.yaml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/monitoring/alert-rules.yaml)):
  - `HighErrorRate`: 5xx > **1 %** for 2m;
  - `HighLatencyP95`: p95 > **500 ms** for 5m;
  - also `AppDown`, `MySQLDown`, `HpaAtMax`, `BackupFailed`, `BackupMissing` (7 in total).
- **An alert fired on purpose**: MySQL was scaled to 0.
  1. `MySQLDown` and `AppDown` went pending, then firing in Prometheus.
  2. Alertmanager received them.
  3. After MySQL was scaled back, both resolved within 30 s, with the data intact ([stage-07](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-07-monitoring.md)).

## 11. Logging

- **Stack and retention**: Fluent Bit 5.2.1 DaemonSet → CloudWatch Logs group `dv-mergen-tlegen-7343-k8s-containers`, **retention 7 days**. Why 7 days: [ADR 0002](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/adr/0002-logging-fluent-bit-cloudwatch.md).
- **Query tracing one `request_id`** — `X-Request-Id: 4f244806610d4db1` from `curl /api/routes/999`:

```
fields @timestamp, kubernetes.pod_name as pod, level, msg, method, path, status, duration_ms
| filter request_id = "4f244806610d4db1" | sort @timestamp desc
→ matched 1: pod dv-mergen-tlegen-7343-app-585b79bc8f-5fxfh, GET /api/routes/999, 404, 7.0 ms
```

  Evidence: [stage-11-final-state](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-final-state.md), first done in [stage-08](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-08-logging.md).

## 12. CI/CD

- **Workflows**:
  - [ci.yml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/.github/workflows/ci.yml): PR and `main` gates;
  - [cd.yml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/.github/workflows/cd.yml): `main` → SHA deploy; tag `v*` → `prod` release;
  - [healthcheck.yml](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/.github/workflows/healthcheck.yml): hourly.
- **A PR run, a `main` deploy run, a tag release run with approval**:
  - PR CI: [50034880105](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/50034880105) (PR #26);
  - `main` deploy: [50044564818](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/50044564818);
  - releases: v1.0.0 [50014877628](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/50014877628) and v1.1.0 [50019983810](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/50019983810), each approved by mergentlegen in Environment `prod` (required reviewer, tags `v*` only).

  Evidence: [stage-09-cd](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-09-cd.md).
- **Rollback**:
  - Automatic: a failed `rollout status` triggers `rollout undo`. Shown with release `9.9.9-broken` under load: version stayed 1.0.0, 17162×200.
  - Manual: `kubectl rollout undo`, or re-run or push a previous release tag.
  - Documented in [k8s/README.md](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/k8s/README.md#delivery-cd-and-rollback) and the README.
- **Cloud auth from CI**: GitHub **OIDC** → role `dv-mergen-tlegen-7343-github-actions`, created by Terraform ([terraform/iam.tf](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/terraform/iam.tf)).
  - The trust is limited to this repository's immutable subject and `main` / `v*` / `environment:prod`.
  - There are no AWS keys in GitHub secrets ([ADR 0005](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/adr/0005-cd-oidc-ssm-run-command.md)).

## 13. Infrastructure as code

- **Terraform layout**: [terraform/](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/tree/main/terraform).

| File | What it holds |
|---|---|
| `versions.tf` | providers, `default_tags` |
| `variables.tf` | the variant values |
| `network.tf` | VPC, subnets, IGW, routes, SG |
| `compute.tf` | EC2, EIP, IMDSv2, user data |
| `ecr.tf`, `s3.tf` | registry and buckets (lifecycle) |
| `iam.tf` | node role / profile, OIDC provider and role |
| `ssm.tf` | secret placeholders |
| `logs.tf` | log group |
| `outputs.tf` | outputs |

  Documented in [terraform/README.md](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/terraform/README.md).
- **Clean `plan` after `apply`**: `No changes. Your infrastructure matches the configuration.`, exit 0, both before the destroy and after the re-apply ([stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md)).
- **Destroy + apply from zero** (2026-12-17) — [stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md):
  1. `destroy`: 47 destroyed, then 0 instances, buckets and parameters left;
  2. `apply`: 47 added in 70 s;
  3. `ops/bootstrap.sh`;
  4. data restored;
  5. CD green, healthcheck HEALTHY.
- **Where state lives**: a local `terraform.tfstate` on the owner's laptop. It is ignored by `.gitignore` (`*.tfstate*`, `.terraform/`, `*.tfvars`) and never committed. Secret values are not in the state (placeholders + `ignore_changes`).

## 14. Decisions (ADRs)

| # | Decision | Alternatives considered | Why |
|---|---|---|---|
| [0001](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/adr/0001-k3s-single-node-public-subnet.md) | k3s on one t3.large in the public subnet; SG 80/443; MySQL StatefulSet with ClusterIP | EKS; private node + NAT + ALB; 2 nodes; RDS; DB VM in the private subnet | variant + cost: NAT, ALB and EKS add about $130/month and protect nothing the SG does not; RDS is forbidden |
| [0002](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/adr/0002-logging-fluent-bit-cloudwatch.md) | Fluent Bit → CloudWatch Logs, 7 days | Loki, EFK/OpenSearch, CloudWatch agent; 1 or 30+ days | logs must outlive the node; 7 days covers an incident over a weekend; trends come from metrics; less personal data kept |
| [0003](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/adr/0003-secrets-ssm-external-secrets.md) | SSM SecureString → ESO → Secret files | Secrets Manager, Sealed Secrets/SOPS, CSI driver, values in Terraform | free tier, values never in git or state, automatic sync, rotation without downtime |
| [0004](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/adr/0004-mysql-backups-to-s3.md) | nightly `mysqldump` CronJob → S3, 14-day lifecycle, restore Jobs | EBS snapshots, XtraBackup, binlog PITR, Object Lock | portable and testable; RPO 24 h is enough; restore proven 3 times |
| [0005](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/adr/0005-cd-oidc-ssm-run-command.md) | GitHub OIDC → ECR + SSM Run Command; `prod` approval for `v*` | access keys; open 6443 + kubeconfig; self-hosted runner; Argo CD | no long-lived keys, no open API port, auditable, light on RAM |

## 15. Cost and teardown

- **Monthly estimate** ([docs/cost.md](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/cost.md), prices from the AWS Price List API, the same as the Pricing Calculator): **≈ $77/month (≈ $2.55/day)**.
  - t3.large $70.08, gp3 30 GB $2.86, public IPv4 $3.65;
  - S3, ECR and CloudWatch together < $0.50.
  - Spend for the whole project ≈ $10, covered by credits. The two budgets alert at $1 and $20/month.
- **What I destroyed and when**: the full `terraform destroy` on 2026-12-17 09:47–09:49 UTC removed all 47 resources ([stage-11-destroy-apply](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/evidence/stage-11-destroy-apply.md)). The final teardown after the defence (2026-12-19) uses the same command ([docs/cost.md](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/blob/main/docs/cost.md#teardown)).

## 16. Reflection

- **What was hardest and how I solved it**:
  - **Delivering to a cluster with no open API port and no keys.** GitHub's OIDC token for this repo uses the new *immutable* subject (`owner@id/repo@id`), so the first trust policy refused it. I read the token claims, fixed the trust in Terraform (PR #22) and deployed through SSM Run Command, so 6443 stays closed.
  - **Rotating the DB password without downtime.** I solved it with MySQL's dual password (`RETAIN CURRENT PASSWORD` → rollout → `DISCARD OLD PASSWORD`) and ESO refresh.
  - **The full destroy + apply.** It found a real gap: the app needs a 32-character `SECRET_KEY`. That gap is now documented, and `ops/bootstrap.sh` makes the rebuild repeatable.
- **What I would do next with more time**:
  - HTTPS with Let's Encrypt (cert-manager + a DNS name);
  - a second node, or a managed control plane, for a real node-failure drill;
  - VPC endpoints instead of open egress;
  - remote Terraform state in S3 with locking;
  - Alertmanager routing to e-mail or Telegram;
  - binlog-based point-in-time recovery;
  - per-pod IAM instead of the shared node role.
