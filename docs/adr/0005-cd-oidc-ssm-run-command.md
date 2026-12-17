# 0005. CD: GitHub OIDC → ECR + SSM Run Command; releases through Environment `prod`

- Status: accepted (2026-12-16)

## Context

Every merge to `main` must be deployed with an image tagged by the git SHA. A semver release must pass a human approval. Two rules constrain the design:
- **no long-lived cloud keys** in GitHub;
- **port 6443 is not opened** to the internet, and GitHub-hosted runners have no fixed IPs.

## Decision

- **Auth**: an IAM role `dv-mergen-tlegen-7343-github-actions`, trusted through the GitHub OIDC provider (Terraform `terraform/iam.tf`).
  - The trust is restricted to this repository (GitHub's immutable `owner@id/repo@id` subject) and to `ref:refs/heads/main`, `ref:refs/tags/v*` or `environment:prod`.
  - Pull requests cannot assume it.
  - Permissions: push and pull on the one ECR repository; `ssm:SendCommand` on the one instance ARN with the `AWS-RunShellScript` document; nothing else.
- **`main`** (`.github/workflows/cd.yml`, job `deploy-main`):
  1. build the image;
  2. push it as `:<short sha>` to the IMMUTABLE ECR repo;
  3. `aws ssm send-command` runs `scripts/cd/deploy-on-node.sh` on the node;
  4. on the node: `kubectl apply -k` with that tag, then `rollout status`;
  5. a smoke test checks that `/info` reports the SHA.
- **Release** (tag `vX.Y.Z`, job `release`, `environment: prod` with required reviewer `mergentlegen`):
  - after approval, **the same digest** is re-tagged as `X.Y.Z` with `ecr put-image`, so the image is not rebuilt;
  - then it is deployed and smoke-tested.
- **Rollback**:
  - Automatic: if `rollout status` fails, the node runs `rollout undo` and the job goes red.
  - Manual: tag or re-run the previous release, or `kubectl rollout undo` (documented in `k8s/README.md`).

## Alternatives considered

| Option | Why not |
|---|---|
| Access keys in GitHub secrets | long-lived and leakable; forbidden by the course |
| Open 6443 to GitHub's IP ranges + kubeconfig secret | thousands of CIDRs, and a cluster-admin credential in GitHub |
| Self-hosted runner on the node | the runner would run PR code on the production node |
| Argo CD / Flux (pull-based GitOps) | about 300–500 MiB of RAM more on the single node; needs repo credentials; overkill for one app |

## Consequences

- No AWS key exists anywhere outside AWS. Credentials last 1 hour and only exist inside the job.
- Every deploy is auditable twice: in the GitHub run, and in SSM command history on the AWS side.
- Proven:
  - CD on main;
  - `v1.0.0` approved in `prod` and promoted to the same digest;
  - an automatic rollback of a broken release under load, 17162×200 ([stage-09](../evidence/stage-09-cd.md));
  - CD green again after the rebuild ([stage-11-destroy-apply](../evidence/stage-11-destroy-apply.md)).
- The deploy step depends on the SSM agent on the node. If it is offline, the job fails visibly; it does not hang.
