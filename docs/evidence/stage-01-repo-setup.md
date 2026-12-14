# Stage 1 evidence — repository setup

Captured: 2026-12-14 16:19 UTC

## Merge settings (squash only)
```
{"allow_merge_commit":false,"allow_rebase_merge":false,"allow_squash_merge":true,"delete_branch_on_merge":true,"squash_merge_commit_title":"PR_TITLE","visibility":"public"}
```

## Secret scanning / push protection
```
{"push_protection":"enabled","secret_scanning":"enabled"}
```

## Branch protection on `main`
```
{"allow_deletions":false,"allow_force_pushes":false,"enforce_admins":true,"linear_history":true,"pr_required":true,"required_checks":["test"],"strict":true}
```
Required approvals = 0: GitHub does not let an author approve their own PR in a solo repo; the gate is the required passing check + PR-only changes, enforced for admins too.

## Environment `prod`
```
{"name":"prod","rules":[{"reviewers":["mergentlegen"],"type":"required_reviewers"},{"reviewers":[],"type":"branch_policy"}]}
{"name":"v*","type":"tag"}
```

## AWS budgets (account owner, profile dv-mergen)
```
-------------------------------------------------------------
|                      DescribeBudgets                      |
+-------+---------------------------------------+-----------+
| limit |                 name                  |   unit    |
+-------+---------------------------------------+-----------+
|  20.0 |  dv-mergen-tlegen-7343-monthly-20usd  |  MONTHLY  |
|  1.0  |  dv-mergen-tlegen-7343-zero-spend     |  MONTHLY  |
+-------+---------------------------------------+-----------+
```

## Issues per stage
```
#1 Stage 1: repository setup, variant theme, local compose
#2 Stage 2: CI with blocking security gates
#3 Stage 3: Terraform platform (VPC 10.96.0.0/16, EC2 + k3s, ECR, S3, IAM, OIDC)
#4 Stage 4: app + MySQL on k3s
#5 Stage 5: database roles, password policy, backups, restore
#6 Stage 6: secrets from SSM Parameter Store via External Secrets Operator
#7 Stage 7: monitoring and alerts
#8 Stage 8: logs to CloudWatch with Fluent Bit
#9 Stage 9: CD and releases
#10 Stage 10: ops scripts
#11 Stage 11: docs, ADRs, cost, destroy/apply proof, report
```
