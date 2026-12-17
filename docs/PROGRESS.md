# PROGRESS — checklist by rubric

Deadline: everything done by **2026-12-17**, defence **2026-12-19**.
Legend: `[x]` done with evidence · `[~]` in progress / partial · `[ ]` not started.
Evidence lives in `docs/evidence/`, decisions in `docs/adr/`.

## Stage log

| Stage | Issue | PRs | Status | Date |
|---|---|---|---|---|
| 1. Repo, theme, compose | #1 | #12, #13 | done | 2026-12-14 |
| 2. CI gates | #2 | #14 | done (blocked run + fix in #14) | 2026-12-16 |
| 3. Terraform | #3 | #15 | done (applied 2026-12-16) | 2026-12-16 |
| 4. k3s app + MySQL | #4 | #16 | done | 2026-12-16 |
| 5. DB roles, backups | #5 | #17 | done | 2026-12-16 |
| 6. Secrets (SSM → ESO) | #6 | #18 | done | 2026-12-16 |
| 7. Monitoring | #7 | #19 | done | 2026-12-17 |
| 8. Logging | #8 | #20 | done | 2026-12-17 |
| 9. CD, releases | #9 | #21, #22, #23 | done | 2026-12-17 |
| 10. Ops scripts | #10 | #24 | done | 2026-12-17 |
| 11. Docs, report | #11 | #25, #26, #27 | done except video + `final` tag | 2026-12-17 |

## Report areas (20 pts)

### 1. Linux operations (1)
- [x] `ops/backup.sh`, `ops/restore.sh`, `ops/healthcheck.sh` with `set -euo pipefail`, usage, exit codes 0/1/2/3 tested — `docs/evidence/stage-10-ops.md`
- [x] backups scheduled at `26 2 * * *` UTC (CronJob, timeZone Etc/UTC) — `docs/evidence/stage-05-database.md`
- [x] VM bootstrap automated (user data installs k3s + ECR credential provider) — `docs/evidence/stage-03-terraform.md`
- [x] README troubleshooting section (symptom → cause → check) + Operations section — `docs/evidence/stage-10-ops.md`

### 2. Git workflow (1.5)
- [x] `main` protected: PR required, check `test` required, no force-push, admins included — `docs/evidence/stage-01-repo-setup.md`
- [x] squash-only merges, secret scanning + push protection
- [x] ≥ 8 merged PRs over several days: 16 (#12–#27) on 2026-12-14, 16 and 17
- [x] conventional commit PR titles (squash title = PR title)
- [x] ≥ 3 semver tags + GitHub Releases + `CHANGELOG.md`: v1.0.0, v1.1.0, v1.2.0 (all via `prod` approval); `final` tag after the video link
- [x] `.gitignore` covers `.env`, `*.tfstate*`, `.terraform/`, `*.tfvars`, `*.pem`, `*.key`
- [x] gitleaks clean on full history — CI job `gitleaks` (`fetch-depth: 0`), `docs/evidence/stage-02-ci-gates.md`

### 3. Cloud & network (1.5)
- [x] VPC `10.96.0.0/16`, public `10.96.1.0/24` + private `10.96.2.0/24` — `docs/evidence/stage-03-terraform.md`
- [x] only 80/443 open; access via SSM, no SSH key, 22/6443/3306 closed from laptop — `docs/evidence/stage-03-terraform.md`
- [x] MySQL unreachable from the internet — real mysql client from laptop: ERROR 2003 timeout — `docs/evidence/stage-04-k8s.md`
- [x] instance profile, no cloud keys on VM (stage 3) or in pods (0 AWS key vars) — `docs/evidence/stage-04-k8s.md`

### 4. Docker & registry (1.5)
- [x] multi-stage non-root image ~111 MiB; `id` in pod: uid=10001(app) — `docs/evidence/stage-04-k8s.md`
- [x] ECR tags: git SHA from main + semver `1.0.0` on the same digest, immutable repo, never `latest` — `docs/evidence/stage-09-cd.md`
- [x] `compose.yaml` works locally (app + MySQL) — `docs/evidence/stage-01-compose-local.md` (PR #13)

### 5. Orchestration (2.5)
- [x] k3s single node `v1.37.3+k3s1` built by Terraform/user data — `docs/evidence/stage-03-terraform.md`
- [x] Deployment ≥ 2 replicas, requests/limits, liveness `/healthz`, readiness `/readyz` — `docs/evidence/stage-04-k8s.md`
- [x] Service + Traefik Ingress, reachable at http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com — `docs/evidence/stage-04-k8s.md`
- [x] HPA CPU 50% scaling under load: 2 → 5 replicas at 353 % — `docs/evidence/stage-04-k8s.md`
- [x] ConfigMap + Secret (from SSM via ESO) — `docs/evidence/stage-04-k8s.md`
- [x] MySQL StatefulSet + PVC 5Gi local-path — `docs/evidence/stage-04-k8s.md`
- [x] zero-error rolling update (5017×200) + rollback (4680×200) — `docs/evidence/stage-04-k8s.md`
- [x] manifests in `k8s/` (Kustomize)

### 6. Database, roles, backups (2)
- [x] MySQL 8.4.6 self-hosted (StatefulSet)
- [x] `admin` / `app_rw` / `app_ro` via roles; app_ro can't INSERT, app_rw can't DROP/ALTER/GRANT, admin nothing global — `docs/evidence/stage-05-database.md`
- [x] `validate_password` length 13, special_char_count 0 (short / no-upper / no-digit rejected) — `docs/evidence/stage-05-database.md`
- [x] `/api/admin/check-password` enforces 13 / no symbol — PR #13, test `test_password_policy_variant`
- [x] backups to S3 on schedule, lifecycle 14 days, sha256 alongside — `docs/evidence/stage-05-database.md`
- [x] restore tested from S3 into `campus_restore` (stage 5) and into live `campus` after deleting all routes: data back, healthy — `docs/evidence/stage-10-ops.md`

### 7. Secret management (1.5)
- [x] all secrets in SSM Parameter Store SecureString (set by the owner, never printed)
- [x] delivered by External Secrets Operator 2.15.0 (SecretStore + 2 ExternalSecrets, refresh 1m) — `docs/evidence/stage-06-secrets.md`
- [x] rotation shown: app_rw SSM v2→v3, ESO sync 40 s, dual password → rollout → old rejected, 14495×200 under load — `docs/evidence/stage-06-secrets.md`

### 8. Security checks (1.5)
- [x] gitleaks · Trivy image HIGH/CRITICAL · pip-audit · IaC scan · password-policy job — all required checks — `docs/security-gates.md`
- [x] one PR blocked by a gate + fix — PR #14 (pip-audit, pytest 8.3.5 → 9.0.3), `docs/evidence/stage-02-ci-gates.md`
- [x] IaC scan covers `terraform/` and `k8s/` (job `iac-scan` scans the whole repo)

### 9. Monitoring (1.5)
- [x] kube-prometheus-stack 96.3.1 (trimmed, retention 3d/3GB) scrapes both app replicas, node-exporter, kubelet, kube-state-metrics, mysqld-exporter — `docs/evidence/stage-07-monitoring.md`
- [x] Grafana RED dashboard JSON in repo (`k8s/monitoring/dashboards/`), admin password from SSM via ESO — `docs/evidence/stage-07-monitoring.md`
- [x] 7 alerts incl. 5xx > 1 %, p95 > 500 ms, AppDown, MySQLDown, backups; MySQL stopped on purpose → AppDown + MySQLDown firing in Alertmanager, resolved — `docs/evidence/stage-07-monitoring.md`

### 10. Logging (1)
- [x] Fluent Bit 5.2.1 DaemonSet → CloudWatch Logs `dv-mergen-tlegen-7343-k8s-containers`, retention 7 days (why: in evidence, ADR in stage 11) — `docs/evidence/stage-08-logging.md`
- [x] Logs Insights query by `request_id` from the `X-Request-Id` header → 1 record (pod, path, status, duration) — `docs/evidence/stage-08-logging.md`

### 11. CI/CD (2)
- [x] PR CI (stage 2) · CD on main (SHA tag, run 50014507311) · release `v1.0.0` via `prod` approval by mergentlegen (run 50014877628) — `docs/evidence/stage-09-cd.md`
- [x] documented rollback (`k8s/README.md`); automatic rollback of a broken release under load, 17162×200 — `docs/evidence/stage-09-cd.md`
- [x] OIDC role (main / v* / prod only), used by every CD run; no keys in GitHub secrets — ADR 0005
- [x] Environment `prod` with required reviewer, tags `v*` only

### 12. IaC (1.5)
- [x] Terraform: network, VM/k3s, ECR, buckets+lifecycle, SG, secret placeholders — `terraform/`, `docs/evidence/stage-03-terraform.md`
- [x] clean plan after apply (exit 0); variables/outputs documented in `terraform/README.md` — `docs/evidence/stage-03-terraform.md`
- [x] destroy + apply proof (47 destroyed → 47 added, platform via `ops/bootstrap.sh`, data restored, clean plan, CD green) — `docs/evidence/stage-11-destroy-apply.md`
- [x] state not in git (local, `.gitignore`)

### 13. Documentation (1)
- [x] `REPORT.md` following the course template (student ID + video link still to fill)
- [x] README: Mermaid architecture diagram, deploy / release / rollback, deploy from zero, links (video link pending)
- [x] 5 ADRs in `docs/adr/` (k3s/network, logging, secrets, backups, CD)
- [x] `docs/cost.md` (≈ $77/month, Price List API) + destroy proof `docs/evidence/stage-11-destroy-apply.md`; final teardown after the defence
- [ ] demo video 3–5 min (owner records; link into README + REPORT, then tag `final`)

## Penalties — must stay clean
- [x] no real secret in history / images / CI logs (check every PR with gitleaks)
- [x] DB not reachable from internet: mysql client ERROR 2003 (stage 4), ports closed after the rebuild (stage 11)
- [x] no managed DB
- [x] variant parameters applied everywhere — table in `REPORT.md` section 0

## Notes for next stages
- Dependabot alert: `pytest < 9.0.3` (GHSA-6w46-j5rx-g56g, medium) — will surface in pip-audit (stage 2).
- Required checks on `main`: test, gitleaks, pip-audit, iac-scan, image-scan, password-policy (stage 2).
- After a merge, the other open PR must be updated with main (strict checks).

## Live platform (created 2026-12-16 07:45 UTC)
- node `i-06611a51eec739124`, EIP `3.77.3.120`, URL `http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com` (since destroy + apply on 2026-12-17)
- cost ≈ $2.5/day (t3.large) — tear down after the defence (2026-12-19)
- SSM parameters set by the owner on 2026-12-16 (version 2; app-rw-password rotated to version 3)
- MySQL: roles campus_admin/rw/ro, users admin/app_rw/app_ro; rotation runbook in `k8s/README.md` (init job → rollout restart → discard job)

## Other
- [x] AWS budgets: zero-spend + $20 monthly (50/80/100%)
- [x] working as IAM user `dv-mergen-tlegen-7343-admin`, not root
