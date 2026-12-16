# Stage 8 evidence — logs: Fluent Bit → CloudWatch Logs

Captured: 2026-12-17 (UTC 2026-12-16 evening). Helm release `dv-mergen-tlegen-7343-logging` = fluent/fluent-bit 0.59.0 (Fluent Bit 5.2.1) in namespace `dv-mergen-tlegen-7343-logging`, values [`k8s/logging/fluent-bit-values.yaml`](../../k8s/logging/fluent-bit-values.yaml). Log group and IAM: [`terraform/logs.tf`](../../terraform/logs.tf), [`terraform/iam.tf`](../../terraform/iam.tf).

## Pipeline
```
container stdout (app writes JSON with request_id) -> /var/log/containers/*_dv-mergen-tlegen-7343*_*.log
  -> Fluent Bit DaemonSet: tail (cri) -> kubernetes filter (Merge_Log: JSON fields become top-level)
  -> cloudwatch_logs output (node instance role via IMDSv2, no keys)
  -> log group dv-mergen-tlegen-7343-k8s-containers, stream <namespace>.<pod>.<container>, retention 7 days
```
The node role may only `logs:CreateLogStream`, `logs:PutLogEvents` and `logs:DescribeLogStreams` on this one group. The group itself comes from Terraform, so `auto_create_group` is Off.

## Terraform apply
```
aws_cloudwatch_log_group.containers: Creation complete after 4s [id=dv-mergen-tlegen-7343-k8s-containers]
aws_iam_role_policy.node: Modifications complete after 2s
Apply complete! Resources: 1 added, 1 changed, 0 destroyed.     (re-plan: no changes)
$ aws logs describe-log-groups --log-group-name-prefix dv-mergen-tlegen-7343
dv-mergen-tlegen-7343-k8s-containers	retentionInDays=7
```

## Why 7 days
- That is long enough to investigate any incident from the last week, including a failed nightly backup or anything since the previous demo. Metrics (Prometheus, 3 days) give the trend; logs give the detail of single requests.
- Cost: ingestion is about $0.63/GB and storage is billed per GB-month. Our volume is tens of MB a day, which fits the free 5 GB/month. A longer retention would only add stored GB with no use for a course platform.
- Logs are shipped only from the project namespaces; `kube-system` and Fluent Bit itself are excluded to cut noise and volume.

## Streams created (one per container)
```
dv-mergen-tlegen-7343-eso.dv-mergen-tlegen-7343-eso-external-secrets.external-secrets
dv-mergen-tlegen-7343-monitoring.dv-mergen-tlegen-7343-kps-operator.kube-prometheus-stack
dv-mergen-tlegen-7343-monitoring.dv-mergen-tlegen-7343-monitoring-grafana.grafana-sc-dashboard
dv-mergen-tlegen-7343-monitoring.dv-mergen-tlegen-7343-monitoring-grafana.grafana-sc-datasources
dv-mergen-tlegen-7343-monitoring.prometheus-dv-mergen-tlegen-7343-kps-prometheus-0.config-reloader
dv-mergen-tlegen-7343-monitoring.prometheus-dv-mergen-tlegen-7343-kps-prometheus-0.prometheus
dv-mergen-tlegen-7343.dv-mergen-tlegen-7343-app.app
dv-mergen-tlegen-7343.dv-mergen-tlegen-7343-app.app
dv-mergen-tlegen-7343.dv-mergen-tlegen-7343-mysql-0.mysql
```

## Following one request by `request_id`
```
$ curl -si -X POST http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes -H 'content-type: application/json' -d '{"title":"Metro 1: Raiymbek - Alatau",...}'
HTTP/1.1 201 Created
X-Request-Id: 2d8de9dc033946bc
$ curl -si http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes/999   # a 404, request_id from the response header
x-request-id: 84ebcb29b80544e1

$ aws logs start-query --log-group-name dv-mergen-tlegen-7343-k8s-containers --query-string 'fields @timestamp, kubernetes.namespace_name as ns, kubernetes.pod_name as pod, level, msg, method, path, status, duration_ms | filter request_id = "84ebcb29b80544e1" | sort @timestamp desc'
$ aws logs get-query-results --query-id <id>
{"status":"Complete","matched":1.0}
{"@timestamp":"2026-12-16 20:25:15.738","ns":"dv-mergen-tlegen-7343","pod":"dv-mergen-tlegen-7343-app-76cb846c77-sqvhl","level":"INFO","msg":"request","method":"GET","path":"/api/routes/999","status":"404","duration_ms":"5.2"}

# one full record as stored in CloudWatch (JSON app log merged with Kubernetes metadata)
{
  "stream": "dv-mergen-tlegen-7343.dv-mergen-tlegen-7343-app-76cb846c77-sqvhl.app",
  "message": {
    "time": "2026-12-16T20:25:15.73817851Z",
    "stream": "stdout",
    "_p": "F",
    "ts": "2026-12-16T20:25:15.737+00:00",
    "level": "INFO",
    "logger": "campus",
    "msg": "request",
    "request_id": "84ebcb29b80544e1",
    "method": "GET",
    "path": "/api/routes/999",
    "status": 404,
    "duration_ms": 5.2,
    "kubernetes": {
      "pod_name": "dv-mergen-tlegen-7343-app-76cb846c77-sqvhl",
      "namespace_name": "dv-mergen-tlegen-7343",
      "pod_id": "81664f6f-35de-4c0b-a498-1755df2ccba8",
      "host": "dv-mergen-tlegen-7343-k3s-node-1",
      "pod_ip": "10.42.0.49",
      "container_name": "app",
      "docker_id": "5bfa2531221d8a2300e8274cdd280f5532c576d97e7e5277e6c6f7edc64e1206",
      "container_hash": "360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app@sha256:1c8ba61ad96b8b3cc02d10577a19bd333d3669bf8d961beba377d305c94be0df",
      "container_image": "360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:3731e7c"
    }
  }
}
```
The `request_id` returned to the client in `X-Request-Id` finds exactly one log record, with the pod that served it, method, path, status and duration.
