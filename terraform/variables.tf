variable "prefix" {
  description = "Variant resource_prefix: start of every cloud and Kubernetes resource name."
  type        = string
  default     = "dv-mergen-tlegen-7343"
}

variable "region" {
  description = "AWS region for everything."
  type        = string
  default     = "eu-central-1"
}

variable "availability_zone" {
  description = "Single AZ for the one-node platform."
  type        = string
  default     = "eu-central-1a"
}

variable "vpc_cidr" {
  description = "Variant vpc_cidr."
  type        = string
  default     = "10.96.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Public subnet (k3s node, ingress on 80/443)."
  type        = string
  default     = "10.96.1.0/24"
}

variable "private_subnet_cidr" {
  description = "Private subnet: no route to the internet (no NAT gateway)."
  type        = string
  default     = "10.96.2.0/24"
}

variable "instance_type" {
  description = "k3s node size. t3.large (8 GiB) fits k3s + app + MySQL + monitoring + logging."
  type        = string
  default     = "t3.large"
}

variable "root_volume_gb" {
  description = "Root EBS volume (gp3, encrypted) for the OS, images and PVCs (local-path)."
  type        = number
  default     = 30
}

variable "k3s_version" {
  description = "Pinned k3s release (stable channel)."
  type        = string
  default     = "v1.37.3+k3s1"
}

variable "ecr_credential_provider_version" {
  description = "kubelet ECR credential provider (cloud-provider-aws) release."
  type        = string
  default     = "v1.37.1"
}

variable "ecr_credential_provider_sha256" {
  description = "sha256 of ecr-credential-provider-linux-amd64 for the version above."
  type        = string
  default     = "f05b9d72cfd73782e75943d746172cbad5bc89a0e42b0cd98b784565f1bfe33e"
}

variable "github_oidc_subject_repo" {
  description = <<-EOT
    Repository part of the GitHub OIDC `sub` claim. This repository uses GitHub's immutable
    subject format `owner@owner_id/repo@repo_id` (see GET /repos/{repo}/actions/oidc/customization/sub),
    so the trust survives renames and cannot be claimed by a re-created repo with the same name.
  EOT
  type        = string
  default     = "mergentlegen@212345820/dv-mergen-tlegen-7343-campus-platform@1496501314"
}

variable "github_repo" {
  description = "owner/name of the GitHub repository allowed to assume the CI role."
  type        = string
  default     = "mergentlegen/dv-mergen-tlegen-7343-campus-platform"
}

variable "backup_retention_days" {
  description = "Variant backup_retention_days: lifecycle expiry on the backup bucket."
  type        = number
  default     = 14
}

variable "secret_parameter_names" {
  description = "SSM SecureString placeholders (paths under /<prefix>/). Real values are set outside Terraform."
  type        = list(string)
  default = [
    "app/secret-key",
    "mysql/root-password",
    "mysql/admin-password",
    "mysql/app-rw-password",
    "mysql/app-ro-password",
    "mysql/exporter-password",
    "grafana/admin-password",
  ]
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention for container logs."
  type        = number
  default     = 7
}
