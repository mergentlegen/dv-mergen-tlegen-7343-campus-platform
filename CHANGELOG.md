# Changelog

All notable changes to this project. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow [Semantic Versioning](https://semver.org/).
Each version is a git tag `vX.Y.Z` and a GitHub Release. The container image `dv-mergen-tlegen-7343-campus-app:X.Y.Z` is the `main` SHA image, promoted after approval in Environment `prod`.

## [Unreleased] — tag `final`

### Added
- `ops/ui.sh` opens Grafana / Prometheus / Alertmanager on localhost through an SSM tunnel; `ops/find-request.sh` finds a request in CloudWatch Logs by `request_id`; `docs/demo.md` (#28).
- Demo video link in README and REPORT (#31).

### Fixed
- CI tool downloads retry on transient network errors (#30, closes #29).

## [1.2.0] - 2026-12-17

### Added
- Architecture diagram in the README; ADRs 0001–0005 (k3s/network, logging, secrets, backups, CD) (#27).
- Cost estimate and teardown plan (`docs/cost.md`), `REPORT.md` following the course template (#27).
- Proof that the whole platform can be destroyed and rebuilt from code: `terraform destroy` + `apply`, then `ops/bootstrap.sh`, then data restore (#26).
- Final-state evidence after the rebuild: node identity, pod-failure drill under load, image secret scan, Prometheus targets, `request_id` trace (#27).

### Changed
- README "Deploy from zero" states the length rules for secrets (#26).

## [1.1.0] - 2026-12-17

### Added
- `ops/healthcheck.sh`, `ops/backup.sh`, `ops/restore.sh` (`set -euo pipefail`, exit codes 0/1/2/3); hourly external health check workflow; README Operations and Troubleshooting sections (#24).
- `ops/bootstrap.sh` deploys everything above Terraform from zero (#25).

### Changed
- CD and `ops/` find the node id and URL through GitHub variables and the instance tag, not hard-coded values (#25).
- Stage 9 CD evidence; automatic rollbacks are annotated on the Deployment (#23).

### Fixed
- OIDC trust uses GitHub's immutable subject (`owner@id/repo@id`); SSM deploy commands run in POSIX `sh` (#22).

## [1.0.0] - 2026-12-17

First production release, deployed through Environment `prod` with approval.

### Added
- CD: image with the git SHA tag on every merge to `main`, deployed to k3s through the GitHub OIDC role and SSM Run Command; `v*` tags promote the same digest to semver after approval; automatic rollback on a failed rollout (#21).
- Logging: Fluent Bit DaemonSet → CloudWatch Logs, 7-day retention, `request_id` tracing (#20).
- Monitoring: kube-prometheus-stack, mysqld-exporter, Grafana RED dashboard (JSON in git), 7 alert rules including 5xx > 1 % and p95 > 500 ms (#19).
- Secret rotation from SSM via External Secrets Operator with the MySQL dual password, no downtime (#18).
- MySQL roles `admin` / `app_rw` / `app_ro` with least privilege, `validate_password` (13 chars, no symbol), nightly backups to S3 (`26 2 * * *` UTC, 14-day lifecycle) and restore Jobs (#17).
- k3s manifests: app Deployment (2+ replicas, probes, limits, HPA 50 %), Traefik Ingress, MySQL StatefulSet + PVC, NetworkPolicy, ESO secrets (#16).
- Terraform: VPC 10.96.0.0/16, public/private subnets, SG 80/443, t3.large k3s node (user data), ECR, S3 buckets, IAM instance profile, GitHub OIDC role, SSM placeholders (#15).
- CI gates, all blocking: lint/tests, gitleaks (full history), pip-audit, Trivy config (IaC), Trivy image (HIGH/CRITICAL), password-policy check (#14).
- Theme "Transport routes" and the variant password policy (min 13, no symbol required) (#13).
- Project rules, progress checklist (#12).

[Unreleased]: https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/compare/v1.2.0...final
[1.2.0]: https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/releases/tag/v1.0.0
