# Secret placeholders in SSM Parameter Store (SecureString, AWS-managed key
# aws/ssm). Terraform only creates them with a dummy value; the real values
# are set by the owner with `aws ssm put-parameter --overwrite` and Terraform
# ignores them afterwards, so they never appear in code or in state.

resource "aws_ssm_parameter" "secret" {
  for_each = toset(var.secret_parameter_names)

  name        = "/${var.prefix}/${each.value}"
  description = "Set outside Terraform (aws ssm put-parameter --overwrite)"
  type        = "SecureString"
  tier        = "Standard"
  value       = "PLACEHOLDER-set-outside-terraform"

  lifecycle {
    ignore_changes = [value]
  }
}
