# 0002. Logs: Fluent Bit DaemonSet → CloudWatch Logs, 7-day retention

- Status: accepted (2026-12-17)
- Variant: `logging_stack: cloud-logging-fluentbit`

## Context

The app writes one JSON line per request, with `request_id`, `method`, `path`, `status` and `duration_ms`. The same id is returned in the `X-Request-Id` header. Logs must be collected centrally, searchable by `request_id`, and kept for a stated period. Pods are replaced on every deploy, so `kubectl logs` loses history.

## Decision

- **Collection**: Fluent Bit 5.2.1 as a DaemonSet (Helm `fluent/fluent-bit` 0.59.0, values in `k8s/logging/fluent-bit-values.yaml`).
  - It tails `/var/log/containers/*_dv-mergen-tlegen-7343*_*.log`, the project namespaces only.
  - It skips its own logs, so it cannot loop on itself.
  - It parses CRI and merges the JSON app log with Kubernetes metadata (`Merge_Log On`).
- **Storage**: one CloudWatch log group, `dv-mergen-tlegen-7343-k8s-containers`, created by Terraform (`terraform/logs.tf`).
  - One stream per pod and container: `<namespace>.<pod>.<container>`.
  - `auto_create_group Off`, so Fluent Bit cannot create groups without a retention.
- **Credentials**: the node role, statement `WriteContainerLogs`, scoped to that single log group. There are no keys.
- **Retention: 7 days** (`var.log_retention_days`). Why:
  - Logs are for **debugging recent requests**: an alert fires, and the matching requests are found within minutes or hours. 7 days covers an incident over a weekend.
  - Metrics are kept for 3 days in Prometheus, and longer trends come from metrics, not logs.
  - Backups are kept for 14 days because they are the data. Logs are not the data and hold no audit trail that the course requires.
  - Cost and privacy: request logs contain client IPs, so keeping them shorter is the safer default. Storage is $0.0324/GB-month and ingestion $0.63/GB, which is negligible either way, so cost is not the deciding factor.
- **Search**: CloudWatch Logs Insights, `filter request_id = "<id>"` (query in `k8s/README.md`).

## Alternatives considered

| Option | Why not |
|---|---|
| Loki + Grafana in the cluster | uses RAM and disk on the single node; the logs die with the node, so you lose them exactly when you need them |
| EFK / OpenSearch | several GiB of RAM, or a paid managed domain |
| CloudWatch agent | not the variant; Fluent Bit is lighter and Kubernetes-aware |
| Retention 1 day / 30+ days | 1 day is too short for a weekend incident; 30 days keeps personal data (IPs) longer than any use we have |

## Consequences

- Logs survive pod restarts, a node loss and the `terraform destroy` of the cluster. The group itself is Terraform-managed, so a full destroy removes it too.
- Request tracing works: [stage-08](../evidence/stage-08-logging.md) shows it before the rebuild, and [stage-11-final-state](../evidence/stage-11-final-state.md) shows it after.
- Fluent Bit exposes metrics (ServiceMonitor), so a broken shipper is visible in Prometheus.
