# Stage 7 evidence — monitoring and alerts

Captured: 2026-12-17 (UTC times below are 2026-12-16 evening). Helm release `dv-mergen-tlegen-7343-monitoring` = kube-prometheus-stack 96.3.1 in namespace `dv-mergen-tlegen-7343-monitoring`; values [`k8s/monitoring/kube-prometheus-stack-values.yaml`](../../k8s/monitoring/kube-prometheus-stack-values.yaml). Objects: [`k8s/monitoring/`](../../k8s/monitoring/), exporter [`k8s/mysql-exporter.yaml`](../../k8s/mysql-exporter.yaml).

## Trimmed stack (small limits, short retention)
```
storage.tsdb.retention.time=3d  storage.tsdb.retention.size=3GiB
POD                                                               CPU_REQ     MEM_LIM
alertmanager-dv-mergen-tlegen-7343-kps-alertmanager-0             10m         128Mi
dv-mergen-tlegen-7343-kps-operator-748d8bf684-khgfk               20m         192Mi
dv-mergen-tlegen-7343-monitoring-grafana-6b8f868bdc-sjcmj         5m,5m,20m   128Mi,128Mi,256Mi
dv-mergen-tlegen-7343-monitoring-kube-state-metrics-74899696rc6   10m         128Mi
dv-mergen-tlegen-7343-monitoring-prometheus-node-exporter-9tlrm   10m         64Mi
prometheus-dv-mergen-tlegen-7343-kps-prometheus-0                 100m        1536Mi
```
Node after install: CPU 35 %, memory 44 % of the t3.large (`kubectl top node`).

## Scrape targets — every app replica, mysqld-exporter, node, kubelet, kube-state-metrics
```
      1 up apiserver 10.96.1.158:6443
      1 up coredns coredns-b665f9f77-b4jnb
      1 up dv-mergen-tlegen-7343-app dv-mergen-tlegen-7343-app-76cb846c77-7scsz
      1 up dv-mergen-tlegen-7343-app dv-mergen-tlegen-7343-app-76cb846c77-sqvhl
      2 up dv-mergen-tlegen-7343-kps-alertmanager alertmanager-dv-mergen-tlegen-7343-kps-alertmanager-0
      1 up dv-mergen-tlegen-7343-kps-operator dv-mergen-tlegen-7343-kps-operator-748d8bf684-khgfk
      2 up dv-mergen-tlegen-7343-kps-prometheus prometheus-dv-mergen-tlegen-7343-kps-prometheus-0
      1 up dv-mergen-tlegen-7343-monitoring-grafana dv-mergen-tlegen-7343-monitoring-grafana-6b8f868bdc-sjcmj
      1 up dv-mergen-tlegen-7343-mysql-exporter dv-mergen-tlegen-7343-mysql-exporter-f98c45f4f-8rgdt
      1 up kube-state-metrics dv-mergen-tlegen-7343-monitoring-kube-state-metrics-74899696rc6
      3 up kubelet 10.96.1.158:10250
      1 up node-exporter dv-mergen-tlegen-7343-monitoring-prometheus-node-exporter-9tlrm
```

## mysqld-exporter (MySQL user `exporter`, role `campus_monitor`: PROCESS, REPLICATION CLIENT, SELECT on performance_schema)
```
mysql_global_status_threads_connected 6
mysql_up 1
mysql_version_info{innodb_version="8.4.6",version="8.4.6",version_comment="MySQL Community Server - GPL"} 1
```

## Grafana: admin password from SSM via ESO, RED dashboard from git
Dashboard JSON: [`k8s/monitoring/dashboards/dv-mergen-tlegen-7343-red.json`](../../k8s/monitoring/dashboards/dv-mergen-tlegen-7343-red.json), loaded by the Grafana sidecar from a ConfigMap. Grafana is ClusterIP only (`kubectl port-forward` through the SSM tunnel).
```
login with SSM password: HTTP 200
login with wrong password: HTTP 401
$ curl -u admin:*** :13000/api/search?query=dv-mergen
dv-mergen-tlegen-7343-red | dv-mergen-tlegen-7343 — Transport routes RED
```

```
# PromQL from the dashboard panels (via Prometheus API), 20:06Z, after 150 s of load (hey -c 5 -q 10)
## Rate: sum by (route) (rate(http_requests_total{route!="/metrics"}[1m]))
/readyz 0.7999999999999999
/api/routes 34.55555555555556
/healthz 0.39999999999999997
unmatched 0
/ 0
## Errors: dv_mergen_tlegen_7343:http_5xx_ratio_pct:rate5m
## Duration: dv_mergen_tlegen_7343:http_p95_ms:rate5m
 18.355103505777564
## mysql_up / db_up
 1
 1
```
(The 5xx ratio returned no series when there were no 5xx at all; the rule now uses `or vector(0)` and returns 0.)

## Alert rules (variant thresholds: 5xx > 1 %, p95 > 500 ms)
| Alert | for | expression |
|---|---|---|
| DvMergenTlegen7343HighErrorRate | for 120s | dv_mergen_tlegen_7343:http_5xx_ratio_pct:rate5m > 1 |
| DvMergenTlegen7343HighLatencyP95 | for 300s | dv_mergen_tlegen_7343:http_p95_ms:rate5m > 500 |
| DvMergenTlegen7343AppDown | for 60s | sum(up{namespace="dv-mergen-tlegen-7343",service="dv-mergen-tlegen-7343-app"}) == 0 or absent(up{namespace="dv-mergen-tlegen-7343",service="dv-mergen-tlegen-7343-app"}) |
| DvMergenTlegen7343HpaAtMax | for 600s | kube_horizontalpodautoscaler_status_current_replicas{namespace="dv-mergen-tlegen-7343"} >= kube_horizontalpodautoscaler_spec_max_replicas{namespace="dv-mergen-tlegen-7343"} |
| DvMergenTlegen7343MySQLDown | for 60s | max(mysql_up{namespace="dv-mergen-tlegen-7343"}) < 1 or absent(mysql_up{namespace="dv-mergen-tlegen-7343"}) |
| DvMergenTlegen7343BackupFailed | for 0s | kube_job_status_failed{job_name=~"dv-mergen-tlegen-7343-mysql-backup.*",namespace="dv-mergen-tlegen-7343"} > 0 |
| DvMergenTlegen7343BackupMissing | for 0s | time() - max(kube_cronjob_status_last_successful_time{cronjob="dv-mergen-tlegen-7343-mysql-backup",namespace="dv-mergen-tlegen-7343"}) > 26 * 3600 |

## Intentional firing: MySQL stopped for ~7 minutes
```
# Intentional failure: stop MySQL (20:07:45Z)
$ kubectl scale statefulset dv-mergen-tlegen-7343-mysql --replicas=0
statefulset.apps/dv-mergen-tlegen-7343-mysql scaled
t+30s  GET /api/routes=503  5xx%=0  alerts: 
t+60s  GET /api/routes=503  5xx%=0  alerts: DvMergenTlegen7343AppDown=pending  DvMergenTlegen7343MySQLDown=pending
t+90s  GET /api/routes=503  5xx%=0  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=pending
t+120s  GET /api/routes=503  5xx%=0  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=firing
t+150s  GET /api/routes=503  5xx%=0  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=firing
t+180s  GET /api/routes=503  5xx%=0  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=firing
t+210s  GET /api/routes=503  5xx%=0  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=firing
t+240s  GET /api/routes=503  5xx%=0  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=firing
t+270s  GET /api/routes=503  5xx%=null  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=firing
t+300s  GET /api/routes=503  5xx%=null  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=firing
t+330s  GET /api/routes=503  5xx%=null  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=firing
t+360s  GET /api/routes=503  5xx%=null  alerts: DvMergenTlegen7343AppDown=firing  DvMergenTlegen7343MySQLDown=firing

$ curl http://127.0.0.1:19093/api/v2/alerts   # Alertmanager, 20:14:42Z
active  DvMergenTlegen7343AppDown  severity=critical  since=2026-12-16T20:09:27.012Z  no app replica can be scraped
active  DvMergenTlegen7343MySQLDown  severity=critical  since=2026-12-16T20:09:34.121Z  MySQL does not answer the exporter

# Recovery: start MySQL again (20:14:56Z)
$ kubectl scale statefulset dv-mergen-tlegen-7343-mysql --replicas=1
statefulset.apps/dv-mergen-tlegen-7343-mysql scaled
partitioned roll out complete: 1 new pods have been updated...
t+30s  GET /api/routes=200  alerts: none
$ curl http://127.0.0.1:19093/api/v2/alerts (active, project=dv-mergen-tlegen-7343)
0 active alerts
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes | jq length
2
```
With MySQL down every app pod fails `/readyz`, so the pods leave the Service endpoints. Traefik answers 503 itself and the app replicas are no longer scraped. `DvMergenTlegen7343AppDown` and `DvMergenTlegen7343MySQLDown` fired in Prometheus and reached Alertmanager. After MySQL came back, both resolved within 30 s and the data was intact (2 routes). `HighErrorRate` covers partial failures, when the pods stay ready but answer 5xx.
