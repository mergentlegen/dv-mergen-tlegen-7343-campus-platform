# Transport routes — dv-mergen-tlegen-7343 campus platform

> **CSS4003 DevOps 2 — Final Project template (Narxoz University).** Click **“Use this template”** to create your own public repo.
> Assignment: [final-project.pdf](https://weeebdev-edu.github.io/css4003/pdfs/final-project.pdf) · Rubric: [final-project-rubric.pdf](https://weeebdev-edu.github.io/css4003/pdfs/final-project-rubric.pdf) · Report template: [final-project-report-template.pdf](https://weeebdev-edu.github.io/css4003/pdfs/final-project-report-template.pdf) · Free tier guide: [free-tier-guide.pdf](https://weeebdev-edu.github.io/css4003/pdfs/free-tier-guide.pdf)


A small, production-shaped web service that you **deploy and operate** for your
final project. The app is done for you, already observable and configurable.
Your job is everything around it: infrastructure, containers, orchestration,
CI/CD, secrets, monitoring, logging, security and the database.

Click **Use this template** to create your own repository (public, so it works
as a portfolio). Read your course's final-project assignment for the exact
requirements and your personal variant.

## What the app does

- Stores **transport routes** (title, description) in a relational database:
  **PostgreSQL** or **MySQL**.
- Stores **attachments** in object storage: a local folder, **Amazon S3** or
  **Google Cloud Storage**.
- Optionally records every write as an event in **ClickHouse** (analytics).
- Exposes **health checks**, **Prometheus metrics** and **JSON logs**.
- Has a **password policy checker** you can use in your security checks.

## Run it locally (5 minutes)

You need Docker with Compose.

```bash
cp .env.example .env            # edit the values; never commit .env
docker compose up --build       # app + PostgreSQL
curl localhost:8000/readyz      # {"ready":true,...}
curl -X POST localhost:8000/api/routes -H 'content-type: application/json' -d '{"title":"Bus 12: Airport - Center"}'
```

Other local setups:

```bash
# MySQL instead of PostgreSQL: switch DB_URL in .env to the mysql line, then
docker compose --profile mysql up --build
# ClickHouse analytics: uncomment CLICKHOUSE_URL in .env, then
docker compose --profile clickhouse up --build
# Prometheus (:9090) + Grafana (:3000, admin / GRAFANA_ADMIN_PASSWORD) with a ready dashboard
docker compose --profile monitoring up --build
# Port already taken on your machine? APP_PORT=8080 GRAFANA_PORT=3300 docker compose ...
```

Run the tests and the linter without Docker:

```bash
make venv && make test && make lint
```

## Configuration (environment variables)

Every setting is an environment variable. **Any secret can instead be read from
a file**: set `NAME_FILE=/path/to/file` (this is how Kubernetes and Docker
secrets are mounted).

| Variable | Required | Example / default | Meaning |
|---|---|---|---|
| `SECRET_KEY` | **yes** | 48 random chars | App secret. The app refuses to start if it's missing or shorter than 32 characters. |
| `DB_URL` | **yes** | `postgresql+psycopg://app_rw:${DB_PASSWORD}@db:5432/campus` | Database. Use `mysql+pymysql://...` for MySQL. |
| `DB_PASSWORD` | if `DB_URL` has `${DB_PASSWORD}` | from your secret manager | Filled into `DB_URL` and URL-encoded by the app. |
| `CLICKHOUSE_URL` | no | `clickhouse://analytics:PW@clickhouse:8123/campus` | Enables the ClickHouse events table. |
| `STORAGE_BACKEND` | no | `local` · `s3` · `gcs` | Where attachments go. |
| `BUCKET` | for s3/gcs | `ivanov-230103-files` | Bucket name (or a folder for `local`). |
| `APP_NAME` | no | `Transport routes` | Shown on the home page. |
| `APP_OWNER` | no | `Ivanov Ivan (230103001)` | **Put your name and ID here.** Shown on `/` and `/info`. |
| `APP_VERSION`, `GIT_SHA` | no | set by your CI | Shown on `/info`; useful to prove which release is running. |
| `LOG_LEVEL`, `LOG_FORMAT` | no | `INFO`, `json` | Logging. Keep JSON in production. |
| `PASSWORD_MIN_LENGTH` | no | `13` | Used by the password checker. |
| `PASSWORD_REQUIRE_SYMBOL` | no | `false` | Whether the checker requires a symbol. |

Cloud credentials are **not** configured here. boto3 (AWS) and
google-cloud-storage (GCP) use their default credential chains: an instance
role or service account in the cloud, `AWS_ENDPOINT_URL` for local emulators.
Never put access keys in the image, the repo or `.env` files you commit.

## Endpoints

| Method & path | What it does |
|---|---|
| `GET /` | HTML page with app name, owner, version and the host that served it |
| `GET /info` | JSON: version, git sha, hostname, db engine, storage backend |
| `GET /healthz` | Liveness: the process is up (no dependencies checked) |
| `GET /readyz` | Readiness: database and storage reachable, else **503** |
| `GET /metrics` | Prometheus: `http_requests_total`, `http_request_duration_seconds`, `routes_total`, `db_up` |
| `GET/POST /api/routes` | List (with `limit`, `offset`) / create routes |
| `GET/PUT/DELETE /api/routes/{id}` | Read / update / delete one route |
| `POST/GET /api/routes/{id}/attachment` | Upload / download a file (multipart field `file`, max 10 MB) |
| `POST /api/admin/check-password` | `{"password": "..."}` → which policy rules pass |

Interactive API docs: `http://localhost:8000/docs`.

## What's in the repo

```
app/                 the service (FastAPI, SQLAlchemy, prometheus-client)
app/sql/             EXAMPLE least-privilege roles for PostgreSQL / MySQL, ClickHouse DDL
tests/               pytest suite (uses SQLite, no services needed)
Dockerfile           multi-stage, non-root, with HEALTHCHECK
compose.yaml         LOCAL development only
deploy/local/        Prometheus + Grafana config for the local monitoring profile
.github/workflows/   ci.yml: lint + tests only
```

## What is deliberately left for you

The template stops at "runs on my laptop". Your project adds, depending on your
course and variant:

- **Infrastructure as code** (Terraform) for your cloud: AWS **or** GCP.
- **Networking**: your own VPC, subnets and firewall rules; the database is
  never reachable from the internet.
- **Orchestration**: Kubernetes manifests or a Helm chart (Deployment,
  Service, Ingress, probes using `/healthz` and `/readyz`, resource limits,
  autoscaling), or the platform your variant requires.
- **Database**: your own PostgreSQL / MySQL (and ClickHouse if your variant
  has it) with separate roles (`admin`, `app_rw`, `app_ro`), a password policy
  and backups. Start from `app/sql/`, then harden it.
- **Secrets**: a cloud secret manager (AWS Secrets Manager / SSM Parameter
  Store, or GCP Secret Manager), delivered to the app as env vars or files.
- **CI/CD**: extend `ci.yml` with image build, security checks (secret scan,
  image scan, dependency audit, password policy), push to a registry, deploy
  and rollback.
- **Monitoring and logging**: scrape `/metrics`, dashboards, alert rules,
  central collection of the JSON logs.

Keep the app code mostly as it is: you're graded on how you build, ship, secure
and run it, not on new features.

## Deploy from zero

Requirements: AWS CLI (profile `dv-mergen`) + Session Manager plugin, Terraform ≥ 1.9, kubectl, Helm, gh (logged in as the repo owner).

```bash
terraform -chdir=terraform init
terraform -chdir=terraform apply             # VPC, node (k3s via user data), ECR, S3, IAM/OIDC, SSM placeholders, log group
# the owner writes the real secrets (never into git); MySQL passwords: >= 13 chars, upper+lower+digit;
# app/secret-key: >= 32 chars (e.g. python3 -c 'import secrets; print(secrets.token_urlsafe(48))'). For each name in
# app/secret-key mysql/{root,admin,app-rw,app-ro,exporter}-password grafana/admin-password:
aws ssm put-parameter --name /dv-mergen-tlegen-7343/<name> --type SecureString --overwrite --value "<value>"
ops/bootstrap.sh                             # Helm (ESO, monitoring, logging) → CD run → MySQL roles → healthcheck
ops/restore.sh --key mysql/campus-<ts>.sql.gz --target campus --yes   # data, if there is a backup
```

After that every merge to `main` deploys automatically, and every `vX.Y.Z` tag deploys after approval in Environment `prod`. Rollback is described in [`k8s/README.md`](k8s/README.md#delivery-cd-and-rollback).

## Operations (`ops/`)

These scripts run from the operator's machine. They need the AWS CLI with profile `dv-mergen`. Cluster commands go to the node through SSM Run Command, so no SSH and no kubeconfig are needed. All of them use `set -euo pipefail` and print usage with `-h`. Exit codes: `0` ok · `1` check/operation failed · `2` usage error · `3` missing tool or AWS access.

| Script | What it does |
|---|---|
| `ops/healthcheck.sh [--http-only] [--url URL]` | `/healthz`, `/readyz` (db + storage), `/info`, p95-style latency check (< 500 ms); full mode adds node/app/MySQL readiness and the age of the last S3 backup (< 26 h) |
| `ops/backup.sh` | On-demand backup: creates a Job from the nightly CronJob, waits for it, then checks that the S3 object and its sha256 exist |
| `ops/bootstrap.sh` | Deploy from zero on a freshly applied node (see above) |
| `ops/restore.sh [--key latest\|mysql/campus-<ts>.sql.gz] [--target campus_restore\|campus --yes]` | Restore from S3. By default it is a non-destructive drill into `campus_restore` with row-count and checksum comparison. `--target campus --yes` is a real restore: the app is stopped, the tables are replaced, and the app is started again |

Schedules:

| What | When (UTC) | Where |
|---|---|---|
| MySQL backup → S3 (kept 14 days by the bucket lifecycle) | `26 2 * * *` | CronJob `dv-mergen-tlegen-7343-mysql-backup` |
| External health check | `17 * * * *` | `.github/workflows/healthcheck.yml` (`ops/healthcheck.sh --http-only`) |
| In-cluster alerts (5xx > 1 %, p95 > 500 ms, app/MySQL down, backup failed/missing) | every 30 s | `k8s/monitoring/alert-rules.yaml` |

## Troubleshooting

Start with `ops/healthcheck.sh`: it shows which layer fails. Cluster access for the commands below: `aws ssm start-session --target $(terraform -chdir=terraform output -raw node_instance_id)`, then `sudo -i` and `kubectl ...`. Alternatively, use the API tunnel described in `k8s/README.md`.

| Symptom | Likely cause | What to check / do |
|---|---|---|
| Site times out | node down, SG/EIP changed | `aws ec2 describe-instance-status --instance-ids <node_instance_id>`; `terraform plan` should show no changes |
| `503` from every URL | no ready app pod (Traefik has no endpoints) | `kubectl -n dv-mergen-tlegen-7343 get pods`; `curl …/readyz` shows which check fails |
| `/readyz` → `"db": false` | MySQL down or wrong password | `kubectl -n dv-mergen-tlegen-7343 get pod dv-mergen-tlegen-7343-mysql-0`; `kubectl logs` of it; after a password change in SSM, run the rotation steps in `k8s/README.md` |
| `/readyz` → `"storage": false` | S3 access from the node role | `aws iam simulate-principal-policy` on `dv-mergen-tlegen-7343-node-role` for `s3:PutObject` on the files bucket; IMDS hop limit must be 2 |
| Pod `ImagePullBackOff` | tag not in ECR / credential provider | `aws ecr describe-images --repository-name dv-mergen-tlegen-7343-campus-app`; the CD rolls a broken tag back automatically |
| Pod `CreateContainerConfigError` | Secret missing | `kubectl -n dv-mergen-tlegen-7343 get externalsecret` (must be `SecretSynced`); check the SSM parameter exists |
| `ExternalSecret` not synced | IAM / parameter name | `kubectl describe externalsecret …`; the node role may read only `/dv-mergen-tlegen-7343/*` |
| CD job: `Not authorized to perform sts:AssumeRoleWithWebIdentity` | OIDC `sub` mismatch | `gh api repos/<repo>/actions/oidc/customization/sub`; the trust uses the immutable subject (`terraform/variables.tf: github_oidc_subject_repo`) |
| CD job fails at "Deploy to k3s via SSM" | rollout failed → already rolled back | read the SSM output in the job log; `kubectl rollout history deploy/dv-mergen-tlegen-7343-app` |
| Alert `DvMergenTlegen7343BackupMissing` / `BackupFailed` | backup job failed | `kubectl -n dv-mergen-tlegen-7343 get jobs`; `kubectl logs job/<name> -c dump` / `-c upload`; run `ops/backup.sh` |
| Data lost or corrupted | — | `ops/restore.sh` (drill) to verify a backup first, then `ops/restore.sh --key <key> --target campus --yes` |
| No logs in CloudWatch | Fluent Bit / IAM | `kubectl -n dv-mergen-tlegen-7343-logging logs ds/dv-mergen-tlegen-7343-fluent-bit`; the log group must exist (Terraform) |
| HPA shows `<unknown>` | metrics-server warming up | wait 1–2 min; `kubectl top pods -n dv-mergen-tlegen-7343` |
