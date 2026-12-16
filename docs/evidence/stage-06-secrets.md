# Stage 6 evidence — secrets from SSM via ESO, rotation without downtime

Captured: 2026-12-16. Values are never printed; only short sha256 fingerprints are shown to prove that a value changed.

## Delivery chain
```
SSM Parameter Store (SecureString, /dv-mergen-tlegen-7343/*, values set by the owner)
  -> External Secrets Operator 2.15.0 (SecretStore auth = node instance role via IMDSv2, no keys; refresh 1m)
  -> K8s Secrets dv-mergen-tlegen-7343-app-secrets / dv-mergen-tlegen-7343-mysql-secrets (owned by ESO)
  -> app: files /run/secrets/app/* (*_FILE env), MySQL jobs: env from Secret
```
IAM: the node role may only `ssm:GetParameter*` on `parameter/dv-mergen-tlegen-7343/*` and `kms:Decrypt` via SSM (Terraform `iam.tf`). Git, images and CI hold no secret values.

## Rotation of the `app_rw` password
1. Owner writes a new value to SSM (`aws ssm put-parameter --overwrite`, version 2 → 3).
2. ESO syncs it into both K8s Secrets (≤ 1 min).
3. `mysql-init` Job: `ALTER USER … IDENTIFIED BY <new> RETAIN CURRENT PASSWORD` — MySQL accepts old and new.
4. `kubectl rollout restart` of the app (zero-downtime strategy from stage 4) — pods start with the new value.
5. `mysql-discard-old-passwords` Job: `ALTER USER … DISCARD OLD PASSWORD` — the old value stops working.

### Steps 1–2: SSM → ESO → Secret
```
$ aws ssm get-parameter --name /dv-mergen-tlegen-7343/mysql/app-rw-password --query "Parameter.{Version:Version,LastModified:LastModifiedDate}"   # value not requested
2026-12-16T13:54:45.277000+05:00	3

# sha256 fingerprints (first 12 hex) of the value, to show change without revealing it
old value (before rotation):            35ce3ca0a1e4
K8s Secret app-secrets/DB_PASSWORD now:  27db24dbf06c   (synced by ESO after ~40s)
K8s Secret mysql-secrets/APP_RW now:     27db24dbf06c

$ kubectl get externalsecret
NAME                                  STORETYPE     STORE                       REFRESH INTERVAL   STATUS         READY   LAST SYNC
dv-mergen-tlegen-7343-app-secrets     SecretStore   dv-mergen-tlegen-7343-ssm   1m                 SecretSynced   True    17s
dv-mergen-tlegen-7343-mysql-secrets   SecretStore   dv-mergen-tlegen-7343-ssm   1m                 SecretSynced   True    16s
```

### Steps 3–5 under load
```
$ hey -z 200s -c 10 -q 10 http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/api/routes   # load during the whole rotation

# step 3: MySQL gets the new password, old one retained (RETAIN CURRENT PASSWORD)
$ kubectl create -f k8s/jobs/mysql-init-job.yaml
mysql init done
app_rw with OLD password -> OK (routes=2)
app_rw with NEW password -> OK (routes=2)

# step 4: app picks up the new Secret with a rolling restart
$ kubectl rollout restart deploy/dv-mergen-tlegen-7343-app
deployment.apps/dv-mergen-tlegen-7343-app restarted
deployment "dv-mergen-tlegen-7343-app" successfully rolled out
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/readyz
{"ready":true,"checks":{"db":true,"storage":true}}

# step 5: drop the old password
$ kubectl create -f k8s/jobs/mysql-discard-old-passwords-job.yaml
admin	no old password
app_ro	no old password
app_rw	no old password
old passwords discarded
app_rw with OLD password -> DENIED: 1045 (28000): Access denied for user 'app_rw'@'10.42.0.53' (using password: YES)
app_rw with NEW password -> OK (routes=2)
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/readyz
{"ready":true,"checks":{"db":true,"storage":true}}


== hey: whole rotation (200 s)
Status code distribution:
  [200]	14495 responses
Total:	200.0338 secs
Requests/sec:	72.4628
```
Result: the old password is rejected, the new one works, and the app answered all 14495 requests with 200 during the rotation.
