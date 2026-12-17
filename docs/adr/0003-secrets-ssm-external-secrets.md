# 0003. Secrets: SSM Parameter Store → External Secrets Operator → Kubernetes Secret

- Status: accepted (2026-12-16)

## Context

Seven secrets are needed:
- the app `SECRET_KEY`;
- the MySQL `root`, `admin`, `app_rw`, `app_ro` and `exporter` passwords;
- the Grafana admin password.

None of them may appear in git, images, CI logs or Terraform state in git. They must reach the pods automatically, and rotating one must be possible without downtime. The owner sets the values by hand.

## Decision

- **Store**: SSM Parameter Store, `SecureString`, under `/dv-mergen-tlegen-7343/…`, encrypted with the AWS-managed key `alias/aws/ssm`.
  - Terraform creates every parameter with the placeholder value `PLACEHOLDER-set-outside-terraform` and `lifecycle { ignore_changes = [value] }`.
  - The owner writes the real value with `aws ssm put-parameter --overwrite`. Terraform never knows it, so it is not in the state.
- **Delivery**: External Secrets Operator 2.15.0 (Helm).
  - A namespaced `SecretStore` uses the node instance role. IMDSv2 hop limit 2 lets pods reach it.
  - `ExternalSecret`s refresh every 1 min and create the Kubernetes Secrets `app-secrets`, `mysql-secrets`, `mysql-exporter` and `grafana-admin`.
- **Into the app**: Secret **files** (`SECRET_KEY_FILE`, `DB_PASSWORD_FILE`; mode 0440, `fsGroup` 10001), not environment variables. Files do not show up in `kubectl describe`, crash dumps or child processes.
- **Rotation without downtime** (runbook in `k8s/README.md`), using the MySQL dual password:
  1. put the new value into SSM;
  2. ESO syncs it;
  3. `ALTER USER … RETAIN CURRENT PASSWORD`, so both old and new passwords work;
  4. `rollout restart` of the app;
  5. `DISCARD OLD PASSWORD`.

## Alternatives considered

| Option | Why not |
|---|---|
| Secrets Manager | $0.40 per secret-month (7 secrets ≈ $2.80/month) and built-in rotation Lambdas for RDS, which we do not use. Parameter Store standard tier is free |
| Sealed Secrets / SOPS in git | the ciphertext lives in git and rotation means a commit; the course asks for a cloud secret manager |
| Secrets Store CSI driver | file mount only, more moving parts; ESO also feeds Grafana's admin Secret |
| Terraform `aws_ssm_parameter` with the real value | the value would be in Terraform state and in `*.tfvars` |
| IRSA-style per-pod roles | k3s has no EKS pod identity. An OIDC issuer for k3s would need a public S3 discovery doc, which is too much for one node |

## Consequences

- No secret value is in the repository, the images or the CI logs. gitleaks runs on the full history in CI, and the image scan for secrets is clean ([stage-11-final-state](../evidence/stage-11-final-state.md)).
- Rotation is proven: app_rw went from v2 to v3, 14495 requests got 200 and none failed ([stage-06](../evidence/stage-06-secrets.md)).
- **Trade-off: any pod on the node can use the node role** through IMDS, because of hop limit 2. So the node role is kept narrow:
  - `ssm:GetParameter*` on `/dv-mergen-tlegen-7343/*`;
  - the two buckets;
  - one log group;
  - ECR pull.

  Only the project's workloads run on the node.
- After `terraform destroy` the values are gone with the parameters, and the owner sets them again. `ops/bootstrap.sh` refuses to start while any of them is still the placeholder.
