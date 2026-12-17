# Cost estimate and teardown

Region eu-central-1 (Frankfurt), on-demand prices from the **AWS Price List API** (`aws pricing get-products`, 2026-12-17). These are the same prices the Pricing Calculator uses. A month is 730 h.

## Monthly estimate while running

| Item | Quantity | Unit price | $/month |
|---|---|---|---|
| EC2 t3.large (Linux, on-demand) | 730 h | $0.096 / h | 70.08 |
| EBS gp3 root volume | 30 GB | $0.0952 / GB-month | 2.86 |
| Public IPv4 address (Elastic IP, in use) | 730 h | $0.005 / h | 3.65 |
| S3 Standard: backups (≤ 14 dumps of ~1 KB) + attachments | < 1 GB | $0.0245 / GB-month | < 0.05 |
| ECR storage (~110 MiB per image, a few dozen tags) | ~1–2 GB | $0.10 / GB-month | ~0.15 |
| CloudWatch Logs ingestion (request logs, ~10 MB/day) | ~0.3 GB | $0.63 / GB | ~0.20 |
| CloudWatch Logs storage (7-day retention) | < 0.1 GB | $0.0324 / GB-month | < 0.01 |
| SSM Parameter Store (standard tier), KMS `aws/ssm`, IAM, OIDC, VPC, IGW, SG | — | free | 0 |
| Data transfer out (first 100 GB/month free) | < 1 GB | — | 0 |
| **Total** | | | **≈ $77 / month ≈ $2.55 / day** |

Cost per area: compute is 91 %, the public IPv4 address 5 % and storage 4 %. Everything else is noise.

## What the design avoided (ADR 0001)

| Usual component | $/month | Replaced by |
|---|---|---|
| EKS control plane | 73.00 | k3s on the node |
| NAT gateway (+ data processing) | 37.96+ | node in the public subnet, SG 80/443 inbound only |
| Application Load Balancer | ~19.71+ | Traefik on the node |
| RDS db.t3.micro MySQL | ~15+ | MySQL StatefulSet (and RDS is not allowed anyway) |
| Secrets Manager, 7 secrets | 2.80 | SSM Parameter Store standard |

## Actual spend

| Period | Amount |
|---|---|
| Project lifetime: about 4 days of the node running, 2026-12-16 → 2026-12-19 | ≈ $10 |

- **Cost Explorer**, 2026-12-01 → 12-17, before credits, data lags about 1 day:
  - EC2 compute $0.96;
  - VPC (public IPv4) $0.06;
  - EC2-other (EBS) $0.03;
  - S3 $0.01;
  - total **$1.06**, all covered by the account credits.
- **Budgets** (created before any resource):
  - `dv-mergen-tlegen-7343-zero-spend`: $1;
  - `dv-mergen-tlegen-7343-monthly-20usd`: alerts at 50/80/100 % and on forecast.
- Every resource carries the tag `Project=dv-mergen-tlegen-7343` (provider `default_tags`), so cost can be filtered by project.

## Cheaper options if this ran longer

1. **Stop the instance** outside demo hours. Then the cost is only EBS + IPv4, about $0.22/day, but `terraform apply` would show drift in the instance state.
2. **t3.medium (4 GiB)** would halve the compute ($35/month). It needs a smaller monitoring stack (no Grafana, or Prometheus agent mode).
3. **Spot** t3.large: about −60 %. It can be interrupted, which is fine for a course and not for production on a single node.
4. **A 1-year Savings Plan**: about −30 %. It makes no sense for a week-long project.

## Teardown

- **Rehearsed on 2026-12-17.**
  - `terraform destroy` removed all **47** resources: instance, EIP, VPC, buckets with their content, ECR with images, IAM, OIDC, SSM parameters, log group.
  - Afterwards the checks showed 0 instances, 0 buckets, 0 parameters, and the site was unreachable.
  - The full output is in [stage-11-destroy-apply.md](evidence/stage-11-destroy-apply.md).
- **Final teardown** after the defence (2026-12-19), the same way:

```bash
ops/backup.sh                     # optional: keep the last dump off-cloud first
terraform -chdir=terraform destroy
aws ec2 describe-instances --filters Name=tag:Project,Values=dv-mergen-tlegen-7343 \
  Name=instance-state-name,Values=pending,running,stopped --query 'length(Reservations)'   # expect 0
```

Left on purpose after teardown, because they cost nothing: the two budgets and the GitHub repository with its Releases.
