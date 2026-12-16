output "vpc_id" {
  description = "VPC with the variant CIDR."
  value       = aws_vpc.main.id
}

output "vpc_cidr" {
  description = "Variant vpc_cidr."
  value       = aws_vpc.main.cidr_block
}

output "subnets" {
  description = "Public and private subnet IDs and CIDRs."
  value = {
    public  = { id = aws_subnet.public.id, cidr = aws_subnet.public.cidr_block }
    private = { id = aws_subnet.private.id, cidr = aws_subnet.private.cidr_block }
  }
}

output "node_instance_id" {
  description = "k3s node; connect with: aws ssm start-session --target <id>."
  value       = aws_instance.node.id
}

output "node_public_ip" {
  description = "Elastic IP of the node."
  value       = aws_eip.node.public_ip
}

output "app_url" {
  description = "App URL through Traefik ingress (HTTP)."
  value       = "http://${aws_eip.node.public_dns}"
}

output "ecr_repository_url" {
  description = "Push images here, tagged with git SHA and semver."
  value       = aws_ecr_repository.app.repository_url
}

output "backups_bucket" {
  description = "MySQL backups bucket (expires after backup_retention_days)."
  value       = aws_s3_bucket.backups.id
}

output "files_bucket" {
  description = "App attachments bucket (STORAGE_BACKEND=s3)."
  value       = aws_s3_bucket.files.id
}

output "github_actions_role_arn" {
  description = "Role assumed by GitHub Actions through OIDC."
  value       = aws_iam_role.github_actions.arn
}

output "node_role_arn" {
  description = "Instance role of the k3s node."
  value       = aws_iam_role.node.arn
}

output "secret_parameters" {
  description = "SSM SecureString placeholders to fill outside Terraform."
  value       = sort([for p in aws_ssm_parameter.secret : p.name])
}

output "container_log_group" {
  description = "CloudWatch Logs group for container logs (Fluent Bit)."
  value       = aws_cloudwatch_log_group.containers.name
}
