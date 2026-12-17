# Stage 11 evidence: terraform destroy + apply from zero

Date: 2026-12-17. The owner approved this in chat. Order: clean plan → data saved → destroy → apply → owner sets secrets → `ops/bootstrap.sh` → data restored → checks.

| Step | Time (UTC) |
|---|---|
| `terraform destroy`: 47 destroyed | 09:47 → 09:49 |
| `terraform apply`: 47 added | 09:49:44 → 09:50:53 |
| owner writes 7 SSM SecureString values | ~10:05 |
| `ops/bootstrap.sh` | 10:07 → 10:17 |
| fix SECRET_KEY + finish bootstrap | 10:38 → 10:41 |
| data restored, CD green, healthy | 10:45 |

## 1. Before: clean plan, data saved off-cloud
```
$ terraform plan -detailed-exitcode
No changes. Your infrastructure matches the configuration.
exit code: 0
$ ops/backup.sh; aws s3 cp <latest backup + .sha256> ~/dv-mergen-tlegen-7343-saved/; aws s3 sync s3://dv-mergen-tlegen-7343-app-files ~/dv-mergen-tlegen-7343-saved/app-files/
campus-20261217T094356Z.sql.gz: OK        # sha256sum -c on the laptop copy
```
Both buckets have `force_destroy` and the ECR repo has `force_delete`, so `destroy` removes their content too. That is why the backup and the uploaded file were copied to the laptop first, outside the repository.

## 2. `terraform destroy`
```
$ terraform plan -destroy -out=destroy.tfplan
Plan: 0 to add, 0 to change, 47 to destroy.
$ date -u; terraform destroy   # (saved plan: terraform plan -destroy -out=destroy.tfplan; terraform apply destroy.tfplan)
aws_default_security_group.default: Destruction complete after 0s
aws_ecr_lifecycle_policy.app: Destruction complete after 1s
aws_ssm_parameter.secret["mysql/admin-password"]: Destruction complete after 1s
aws_ssm_parameter.secret["grafana/admin-password"]: Destruction complete after 1s
... (47 "Destruction complete" lines)
aws_iam_role.node: Destruction complete after 1s
exit code: 0
Thu Dec 17 09:49:17 UTC 2026

$ terraform state list | wc -l
0
$ aws ec2 describe-instances / s3api list-buckets / ssm describe-parameters (Project / prefix filter)
instances 0, buckets 0, parameters 0
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/healthz
site unreachable
```

## 3. `terraform apply` from zero
```
$ terraform plan -out=apply.tfplan
Plan: 47 to add, 0 to change, 0 to destroy.
$ date -u; terraform apply apply.tfplan
Thu Dec 17 09:49:44 UTC 2026
Apply complete! Resources: 47 added, 0 changed, 0 destroyed.
exit code: 0
Thu Dec 17 09:50:53 UTC 2026

$ terraform output
app_url = "http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com"
backups_bucket = "dv-mergen-tlegen-7343-db-backups"
container_log_group = "dv-mergen-tlegen-7343-k8s-containers"
ecr_repository_url = "360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app"
files_bucket = "dv-mergen-tlegen-7343-app-files"
github_actions_role_arn = "arn:aws:iam::360831508573:role/dv-mergen-tlegen-7343-github-actions"
node_instance_id = "i-06611a51eec739124"
node_public_ip = "3.77.3.120"
node_role_arn = "arn:aws:iam::360831508573:role/dv-mergen-tlegen-7343-node-role"
secret_parameters = tolist([
  "/dv-mergen-tlegen-7343/app/secret-key",
  "/dv-mergen-tlegen-7343/grafana/admin-password",
  "/dv-mergen-tlegen-7343/mysql/admin-password",
  "/dv-mergen-tlegen-7343/mysql/app-ro-password",
  "/dv-mergen-tlegen-7343/mysql/app-rw-password",
  "/dv-mergen-tlegen-7343/mysql/exporter-password",
  "/dv-mergen-tlegen-7343/mysql/root-password",
])
subnets = {
  "private" = {
    "cidr" = "10.96.2.0/24"
    "id" = "subnet-041384baad9fca98d"
  }
  "public" = {
    "cidr" = "10.96.1.0/24"
    "id" = "subnet-0dff4a314b5ea930c"
  }
}
vpc_cidr = "10.96.0.0/16"
vpc_id = "vpc-0dbd2dceff0691265"
```
k3s is installed by the user data on first boot. The node id and public address are new: `i-06611a51eec739124` and `ec2-3-77-3-120…`. The CD workflow and `ops/` read them from the GitHub variables and the instance tag (PR #25), so the code needed no changes.

## 4. Secrets and platform
The owner wrote the 7 SSM values with `aws ssm put-parameter --overwrite`, so their version is now 2. `ops/bootstrap.sh` refuses to run while any of them is still version 1, the Terraform placeholder.
```
$ ops/bootstrap.sh
Thu Dec 17 10:07:10 UTC 2026
10:07:13Z node i-06611a51eec739124, http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com
dv-mergen-tlegen-7343-k3s-node-1   Ready    control-plane   16m   v1.37.3+k3s1   10.96.1.20    <none>        Ubuntu 24.04.5 LTS   7.0.0-1021-aws (amd64)   containerd://2.3.7-k3s1
10:07:36Z kubectl through the SSM tunnel works
NAME: dv-mergen-tlegen-7343-eso
STATUS: deployed
NAME: dv-mergen-tlegen-7343-monitoring
STATUS: deployed
NAME: dv-mergen-tlegen-7343-logging
STATUS: deployed
10:10:59Z helm releases installed
10:11:13Z CD run https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/50028529136
10:17:08Z FAIL: CD run 50028529136 failed
exit code: 1
Thu Dec 17 10:17:08 UTC 2026
```
The first deploy failed. The new `SECRET_KEY` was 24 characters, and the app needs at least 32, so it stopped at start-up:
```
CONFIG ERROR: SECRET_KEY (or SECRET_KEY_FILE) must be set and at least 32 characters long.
```
The CD rollout check caught this, and nothing else was affected. Fix: a 64-character key was written to SSM (version 3, generated in the command and never printed). ESO synced it, and the rest of the bootstrap ran (`mysql-init`, `discard-old-passwords`, app restart):
```
$ kubectl -n dv-mergen-tlegen-7343 annotate externalsecret dv-mergen-tlegen-7343-app-secrets force-sync=<ts>
k8s secret key length: 64
deployment "dv-mergen-tlegen-7343-app" successfully rolled out
deployment "dv-mergen-tlegen-7343-mysql-exporter" successfully rolled out
job.batch/dv-mergen-tlegen-7343-mysql-discard-old-passwords-hltnn
job.batch/dv-mergen-tlegen-7343-mysql-discard-old-passwords-hltnn condition met
job.batch/dv-mergen-tlegen-7343-mysql-init-2mvlk
job.batch/dv-mergen-tlegen-7343-mysql-init-2mvlk condition met
mysql init done
```
The README "Deploy from zero" section now states the length rule.

## 5. Data back (backup taken before destroy)
```
Thu Dec 17 10:42:31 UTC 2026
$ curl http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com/api/routes
[]
$ aws s3 cp <saved backup + .sha256> s3://dv-mergen-tlegen-7343-db-backups/mysql/ ; aws s3 sync <saved files> s3://dv-mergen-tlegen-7343-app-files/
uploaded
$ ops/restore.sh --key mysql/campus-20261217T094356Z.sql.gz --target campus --yes
10:42:38Z restore mysql/campus-20261217T094356Z.sql.gz -> campus
deployment.apps/dv-mergen-tlegen-7343-app scaled
pod/dv-mergen-tlegen-7343-app-78dd5c8598-4q85h condition met
pod/dv-mergen-tlegen-7343-app-78dd5c8598-g29b6 condition met
pod/dv-mergen-tlegen-7343-app-78dd5c8598-r7hvk condition met
pod/dv-mergen-tlegen-7343-app-78dd5c8598-xmz26 condition met
pod/dv-mergen-tlegen-7343-app-78dd5c8598-xzv5k condition met
job.batch/dv-mergen-tlegen-7343-mysql-restore-4v7bd
job.batch/dv-mergen-tlegen-7343-mysql-restore-4v7bd condition met
campus-20261217T094356Z.sql.gz: OK
fetched s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-20261217T094356Z.sql.gz
restored campus-20261217T094356Z.sql.gz into campus in 0s
table          rows_src   rows_dst   checksum_src   checksum_dst
routes                3          3     3481535508     3481535508
deployment.apps/dv-mergen-tlegen-7343-app scaled
deployment "dv-mergen-tlegen-7343-app" successfully rolled out
10:43:31Z OK restored into campus
exit code: 0
$ curl http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com/api/routes | jq '[.[]|{id,title,attachment_name}]'
[{"id":1,"title":"Bus 12: Airport - Center","attachment_name":"timetable.txt"},{"id":2,"title":"Tram 4: Station - University","attachment_name":null},{"id":5,"title":"Metro 1: Raiymbek - Alatau","attachment_name":null}]
$ curl http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com/api/routes/1/attachment
Mon-Fri 06:00-23:00

$ ops/backup.sh   # first backup made by the new cluster
10:43:57Z OK s3://dv-mergen-tlegen-7343-db-backups/mysql/campus-20261217T104338Z.sql.gz (977 bytes, sha256 alongside)
```

## 6. Checks on the rebuilt platform
```
$ gh run view 50034466604   # CD on the new infrastructure
success https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/50034466604
  deploy-main (git SHA): success
  release (semver, prod approval): skipped

$ ops/healthcheck.sh
10:45:00Z healthcheck http://ec2-3-77-3-120.eu-central-1.compute.amazonaws.com
10:45:01Z OK   liveness  /healthz 
10:45:01Z OK   readiness /readyz - {"db":true,"storage":true}
10:45:01Z OK   version   /info - version=9a915d6 db=mysql storage=s3
10:45:01Z OK   latency   /api/routes - GET /api/routes 211 ms (limit 500)
10:45:11Z OK   cluster   (via SSM) - node dv-mergen-tlegen-7343-k3s-node-1 Ready app ready 2/2 mysql ready 1/1 
10:45:12Z OK   backup    s3://dv-mergen-tlegen-7343-db-backups - last mysql/campus-20261217T104338Z.sql.gz (0 h ago, limit 26 h)
10:45:12Z HEALTHY
exit code: 0

$ terraform plan -detailed-exitcode   # clean plan after apply
No changes. Your infrastructure matches the configuration.
exit code: 0

$ for p in 22 3306 6443 443; do nc -z -w 5 3.77.3.120 $p; done   # new node, from the laptop
tcp 3.77.3.120:22 -> closed/filtered
tcp 3.77.3.120:3306 -> closed/filtered
tcp 3.77.3.120:6443 -> closed/filtered
tcp 3.77.3.120:443 -> OPEN
```

Rebuilt from code:
- network, node and k3s;
- registry, buckets with their lifecycle rules;
- IAM and the GitHub OIDC role (CD run above);
- SSM placeholders, log group;
- the platform (Helm values from git) and the app (CD);
- the DB roles and policy (jobs from git).

Done by hand, by design:
- secret values, written by the owner;
- data, restored from the backup.

Semver images (`1.0.0`, `1.1.0`) were in the deleted ECR repository. The next release promotes a new one.
