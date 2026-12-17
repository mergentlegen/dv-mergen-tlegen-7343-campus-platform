# 0001. k3s on one node in the public subnet, no NAT, MySQL inside the cluster

- Status: accepted (2026-12-16)
- Variant: `cluster: k3s-1-node`, `vpc_cidr: 10.96.0.0/16`, `db_engine: mysql` (self-hosted)

## Context

The project needs Kubernetes on cloud VMs, a private database and a public URL. It has to run on a personal AWS account with about $140 of credits. It runs for about a week and is torn down after the defence. The variant fixes a single k3s node. Managed databases are not allowed.

Usual AWS answers each cost money every hour, whether or not they are used:

| Component | Price in eu-central-1 |
|---|---|
| EKS control plane | $0.10/h |
| NAT gateway | $0.052/h + data |
| ALB | ~$0.027/h + LCU |

## Decision

- **VPC** `10.96.0.0/16` with:
  - a public subnet `10.96.1.0/24`;
  - a private subnet `10.96.2.0/24`, which has no route to the internet and is reserved for anything that must stay private.
- **One EC2 t3.large** (2 vCPU, 8 GiB) in the public subnet, with an Elastic IP. k3s is installed by user data at first boot (`terraform/templates/user-data.sh.tftpl`).
  - t3.large was chosen over the t3.medium in the brief. kube-prometheus-stack, ESO, Fluent Bit, MySQL and the app together use about 3.5 GiB, which leaves a 4 GiB node with no headroom.
- **Ingress** is k3s Traefik on host ports 80/443. The security group allows inbound **80 and 443 only**: no 22, no 6443, no 3306.
- **Admin access**: SSM Session Manager and port forwarding to 6443 on demand. There are no SSH keys.
- **MySQL 8.4** runs as a StatefulSet with a 5 Gi PVC (local-path). It has a `ClusterIP` Service only and no NodePort or LoadBalancer. A NetworkPolicy admits 3306 only from pods labelled `dv-mergen-tlegen-7343/db-access: "true"`.

## Alternatives considered

| Option | Why not |
|---|---|
| EKS + managed node group | +$73/month for the control plane; the variant asks for k3s |
| Node in the private subnet + NAT gateway (+ ALB) | +$38/month for NAT and +$20/month for the ALB. They protect only what the SG already protects: nothing listens publicly except 80/443 |
| 2 nodes | not the variant; doubles the cost |
| RDS MySQL | forbidden: the DB area would score 0 |
| MySQL on a separate VM in the private subnet | a second VM, and no NAT for package updates; in-cluster MySQL is enough to show StatefulSet + PVC |

## Consequences

- **The DB is not reachable from the internet.** The proof is a real `mysql` client from the laptop to `:3306`: `ERROR 2003 … (110)`. A port scan shows 22, 3306 and 6443 closed, before and after the rebuild ([stage-04](../evidence/stage-04-k8s.md), [stage-11-destroy-apply](../evidence/stage-11-destroy-apply.md)). In-cluster access is limited by the NetworkPolicy ([stage-05](../evidence/stage-05-database.md)).
- **The node is a single point of failure.** If it dies, the app and the DB are down until `terraform apply` and `ops/bootstrap.sh` rebuild them and the data comes back from S3. That takes about 1 hour, and data since the last backup (up to 24 h) is lost. This is accepted for a teaching project, and the rebuild was rehearsed.
- **Outbound traffic goes straight through the internet gateway**, because there is no NAT. The SG keeps all egress open (Trivy AWS-0104 is an accepted exception in `docs/security-gates.md`). The node needs to reach ECR, S3, SSM, CloudWatch and Helm/k3s downloads.
- **The private subnet is unused.** It shows the split and would hold a DB VM or VPC endpoints if the project grew.
- Cost: about $77/month while running ([docs/cost.md](../cost.md)).
