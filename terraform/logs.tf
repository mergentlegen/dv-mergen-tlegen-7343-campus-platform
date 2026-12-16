# Container logs: Fluent Bit (DaemonSet on the node) -> CloudWatch Logs (variant logging_stack).
# Retention 7 days: enough to investigate an incident from last week, keeps storage cost ~0.
resource "aws_cloudwatch_log_group" "containers" {
  name              = "${var.prefix}-k8s-containers"
  retention_in_days = var.log_retention_days
}
