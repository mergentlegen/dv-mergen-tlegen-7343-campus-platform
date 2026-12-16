# Stage 3 evidence — Terraform platform

Captured: 2026-12-16 07:49 UTC. Code: [`terraform/`](../../terraform/). State: local `terraform/terraform.tfstate`, gitignored, never committed.

## Apply
```
Apply complete! Resources: 44 added, 0 changed, 0 destroyed.
Plan: 44 to add, 0 to change, 0 to destroy.
```

## Outputs
```
app_url = "http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com"
backups_bucket = "dv-mergen-tlegen-7343-db-backups"
ecr_repository_url = "360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app"
files_bucket = "dv-mergen-tlegen-7343-app-files"
github_actions_role_arn = "arn:aws:iam::360831508573:role/dv-mergen-tlegen-7343-github-actions"
node_instance_id = "i-09b59c7bfc56fdf56"
node_public_ip = "63.190.97.89"
node_role_arn = "arn:aws:iam::360831508573:role/dv-mergen-tlegen-7343-node-role"
secret_parameters = tolist([
  "/dv-mergen-tlegen-7343/app/secret-key",
  "/dv-mergen-tlegen-7343/mysql/admin-password",
  "/dv-mergen-tlegen-7343/mysql/app-ro-password",
  "/dv-mergen-tlegen-7343/mysql/app-rw-password",
  "/dv-mergen-tlegen-7343/mysql/root-password",
])
subnets = {
  "private" = {
    "cidr" = "10.96.2.0/24"
    "id" = "subnet-0103b682afe4db00e"
  }
  "public" = {
    "cidr" = "10.96.1.0/24"
    "id" = "subnet-0f67f0114655dda2d"
  }
}
vpc_cidr = "10.96.0.0/16"
vpc_id = "vpc-0d512c46681741d7d"
```

## Clean plan after apply
```
$ terraform plan -detailed-exitcode   # exit code 0
Terraform has compared your real infrastructure against your configuration
and found no differences, so no changes are needed.
```

## Security group (only 80/443 in, no SSH / 6443 / 3306)
```
---------------------------------------
|       DescribeSecurityGroups        |
+------------+-------+--------+-------+
|    cidr    | from  | proto  |  to   |
+------------+-------+--------+-------+
|  0.0.0.0/0 |  80   |  tcp   |  80   |
|  0.0.0.0/0 |  443  |  tcp   |  443  |
+------------+-------+--------+-------+
```

| Rule | Source | Port | Why |
|---|---|---|---|
| in HTTP | 0.0.0.0/0 | 80 | Traefik ingress, public app URL |
| in HTTPS | 0.0.0.0/0 | 443 | Traefik ingress (TLS optional bonus) |
| out all | 0.0.0.0/0 | all | SSM, ECR, S3, k3s/Helm downloads; no NAT / VPC endpoints (documented IaC exception) |
| — | — | 22, 6443, 3306 | not opened: shell via SSM Session Manager, kube API via SSM port forwarding, MySQL ClusterIP only |

## Ports probed from the laptop
```
# from the laptop (WSL), 2026-12-16 07:48 UTC
$ curl -s -o /dev/null -w "%{http_code}" http://63.190.97.89/   # Traefik answers (no app yet -> 404)
404
tcp 63.190.97.89:443 -> OPEN
tcp 63.190.97.89:22 -> closed/filtered (timeout or refused)
tcp 63.190.97.89:6443 -> closed/filtered (timeout or refused)
tcp 63.190.97.89:3306 -> closed/filtered (timeout or refused)
```

## Node bootstrap by user data (read through SSM Run Command, no SSH)
```
Success	$ kubectl get nodes -o wide
NAME                               STATUS   ROLES           AGE   VERSION        INTERNAL-IP   EXTERNAL-IP   OS-IMAGE             KERNEL-VERSION           CONTAINER-RUNTIME
dv-mergen-tlegen-7343-k3s-node-1   Ready    control-plane   49s   v1.37.3+k3s1   10.96.1.158   <none>        Ubuntu 24.04.5 LTS   7.0.0-1021-aws (amd64)   containerd://2.3.7-k3s1
```
```
$ kubectl get pods -A
NAMESPACE     NAME                                      READY   STATUS      RESTARTS      AGE
kube-system   coredns-b665f9f77-b4jnb                   1/1     Running     0             42s
kube-system   helm-install-gateway-api-crd-955js        1/1     Running     0             42s
kube-system   helm-install-traefik-crd-9pxgf            0/1     Completed   0             39s
kube-system   helm-install-traefik-vtjbc                1/1     Running     1 (10s ago)   39s
kube-system   local-path-provisioner-56c6584955-2flr4   1/1     Running     0             42s
kube-system   metrics-server-7ff696777f-q4l5b           1/1     Running     0             42s
```

## No cloud keys on the VM — identity comes from the instance profile
```
# no cloud keys on the VM
IMDSv2 instance profile: arn:aws:iam::360831508573:instance-profile/dv-mergen-tlegen-7343-node-profile
IMDSv1 (no token) HTTP code: 401
# env vars on the node: only AWS_SSM_INSTANCE_ID, AWS_SSM_REGION_NAME, AWS_SSM_PLATFORM_* (SSM agent metadata); AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY / AWS_SESSION_TOKEN: 0
# no ~/.aws directory for root or any user
# kubelet pulls from ECR with the instance role: image-credential-provider-config=/var/lib/rancher/credentialprovider/config.yaml
```

## Backups bucket lifecycle (variant backup_retention_days = 14)
```
------------------------------------------------------------
|              GetBucketLifecycleConfiguration             |
+--------------+--------------------------------+----------+
|  expire_days |              id                | status   |
+--------------+--------------------------------+----------+
|  14          |  expire-backups-after-14-days  |  Enabled |
+--------------+--------------------------------+----------+
```

## ECR repository
```
-----------------------------------------------------------------
|                     DescribeRepositories                      |
+-----------------------------------+-------------+-------------+
|               name                | scanOnPush  |    tags     |
+-----------------------------------+-------------+-------------+
|  dv-mergen-tlegen-7343-campus-app |  True       |  IMMUTABLE  |
+-----------------------------------+-------------+-------------+
```

## GitHub OIDC role trust (this repo only: main, v* tags, prod environment)
```json
{
    "StringEquals": {
        "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
    },
    "StringLike": {
        "token.actions.githubusercontent.com:sub": [
            "repo:mergentlegen/dv-mergen-tlegen-7343-campus-platform:ref:refs/heads/main",
            "repo:mergentlegen/dv-mergen-tlegen-7343-campus-platform:ref:refs/tags/v*",
            "repo:mergentlegen/dv-mergen-tlegen-7343-campus-platform:environment:prod"
        ]
    }
}
```

## Secret placeholders (SSM SecureString, values set outside Terraform)
```
------------------------------------------------------------------
|                       DescribeParameters                       |
+------------------------------------------------+---------------+
|                      name                      |     type      |
+------------------------------------------------+---------------+
|  /dv-mergen-tlegen-7343/app/secret-key         |  SecureString |
|  /dv-mergen-tlegen-7343/mysql/admin-password   |  SecureString |
|  /dv-mergen-tlegen-7343/mysql/app-ro-password  |  SecureString |
|  /dv-mergen-tlegen-7343/mysql/app-rw-password  |  SecureString |
|  /dv-mergen-tlegen-7343/mysql/root-password    |  SecureString |
+------------------------------------------------+---------------+
```

Resources tagged `Project=dv-mergen-tlegen-7343` (tagging API): 23
