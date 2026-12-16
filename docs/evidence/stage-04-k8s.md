# Stage 4 evidence — app + MySQL on k3s

Captured: 2026-12-16. Manifests: [`k8s/`](../../k8s/) (Kustomize). Cluster access from the laptop: kubeconfig fetched through SSM Run Command into `~/.kube` (never in git) + `aws ssm start-session --document-name AWS-StartPortForwardingSession` to the API on 6443 — the port is not open to the internet.

## Cluster objects
```
$ kubectl get nodes -o wide
NAME                               STATUS   ROLES           AGE   VERSION        INTERNAL-IP   EXTERNAL-IP   OS-IMAGE             KERNEL-VERSION           CONTAINER-RUNTIME
dv-mergen-tlegen-7343-k3s-node-1   Ready    control-plane   48m   v1.37.3+k3s1   10.96.1.158   <none>        Ubuntu 24.04.5 LTS   7.0.0-1021-aws (amd64)   containerd://2.3.7-k3s1

$ kubectl get deploy,sts,svc,ingress,hpa,pvc,pdb,networkpolicy -n dv-mergen-tlegen-7343
NAME                                        READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/dv-mergen-tlegen-7343-app   2/2     2            2           21m

NAME                                           READY   AGE
statefulset.apps/dv-mergen-tlegen-7343-mysql   1/1     21m

NAME                                           TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)    AGE
service/dv-mergen-tlegen-7343-app              ClusterIP   10.43.100.33   <none>        80/TCP     21m
service/dv-mergen-tlegen-7343-mysql            ClusterIP   10.43.10.240   <none>        3306/TCP   21m
service/dv-mergen-tlegen-7343-mysql-headless   ClusterIP   None           <none>        3306/TCP   21m

NAME                                                  CLASS     HOSTS   ADDRESS       PORTS   AGE
ingress.networking.k8s.io/dv-mergen-tlegen-7343-app   traefik   *       10.96.1.158   80      21m

NAME                                                            REFERENCE                              TARGETS         MINPODS   MAXPODS   REPLICAS   AGE
horizontalpodautoscaler.autoscaling/dv-mergen-tlegen-7343-app   Deployment/dv-mergen-tlegen-7343-app   cpu: 163%/50%   2         5         5          21m

NAME                                                       STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
persistentvolumeclaim/data-dv-mergen-tlegen-7343-mysql-0   Bound    pvc-080733ed-5a18-4369-9972-c4570caf5398   5Gi        RWO            local-path     <unset>                 21m

NAME                                                   MIN AVAILABLE   MAX UNAVAILABLE   ALLOWED DISRUPTIONS   AGE
poddisruptionbudget.policy/dv-mergen-tlegen-7343-app   1               N/A               1                     21m

NAME                                                          POD-SELECTOR                                         AGE
networkpolicy.networking.k8s.io/dv-mergen-tlegen-7343-mysql   app.kubernetes.io/name=dv-mergen-tlegen-7343-mysql   21m

$ kubectl get externalsecret,secretstore -n dv-mergen-tlegen-7343
NAME                                                                     STORETYPE     STORE                       REFRESH INTERVAL   STATUS         READY   LAST SYNC
externalsecret.external-secrets.io/dv-mergen-tlegen-7343-app-secrets     SecretStore   dv-mergen-tlegen-7343-ssm   1m                 SecretSynced   True    43s
externalsecret.external-secrets.io/dv-mergen-tlegen-7343-mysql-secrets   SecretStore   dv-mergen-tlegen-7343-ssm   1m                 SecretSynced   True    42s

NAME                                                        AGE   STATUS   CAPABILITIES   READY
secretstore.external-secrets.io/dv-mergen-tlegen-7343-ssm   21m   Valid    ReadWrite      True

$ kubectl get secret -n dv-mergen-tlegen-7343   # created by ESO, values not shown
NAME                                  TYPE     DATA   AGE
dv-mergen-tlegen-7343-app-secrets     Opaque   2      21m
dv-mergen-tlegen-7343-mysql-secrets   Opaque   4      21m

```

## Probes, limits, non-root, no AWS keys in the pod
```
# probes and limits (app)
replicas=2 strategy={"maxSurge":1,"maxUnavailable":0}
resources={"limits":{"cpu":"500m","memory":"256Mi"},"requests":{"cpu":"100m","memory":"128Mi"}}
liveness=/healthz readiness=/readyz
# probes and limits (mysql)
resources={"limits":{"cpu":"1","memory":"1Gi"},"requests":{"cpu":"250m","memory":"512Mi"}}
readiness=["mysqladmin","ping","-h","127.0.0.1","--silent"]

$ kubectl exec dv-mergen-tlegen-7343-app-6d69546d97-hh582 -- id
uid=10001(app) gid=10001(app) groups=10001(app)
$ kubectl exec dv-mergen-tlegen-7343-app-6d69546d97-hh582 -- env | grep -c '^AWS_ACCESS_KEY_ID\|^AWS_SECRET_ACCESS_KEY'   # no keys in the pod
0
$ kubectl exec dv-mergen-tlegen-7343-app-6d69546d97-hh582 -- ls -l /run/secrets/app
-r--r----- root app DB_PASSWORD
-r--r----- root app SECRET_KEY
```

## App via public URL (Traefik ingress → Service → 2 pods → MySQL; attachments in S3)
```
$ curl -s http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/readyz
{"ready":true,"checks":{"db":true,"storage":true}}
$ curl -s http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/info
{"app":"Transport routes","owner":"Mergen Tlegen (dv-mergen-tlegen-7343)","version":"3731e7c","git_sha":"3731e7c","hostname":"dv-mergen-tlegen-7343-app-6d69546d97-5gfck","db_engine":"mysql","storage_backend":"s3","analytics":false}
$ curl -s -X POST http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes -d '{"title":"Bus 12: Airport - Center",...}'
{"title":"Bus 12: Airport - Center","description":"every 15 min","id":1,"created_at":"2026-12-16T08:20:13.459384","attachment_name":null}
$ curl -s -F file=@timetable.txt http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes/1/attachment   # stored in S3
{"title":"Bus 12: Airport - Center","description":"every 15 min","id":1,"created_at":"2026-12-16T08:20:13","attachment_name":"timetable.txt"}
$ curl -s http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes/1/attachment
Mon-Fri 06:00-23:00
$ curl -s http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes
[{"title":"Bus 12: Airport - Center","description":"every 15 min","id":1,"created_at":"2026-12-16T08:20:13","attachment_name":"timetable.txt"},{"title":"Tram 4: Station - University","description":"every 10 min","id":2,"created_at":"2026-12-16T08:20:14","attachment_name":null}]
$ for i in 1..6: curl -s http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/info | jq .hostname   # served by both replicas
      4 dv-mergen-tlegen-7343-app-6d69546d97-5gfck
      2 dv-mergen-tlegen-7343-app-6d69546d97-z2xq9
```

## MySQL is not reachable from the internet (real client from the laptop)
```
# from the laptop, 2026-12-16 08:20 UTC: real mysql client against the node's public IP
$ docker run --rm mysql:8.4.6 mysql -h 63.190.97.89 -P 3306 -u app_ro -pnot-a-real-password --connect-timeout=10 -e "SELECT 1"
ERROR 2003 (HY000): Can't connect to MySQL server on '63.190.97.89:3306' (110)
exit code: 1
$ docker run --rm mysql:8.4.6 mysql -h ec2-63-190-97-89.eu-central-1.compute.amazonaws.com -P 3306 ...
ERROR 2003 (HY000): Can't connect to MySQL server on 'ec2-63-190-97-89.eu-central-1.compute.amazonaws.com:3306' (110)
exit code: 1
```
MySQL Service is `ClusterIP` only; 3306 is not in the AWS security group; inside the cluster a NetworkPolicy allows 3306 only from pods labelled `dv-mergen-tlegen-7343/db-access=true`.

## Rolling update with zero failed requests (3731e7c → d65d383)
Strategy `maxUnavailable: 0`, `maxSurge: 1`, readiness on `/readyz`, `preStop: sleep 5`. Load during the rollout: `hey -z 75s -c 10 -q 10 <url>/api/routes`.
```
Status code distribution:
  [200]	5017 responses
Total:	75.1167 secs
Requests/sec:	66.7894
```

## Rollback with zero failed requests (`kubectl rollout undo`)
```
deployment.apps/dv-mergen-tlegen-7343-app 
REVISION  CHANGE-CAUSE
1         <none>
2         <none>
3         deploy d65d383

$ kubectl rollout undo deploy/dv-mergen-tlegen-7343-app
deployment.apps/dv-mergen-tlegen-7343-app rolled back
$ curl -s <url>/info | jq -c "{version}"
{"version":"3731e7c"}
```
Load during the rollback: `hey -z 60s -c 10 -q 10 <url>/api/routes`
```
Status code distribution:
  [200]	4680 responses
Total:	60.1452 secs
Requests/sec:	77.8117
```

## HPA at the variant target (CPU 50 %) scaling under load
```
$ kubectl get hpa   # before load
NAME                        REFERENCE                              TARGETS       MINPODS   MAXPODS   REPLICAS   AGE
dv-mergen-tlegen-7343-app   Deployment/dv-mergen-tlegen-7343-app   cpu: 4%/50%   2         5         2          17m

$ hey -z 180s -c 40 http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes   # load; HPA status every 20s (cpu % of request / target)
t+20s  3% / 50%  replicas=2 desired=2
t+40s  353% / 50%  replicas=2 desired=5
t+60s  374% / 50%  replicas=5 desired=5
t+80s  219% / 50%  replicas=5 desired=5
t+100s  182% / 50%  replicas=5 desired=5
t+120s  210% / 50%  replicas=5 desired=5
t+140s  179% / 50%  replicas=5 desired=5
t+160s  182% / 50%  replicas=5 desired=5
t+180s  180% / 50%  replicas=5 desired=5

$ kubectl get hpa,pods   # end of load
NAME                        REFERENCE                              TARGETS         MINPODS   MAXPODS   REPLICAS   AGE
dv-mergen-tlegen-7343-app   Deployment/dv-mergen-tlegen-7343-app   cpu: 180%/50%   2         5         5          21m
NAME                                         READY   STATUS    RESTARTS   AGE
dv-mergen-tlegen-7343-app-6d69546d97-4j7lw   1/1     Running   0          2m49s
dv-mergen-tlegen-7343-app-6d69546d97-ch9sp   1/1     Running   0          2m49s
dv-mergen-tlegen-7343-app-6d69546d97-hh582   1/1     Running   0          10m
dv-mergen-tlegen-7343-app-6d69546d97-mkg4t   1/1     Running   0          2m49s
dv-mergen-tlegen-7343-app-6d69546d97-pqf8b   1/1     Running   0          11m

== hey: all responses
Status code distribution:
  [200]	33810 responses
  Requests/sec:	187.6839

$ kubectl describe hpa | SuccessfulRescale
  Normal   SuccessfulRescale             4m37s                horizontal-pod-autoscaler  New size: 4; reason: All metrics below target
  Normal   SuccessfulRescale             4m22s                horizontal-pod-autoscaler  New size: 2; reason: All metrics below target
  Normal   SuccessfulRescale             2m51s (x2 over 12m)  horizontal-pod-autoscaler  New size: 5; reason: cpu resource utilization (percentage of request) above target
```
