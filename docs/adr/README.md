# Architecture decision records

| # | Decision | Status |
|---|---|---|
| [0001](0001-k3s-single-node-public-subnet.md) | k3s on one t3.large node in the public subnet, no NAT, no EKS, no load balancer; MySQL in the cluster behind ClusterIP | accepted |
| [0002](0002-logging-fluent-bit-cloudwatch.md) | Container logs: Fluent Bit DaemonSet → CloudWatch Logs, 7-day retention | accepted |
| [0003](0003-secrets-ssm-external-secrets.md) | Secrets: SSM Parameter Store SecureString → External Secrets Operator → Kubernetes Secret files | accepted |
| [0004](0004-mysql-backups-to-s3.md) | MySQL backups: nightly `mysqldump` CronJob → S3, 14-day lifecycle, tested restore Jobs | accepted |
| [0005](0005-cd-oidc-ssm-run-command.md) | CD: GitHub OIDC role → ECR + SSM Run Command on the node; releases behind Environment `prod` | accepted |

Format: context → decision → alternatives → consequences. Each record links to the code and evidence.
