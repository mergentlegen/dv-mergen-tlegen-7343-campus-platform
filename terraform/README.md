# Terraform — dv-mergen-tlegen-7343 platform (AWS, eu-central-1)

Everything in the cloud is created here; nothing is clicked in the console.

| File | What it creates |
|---|---|
| `network.tf` | VPC `10.96.0.0/16`, public subnet `10.96.1.0/24`, private subnet `10.96.2.0/24` (no NAT), IGW, route tables, node security group (in: 80/443 only), locked default SG |
| `compute.tf` + `templates/user-data.sh.tftpl` | EC2 `t3.large` Ubuntu 24.04, IMDSv2, encrypted gp3, Elastic IP; user data installs k3s (pinned) + kubelet ECR credential provider |
| `iam.tf` | node role + instance profile (SSM, ECR pull, S3, SSM parameters), GitHub OIDC provider + CI role (main / `v*` tags / `prod` env of this repo only) |
| `ecr.tf` | ECR repo `dv-mergen-tlegen-7343-campus-app` (immutable tags, scan on push, lifecycle) |
| `s3.tf` | `dv-mergen-tlegen-7343-db-backups` (expire after 14 days) and `dv-mergen-tlegen-7343-app-files`; private, SSE, TLS-only, versioned |
| `ssm.tf` | SecureString placeholders under `/dv-mergen-tlegen-7343/…` (values set outside Terraform) |

All resources carry `Project=dv-mergen-tlegen-7343` (provider `default_tags`) and names start with the prefix.

## Use

```bash
cd terraform
export AWS_PROFILE=dv-mergen
terraform init
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

Node shell without SSH: `aws ssm start-session --target "$(terraform output -raw node_instance_id)"`.

State is local (`terraform.tfstate`, gitignored) and never committed.

## Variables

All have defaults matching the variant; see `variables.tf` for descriptions. Main ones: `prefix`, `region`, `vpc_cidr`, `public_subnet_cidr`, `private_subnet_cidr`, `instance_type`, `k3s_version`, `github_repo`, `backup_retention_days` (14), `secret_parameter_names`.

## Outputs

`vpc_id`, `vpc_cidr`, `subnets`, `node_instance_id`, `node_public_ip`, `app_url`, `ecr_repository_url`, `backups_bucket`, `files_bucket`, `github_actions_role_arn`, `node_role_arn`, `secret_parameters`.
