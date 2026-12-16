# Kubernetes manifests (k3s, namespace `dv-mergen-tlegen-7343`)

| File | Object |
|---|---|
| `namespace.yaml` | namespace `dv-mergen-tlegen-7343` |
| `secrets.yaml` | `SecretStore` (AWS SSM Parameter Store, instance-profile auth) + `ExternalSecret`s → Secrets `…-app-secrets`, `…-mysql-secrets` |
| `app-configmap.yaml` | non-secret app config |
| `app-deployment.yaml` | app: 2 replicas, requests/limits, liveness `/healthz`, readiness `/readyz`, non-root, read-only root FS, zero-downtime rolling update |
| `app-service.yaml`, `app-ingress.yaml` | ClusterIP Service + Traefik Ingress (public URL on port 80) |
| `app-hpa.yaml`, `app-pdb.yaml` | HPA CPU 50 % (2–5 replicas), PodDisruptionBudget |
| `mysql-statefulset.yaml`, `mysql-service.yaml` | MySQL 8.4 StatefulSet + 5 Gi PVC (local-path), ClusterIP only |
| `mysql-networkpolicy.yaml` | 3306 only from pods labelled `dv-mergen-tlegen-7343/db-access=true` |
| `platform/external-secrets-values.yaml` | Helm values for External Secrets Operator |

## Deploy from zero

```bash
# API access through SSM (no open 6443): see docs/evidence/stage-04-k8s.md
helm repo add external-secrets https://charts.external-secrets.io
helm upgrade --install dv-mergen-tlegen-7343-eso external-secrets/external-secrets --version 2.15.0 \
  -n dv-mergen-tlegen-7343-eso --create-namespace -f k8s/platform/external-secrets-values.yaml --wait
kubectl apply -k k8s/
```

The image tag is set only in `kustomization.yaml` (`images:`) — a git SHA or semver tag, never `latest`.

## Roll back

```bash
kubectl -n dv-mergen-tlegen-7343 rollout undo deploy/dv-mergen-tlegen-7343-app
```

## MySQL operations

| What | How |
|---|---|
| roles, users, `validate_password` (idempotent; also applies rotated passwords) | `kubectl create -f k8s/jobs/mysql-init-job.yaml` |
| nightly backup `26 2 * * *` UTC → `s3://dv-mergen-tlegen-7343-db-backups/mysql/` | CronJob `dv-mergen-tlegen-7343-mysql-backup`; on demand: `kubectl -n dv-mergen-tlegen-7343 create job --from=cronjob/dv-mergen-tlegen-7343-mysql-backup <name>` |
| restore drill (latest backup → `campus_restore`, compared with `campus`) | `kubectl create -f k8s/jobs/mysql-restore-job.yaml` |
| real restore | same Job with `TARGET_DB=campus` (and `BACKUP_KEY=mysql/campus-<ts>.sql.gz` if not the latest) |

## Secret rotation (no downtime)

1. Put the new value into SSM: `aws ssm put-parameter --name /dv-mergen-tlegen-7343/<name> --type SecureString --overwrite --value ...`
2. Wait ≤ 1 min: `kubectl -n dv-mergen-tlegen-7343 get externalsecret` → `SecretSynced`
3. MySQL passwords: `kubectl create -f k8s/jobs/mysql-init-job.yaml` (new password primary, old one retained)
4. `kubectl -n dv-mergen-tlegen-7343 rollout restart deploy/dv-mergen-tlegen-7343-app`
5. MySQL passwords: `kubectl create -f k8s/jobs/mysql-discard-old-passwords-job.yaml`

`app/secret-key` needs steps 1, 2 and 4 only.

## Monitoring (`k8s/monitoring/`)

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm upgrade --install dv-mergen-tlegen-7343-monitoring prometheus-community/kube-prometheus-stack --version 96.3.1 \
  -n dv-mergen-tlegen-7343-monitoring --create-namespace -f k8s/monitoring/kube-prometheus-stack-values.yaml
kubectl apply -k k8s/monitoring/      # ServiceMonitors, PrometheusRule, RED dashboard, Grafana admin secret (ESO)
```

UIs are not public. Open them through the SSM tunnel to the API server:
- `kubectl -n dv-mergen-tlegen-7343-monitoring port-forward svc/dv-mergen-tlegen-7343-monitoring-grafana 13000:80` → http://127.0.0.1:13000 (user `admin`; the password is in SSM `/dv-mergen-tlegen-7343/grafana/admin-password`)
- Prometheus: `svc/dv-mergen-tlegen-7343-kps-prometheus 19090:9090`
- Alertmanager: `svc/dv-mergen-tlegen-7343-kps-alertmanager 19093:9093`

## Logs (`k8s/logging/`)

```bash
helm repo add fluent https://fluent.github.io/helm-charts
helm upgrade --install dv-mergen-tlegen-7343-logging fluent/fluent-bit --version 0.59.0 \
  -n dv-mergen-tlegen-7343-logging --create-namespace -f k8s/logging/fluent-bit-values.yaml
```

Logs go to the CloudWatch Logs group `dv-mergen-tlegen-7343-k8s-containers` (7 days). To find one request (the id is in the `X-Request-Id` response header), use this Logs Insights query:

```
fields @timestamp, kubernetes.pod_name, method, path, status, duration_ms
| filter request_id = "<id>"
| sort @timestamp desc
```

## Delivery (CD) and rollback

The image tag and version are set by `.github/workflows/cd.yml`, not by hand:
- **merge to `main`**: an image tagged with the short git SHA is pushed to ECR and deployed by `scripts/cd/deploy-on-node.sh`, which runs on the node through SSM Run Command.
- **tag `vX.Y.Z`**: the job waits in Environment `prod` until the owner approves it. It then gives the image already built from that commit the tag `X.Y.Z` (no rebuild) and deploys it.
- A failed `rollout status` triggers an automatic `kubectl rollout undo` and fails the job.

Rollback options:
1. **To the previous release** (recommended): re-run the `release` job of the previous tag in GitHub Actions, or run `gh workflow run cd.yml --ref vX.Y.Z` → approve in `prod`.
2. **Fast, last ReplicaSet**: `kubectl -n dv-mergen-tlegen-7343 rollout undo deploy/dv-mergen-tlegen-7343-app` (the same command is available on the node via `aws ssm send-command`).

`newTag` in `k8s/kustomization.yaml` is only the default for a manual `kubectl apply -k k8s/`. A manual apply sets the app back to that tag, so do manual applies through `scripts/cd/deploy-on-node.sh <sha> <tag>`.
