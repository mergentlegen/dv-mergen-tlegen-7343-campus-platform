# Security gates (CI)

Workflow: [`.github/workflows/ci.yml`](../.github/workflows/ci.yml). It runs on every pull request and on every push to `main`.
Every job is a **required status check** in the branch protection of `main` (admins included), so a red gate blocks the merge.

| Gate | Tool | Job | What makes it fail | Blocking |
|---|---|---|---|---|
| Lint + tests | ruff, pytest | `test` | lint/format error, failing test | yes |
| Secrets | gitleaks 8.30.1 | `gitleaks` | any finding in the **whole git history** (`fetch-depth: 0`) | yes |
| Dependencies | pip-audit 2.10.1 | `pip-audit` | any known vulnerability in `requirements.txt` or `requirements-dev.txt` | yes |
| IaC / manifests | `trivy config` 0.77.0 | `iac-scan` | HIGH/CRITICAL misconfiguration in Terraform, Kubernetes YAML, Dockerfile | yes |
| Image | `trivy image` 0.77.0 | `image-scan` | HIGH/CRITICAL vulnerability **that has a fix** | yes |
| Password policy | `scripts/ci/check-password-policy.sh` | `password-policy` | a weak example accepted, a strong one rejected, or the app policy ≠ variant (min length 13, symbol not required) | yes |

Supply chain of the pipeline itself: GitHub actions are pinned to commit SHAs; gitleaks and trivy are downloaded at a pinned version and verified with `sha256sum -c` against the release checksums.

## Accepted exceptions

| Gate | Exception | Reason | Review |
|---|---|---|---|
| `image-scan` | `--ignore-unfixed`: HIGH findings in Debian 13 base packages with status `affected` / `fix_deferred` and no fixed version (util-linux, ncurses, sqlite3, systemd libs, dpkg, perl-base, acl). | There is no patched package to upgrade to; the Dockerfile already runs `apt-get upgrade` on every build, so a fix is picked up as soon as Debian ships it and the gate then enforces it. None of these tools is used by the app at runtime (no mount/login/nsenter in a non-root container). | Re-checked on every build; any finding that gets a fix fails the gate. |
| `iac-scan` | AWS-0104 (CRITICAL): node security group allows all outbound traffic — `terraform/network.tf`, inline `#trivy:ignore`. | No NAT gateway and no VPC endpoints (cost). The node must reach SSM, ECR, S3, k3s/Helm downloads over HTTPS. Inbound stays limited to 80/443. | Revisit if VPC endpoints are added. |
| `iac-scan` | AWS-0132 (HIGH): S3 buckets use SSE-S3 (AES256) instead of a customer-managed KMS key — `terraform/s3.tf`. | Data is still encrypted at rest; a CMK costs $1/month per key plus requests and adds nothing for this project's threat model. Buckets are private, TLS-only, public access blocked. | — |

No other exceptions.
