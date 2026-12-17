# Stage 11 evidence: final state of the rebuilt platform

Captured 2026-12-17, 11:30–11:50 UTC, on the infrastructure rebuilt by `terraform apply` the same morning (see [stage-11-destroy-apply.md](stage-11-destroy-apply.md)). Node `i-06611a51eec739124`, http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com.

## Node identity: no keys on the VM, only the instance role
```
$ curl IMDS without a token (IMDSv1)
HTTP 401
$ curl IMDSv2 /meta-data/iam/info
  "Code" : "Success",
  "InstanceProfileArn" : "arn:aws:iam::360831508573:instance-profile/dv-mergen-tlegen-7343-node-profile",
$ ls -a /root/.aws /home/ubuntu/.aws
ls: cannot access '/root/.aws': No such file or directory
ls: cannot access '/home/ubuntu/.aws': No such file or directory
$ { grep -rl AWS_SECRET_ACCESS_KEY /etc /root /home 2>/dev/null || true; } | wc -l   # files holding an access key
0

$ kubectl -n dv-mergen-tlegen-7343 run whoami --rm -i --restart=Never --image=amazon/aws-cli:2.44.1 -- sts get-caller-identity --query Arn --output text   # a pod, no keys given
arn:aws:sts::360831508573:assumed-role/dv-mergen-tlegen-7343-node-role/i-06611a51eec739124
```
IMDSv1 is refused (401), so only IMDSv2 tokens work. The node has no `~/.aws` and no file with an access key. A pod that is given no credentials gets the **node role** from the instance profile.

## Node identity: no keys on the VM, only the instance role (run on the node through SSM)
```
$ aws sts get-caller-identity
/tmp/ops-40103.sh: line 3: aws: command not found
failed to run commands: exit status 127
```

## Cluster
```
$ kubectl get nodes -o wide
NAME                               STATUS   ROLES           AGE    VERSION        INTERNAL-IP   EXTERNAL-IP   OS-IMAGE             KERNEL-VERSION           CONTAINER-RUNTIME
dv-mergen-tlegen-7343-k3s-node-1   Ready    control-plane   111m   v1.37.3+k3s1   10.96.1.20    <none>        Ubuntu 24.04.5 LTS   7.0.0-1021-aws (amd64)   containerd://2.3.7-k3s1

$ kubectl get deploy,sts,svc,ingress,hpa,pvc,cronjob -n dv-mergen-tlegen-7343
NAME                                                   READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/dv-mergen-tlegen-7343-app              2/2     2            2           90m
deployment.apps/dv-mergen-tlegen-7343-mysql-exporter   1/1     1            1           90m

NAME                                           READY   AGE
statefulset.apps/dv-mergen-tlegen-7343-mysql   1/1     90m

NAME                                           TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)    AGE
service/dv-mergen-tlegen-7343-app              ClusterIP   10.43.207.38   <none>        80/TCP     90m
service/dv-mergen-tlegen-7343-mysql            ClusterIP   10.43.12.51    <none>        3306/TCP   90m
service/dv-mergen-tlegen-7343-mysql-exporter   ClusterIP   10.43.24.102   <none>        9104/TCP   90m
service/dv-mergen-tlegen-7343-mysql-headless   ClusterIP   None           <none>        3306/TCP   90m

NAME                                                  CLASS     HOSTS   ADDRESS      PORTS   AGE
ingress.networking.k8s.io/dv-mergen-tlegen-7343-app   traefik   *       10.96.1.20   80      90m

NAME                                                            REFERENCE                              TARGETS       MINPODS   MAXPODS   REPLICAS   AGE
horizontalpodautoscaler.autoscaling/dv-mergen-tlegen-7343-app   Deployment/dv-mergen-tlegen-7343-app   cpu: 4%/50%   2         5         2          90m

NAME                                                       STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
persistentvolumeclaim/data-dv-mergen-tlegen-7343-mysql-0   Bound    pvc-0664da2a-0aab-4b69-b01f-36e3075e6241   5Gi        RWO            local-path     <unset>                 90m

NAME                                               SCHEDULE     TIMEZONE   SUSPEND   ACTIVE   LAST SCHEDULE   AGE
cronjob.batch/dv-mergen-tlegen-7343-mysql-backup   26 2 * * *   Etc/UTC    False     0        <none>          90m

$ kubectl get pvc -A
NAMESPACE                          NAME                                                                                                   STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
dv-mergen-tlegen-7343-monitoring   prometheus-dv-mergen-tlegen-7343-kps-prometheus-db-prometheus-dv-mergen-tlegen-7343-kps-prometheus-0   Bound    pvc-2acc4a0e-5014-4883-9d2d-6b00208adb67   5Gi        RWO            local-path     <unset>                 91m
dv-mergen-tlegen-7343              data-dv-mergen-tlegen-7343-mysql-0                                                                     Bound    pvc-0664da2a-0aab-4b69-b01f-36e3075e6241   5Gi        RWO            local-path     <unset>                 90m

$ helm list -A
NAME                              NAMESPACE                         REVISION  VERSION                                  
dv-mergen-tlegen-7343-eso         dv-mergen-tlegen-7343-eso         1         deployed  external-secrets-2.15.0        v2.15.0
dv-mergen-tlegen-7343-logging     dv-mergen-tlegen-7343-logging     1         deployed  fluent-bit-0.59.0              5.2.1
dv-mergen-tlegen-7343-monitoring  dv-mergen-tlegen-7343-monitoring  1         deployed  kube-prometheus-stack-96.3.1   v0.95.2
gateway-api-crd                   kube-system                       1         deployed  gateway-api-crd-1.7.1          v1.7.0
traefik                           kube-system                       1         deployed  traefik-42.4.101+up42.4.1      v3.7.19
traefik-crd                       kube-system                       1         deployed  traefik-crd-41.6.101+up42.4.1  v3.7.1
```

## Probes and limits (app Deployment)
```
replicas=2 strategy={"maxSurge":1,"maxUnavailable":0}
app: image=360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:6dacf9c
  resources={"limits":{"cpu":"500m","memory":"256Mi"},"requests":{"cpu":"100m","memory":"128Mi"}}
  liveness=/healthz readiness=/readyz
  securityContext={"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]},"readOnlyRootFilesystem":true}
```

## Pod failure drill (single-node variant: a pod is killed instead of a node)
```
$ hey -z 60s -c 10 -q 10 http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com/api/routes &   # load
$ kubectl -n dv-mergen-tlegen-7343 delete pod/dv-mergen-tlegen-7343-app-585b79bc8f-k888v --wait=false   # 11:43:30Z
pod "dv-mergen-tlegen-7343-app-585b79bc8f-k888v" deleted from dv-mergen-tlegen-7343 namespace
$ kubectl -n dv-mergen-tlegen-7343 get pods | grep app   # 3 s later
dv-mergen-tlegen-7343-app-585b79bc8f-grm8c                       0/1     Running       0          4s
dv-mergen-tlegen-7343-app-585b79bc8f-k888v                       1/1     Terminating   0          75s
dv-mergen-tlegen-7343-app-585b79bc8f-qjkmk                       1/1     Running       0          55s
$ kubectl -n dv-mergen-tlegen-7343 get pods | grep app   # 28 s later
dv-mergen-tlegen-7343-app-585b79bc8f-5fxfh                       1/1     Running             0          16s
dv-mergen-tlegen-7343-app-585b79bc8f-grm8c                       1/1     Running             0          31s
dv-mergen-tlegen-7343-app-585b79bc8f-hzgn9                       0/1     ContainerCreating   0          1s
dv-mergen-tlegen-7343-app-585b79bc8f-qjkmk                       1/1     Running             0          82s
dv-mergen-tlegen-7343-app-585b79bc8f-z2q8d                       1/1     Running             0          16s

$ hey result: status codes
Status code distribution:
  [200]	5412 responses

no errors
```

## Secrets: where they live (names, types, versions; values never printed)
```
$ aws ssm describe-parameters --parameter-filters Key=Name,Option=BeginsWith,Values=/dv-mergen-tlegen-7343/
------------------------------------------------------------------------------------------
|                                   DescribeParameters                                   |
+-------------------------------------------------+---------------+----+-----------------+
|  /dv-mergen-tlegen-7343/app/secret-key          |  SecureString |  3 |  alias/aws/ssm  |
|  /dv-mergen-tlegen-7343/grafana/admin-password  |  SecureString |  2 |  alias/aws/ssm  |
|  /dv-mergen-tlegen-7343/mysql/admin-password    |  SecureString |  2 |  alias/aws/ssm  |
|  /dv-mergen-tlegen-7343/mysql/app-ro-password   |  SecureString |  2 |  alias/aws/ssm  |
|  /dv-mergen-tlegen-7343/mysql/app-rw-password   |  SecureString |  2 |  alias/aws/ssm  |
|  /dv-mergen-tlegen-7343/mysql/exporter-password |  SecureString |  2 |  alias/aws/ssm  |
|  /dv-mergen-tlegen-7343/mysql/root-password     |  SecureString |  2 |  alias/aws/ssm  |
+-------------------------------------------------+---------------+----+-----------------+

$ kubectl get externalsecret -A
NAMESPACE                          NAME                                   STORETYPE     STORE                       REFRESH INTERVAL   STATUS         READY   LAST SYNC
dv-mergen-tlegen-7343-monitoring   dv-mergen-tlegen-7343-grafana-admin    SecretStore   dv-mergen-tlegen-7343-ssm   1m                 SecretSynced   True    31s
dv-mergen-tlegen-7343              dv-mergen-tlegen-7343-app-secrets      SecretStore   dv-mergen-tlegen-7343-ssm   1m                 SecretSynced   True    3s
dv-mergen-tlegen-7343              dv-mergen-tlegen-7343-mysql-exporter   SecretStore   dv-mergen-tlegen-7343-ssm   1m                 SecretSynced   True    32s
dv-mergen-tlegen-7343              dv-mergen-tlegen-7343-mysql-secrets    SecretStore   dv-mergen-tlegen-7343-ssm   1m                 SecretSynced   True    31s
```
The killed pod was replaced at once: `maxUnavailable: 0` and the readiness probe kept the traffic on ready pods. The load from `hey` also made the HPA scale out to 5. There were **0 errors in 5412 requests**. The variant is `k3s-1-node`, so the node-failure drill (2-node / managed only) does not apply, and this pod-level drill takes its place.

## Nothing secret in the image
```
$ trivy image --image-src remote --scanners secret --exit-code 1 360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:6dacf9c
└──────────────────────────────────────────────────────────────────────────────────┴────────────┴─────────┘
Legend:
- '-': Not scanned
- '0': Clean (no security findings detected)

exit code: 0

$ crane config 360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:6dacf9c | jq '.history[].created_by'   # layer history: no ARG/ENV with secrets
ENV PYTHON_VERSION=3.12.16
ENV PYTHON_SHA256=b5796915dc45ff745cfb4e990a7e7c93d6f546328a102ce31448d69ebc37575c
RUN /bin/sh -c set -eux; 		savedAptMark="$(apt-mark showmanual)"; 	apt-get update; 	apt-get install -y --no-install-recommends 		dpkg-dev 		
RUN /bin/sh -c set -eux; 	for src in idle3 pip3 pydoc3 python3 python3-config; do 		dst="$(echo "$src" | tr -d 3)"; 		[ -s "/usr/local/bin/$
CMD ["python3"]
RUN /bin/sh -c apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/* # buildkit
ENV PATH=/venv/bin:/usr/local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
RUN /bin/sh -c useradd --create-home --uid 10001 app # buildkit
WORKDIR /app
COPY /venv /venv # buildkit
COPY app ./app # buildkit
RUN /bin/sh -c mkdir -p /app/data/uploads && chown -R app:app /app/data # buildkit
USER app
EXPOSE 8000/tcp
HEALTHCHECK {Test:[CMD-SHELL python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/healthz', timeout=2)" || exit 1
CMD ["uvicorn" "app.main:app" "--host" "0.0.0.0" "--port" "8000" "--timeout-graceful-shutdown" "10"]
```

## gitleaks on the full history of main (laptop; CI job `gitleaks` does the same on every PR and push)
```
$ gitleaks git --redact --log-opts=main .   # every commit reachable from main, as the CI job does
INF 16 commits scanned.
INF scanned ~287656 bytes (287.66 KB) in 194ms
INF no leaks found
exit code: 0
```

## Branch protection of main
```
$ gh api repos/mergentlegen/dv-mergen-tlegen-7343-campus-platform/branches/main/protection
{"allow_deletions":false,"allow_force_pushes":false,"enforce_admins":true,"required_checks":["test","gitleaks","pip-audit","iac-scan","image-scan","password-policy"],"required_pr_reviews":true,"strict":true}
$ gh api repos/mergentlegen/dv-mergen-tlegen-7343-campus-platform --jq '{squash: .allow_squash_merge, merge: .allow_merge_commit, rebase: .allow_rebase_merge, secret_scanning, push_protection}'
{"merge_commit":false,"push_protection":"enabled","rebase":false,"secret_scanning":"enabled","squash":true}
```
Note: running `gitleaks git` on *all local refs* also scans an old local branch, `feat/1-transport-routes-theme`, which was never merged as is. There it reports 2 `generic-api-key` matches: the policy example `Tram12Route45` in a JSON body. That is a demo value for `/api/admin/check-password`, not a credential. The branch does not exist on GitHub, and `main` never contained that text (rewritten before the squash merge of #13).

## Monitoring on the rebuilt cluster
```
$ curl prometheus/api/v1/targets | jq   # job, health, count
apiserver                                 up  1
coredns                                   up  1
dv-mergen-tlegen-7343-app                 up  5
dv-mergen-tlegen-7343-kps-alertmanager    up  2
dv-mergen-tlegen-7343-kps-operator        up  1
dv-mergen-tlegen-7343-kps-prometheus      up  2
dv-mergen-tlegen-7343-logging             up  1
dv-mergen-tlegen-7343-monitoring-grafana  up  1
dv-mergen-tlegen-7343-mysql-exporter      up  1
kube-state-metrics                        up  1
kubelet                                   up  3
node-exporter                             up  1

$ curl prometheus/api/v1/rules | jq   # our alert rules and their state
DvMergenTlegen7343HighErrorRate   ok  inactive
DvMergenTlegen7343HighLatencyP95  ok  inactive
DvMergenTlegen7343AppDown         ok  inactive
DvMergenTlegen7343HpaAtMax        ok  pending   # HPA reached 5 replicas during the pod-kill load test above
DvMergenTlegen7343MySQLDown       ok  inactive
DvMergenTlegen7343BackupFailed    ok  inactive
DvMergenTlegen7343BackupMissing   ok  inactive

$ promql: the two variant thresholds as recording rules (5xx % vs 1, p95 ms vs 500)
dv_mergen_tlegen_7343:http_5xx_ratio_pct:rate5m = 0
dv_mergen_tlegen_7343:http_p95_ms:rate5m = 44.54787768016665
```

## Logging on the rebuilt cluster: one request traced by request_id
```
$ curl -si http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com/api/routes/999 | grep -i x-request-id
x-request-id: 4f244806610d4db1
$ aws logs start-query --log-group-name dv-mergen-tlegen-7343-k8s-containers --query-string 'fields @timestamp, kubernetes.pod_name as pod, level, msg, method, path, status, duration_ms | filter request_id = "4f244806610d4db1" | sort @timestamp desc'
$ aws logs get-query-results --query-id <id>
{"status": "Complete", "matched": 1.0}
{"@timestamp": "2026-12-17 11:46:11.395", "pod": "dv-mergen-tlegen-7343-app-585b79bc8f-5fxfh", "level": "INFO", "msg": "request", "method": "GET", "path": "/api/routes/999", "status": "404", "duration_ms": "7.0"}
$ aws logs describe-log-groups --log-group-name-prefix dv-mergen-tlegen-7343
dv-mergen-tlegen-7343-k8s-containers	7
```
