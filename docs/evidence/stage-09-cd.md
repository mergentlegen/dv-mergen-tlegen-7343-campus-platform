# Stage 9 evidence — CD: main → SHA, v* → prod approval → semver, rollback

Captured: 2026-12-17. Workflow [`.github/workflows/cd.yml`](../../.github/workflows/cd.yml), scripts [`scripts/cd/`](../../scripts/cd/). AWS access is GitHub OIDC → `dv-mergen-tlegen-7343-github-actions`, so the repo has no secrets. The deploy goes through SSM Run Command, so SSH and 6443 stay closed.

## Flow
| Trigger | Job | Image tag | Approval |
|---|---|---|---|
| merge to `main` | `deploy-main` | short git SHA, built and pushed to ECR (immutable) | none (main is protected by required CI) |
| tag `vX.Y.Z` | `release` in Environment `prod` | `X.Y.Z`, the **same image** promoted with `ecr put-image` (no rebuild) | required reviewer `mergentlegen` |
| failed rollout | `deploy-on-node.sh` | — | automatic `kubectl rollout undo`, job fails |
| rollback to a release | re-run `release` of the previous tag / `gh workflow run cd.yml --ref vX.Y.Z` | old semver | `prod` approval |

## First run and fixes (PR #21 → PR #22)
- Run [49898424551](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/49898424551) failed with `Could not assume role with OIDC: Not authorized to perform sts:AssumeRoleWithWebIdentity`. This repository's OIDC tokens use GitHub's immutable subject `repo:mergentlegen@212345820/dv-mergen-tlegen-7343-campus-platform@1496501314:…`. Fix: the role trust now matches it (Terraform `github_oidc_subject_repo`, applied).
- The re-run passed OIDC and failed on the node with `set: Illegal option -o pipefail`, because `AWS-RunShellScript` uses `/bin/sh`. Fix: POSIX `set -eu` in the SSM wrapper.

## Deploy from main after merging PR #22 — run [50014507311](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/50014507311): success
```
Assuming role with OIDC
Authenticated as assumedRoleId AROAVIAZ34BO4BMTIYVPN:dv-mergen-tlegen-7343-cd-50014507311
SSM command df994a8b-f0e4-49c5-9fa5-6b5db2666ac1 sent to i-09b59c7bfc56fdf56
== deploying ba5e468 (commit ba5e468)
== deployed
image=360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:ba5e468 ready=2/2
SSM status: Success
{"app":"Transport routes","owner":"Mergen Tlegen (dv-mergen-tlegen-7343)","version":"ba5e468","git_sha":"ba5e468","hostname":"dv-mergen-tlegen-7343-app-dddfc5465-2ktmh","db_engine":"mysql","storage_backend":"s3","analytics":false}
```

## Release v1.0.0 — run [50014877628](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/50014877628): approved in prod, success
```
$ git tag -a v1.0.0 -m "..." && git push origin v1.0.0      # tag by Mergen Tlegen
$ gh api repos/<repo>/actions/runs/50014877628/approvals
{"envs":["prod"],"state":"approved","user":"mergentlegen"}   # job waited 08:55 → approved, done 08:59 UTC
HEAD is now at ba5e468 fix: trust GitHub's immutable OIDC subject and run SSM commands in POSIX sh (#22)
Assuming role with OIDC
sha256:a57a016a39608528f7568abfd9914181cce69ad4d7a8d2ea50d15f81f46a4457	1.0.0
ba5e468 promoted to 1.0.0
SSM command dea72cb0-4571-49c9-bcbe-7e27a7e71dbf sent to i-09b59c7bfc56fdf56
== deploying 1.0.0 (commit ba5e468)
== deployed
image=360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:1.0.0 ready=2/2
SSM status: Success
{"app":"Transport routes","owner":"Mergen Tlegen (dv-mergen-tlegen-7343)","version":"1.0.0","git_sha":"ba5e468","hostname":"dv-mergen-tlegen-7343-app-74bf658b9c-x9wfp","db_engine":"mysql","storage_backend":"s3","analytics":false}
$ aws ecr describe-images (tags → digest)
1.0.0,ba5e468   sha256:a57a016a39608528f7568abfd9914181cce69ad4d7a8d2ea50d15f81f46a4457   # one image, two tags
3731e7c,d65d383 sha256:1c8ba61ad96b8b3cc02d10577a19bd333d3669bf8d961beba377d305c94be0df
f12e8ba         sha256:e1942530d977acd4651ab02a8c05f9a2cde9cc19718e70b663fe0ed230834536
```
GitHub Release: [v1.0.0](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/releases/tag/v1.0.0) (author mergentlegen).

## Automatic rollback of a broken release (image tag missing in ECR), under load
```
# Automatic rollback: deploy an image tag that does not exist in ECR (simulated bad release), 08:59Z
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/info
{"version":"1.0.0"}
$ scripts/cd/ssm-deploy.sh ba5e468… 9.9.9-broken
SSM command 782f08df-8c36-429c-b2f4-e84293f84e2a sent to i-09b59c7bfc56fdf56
== deploying 9.9.9-broken (commit ba5e468)
deployment.apps/dv-mergen-tlegen-7343-app configured
statefulset.apps/dv-mergen-tlegen-7343-mysql configured
poddisruptionbudget.policy/dv-mergen-tlegen-7343-app configured
Waiting for deployment spec update to be observed...
Waiting for deployment spec update to be observed...
deployment.apps/dv-mergen-tlegen-7343-app rolled back
deployment "dv-mergen-tlegen-7343-app" successfully rolled out

error: timed out waiting for the condition
== rollout of 9.9.9-broken failed: automatic rollback to the previous ReplicaSet
Warning: resource deployments/dv-mergen-tlegen-7343-app was previously managed with 'kubectl apply'. Rolling back will not update the kubectl.kubernetes.io/last-applied-configuration annotation, which may cause unexpected behavior on future 'kubectl apply' operations. Consider using 'kubectl apply' with your previous configuration file instead.
failed to run commands: exit status 1
SSM status: Failed
exit code: 1
$ curl http://ec2-63-190-97-89.eu-central-1.compute.amazonaws.com/info
{"version":"1.0.0"}
== hey during the failed release (380 s)
Status code distribution:
  [200]	17162 responses
```
The new pod never became ready, so `rollout status` timed out after 300 s and the script ran `rollout undo`. Because `maxUnavailable: 0`, the old pods served every request, and the SSM command and the job are marked failed. Since this PR the script also records "automatic rollback after failed <tag>" as the change-cause.

## Rollout history and ReplicaSets after the drill (via SSM on the node)
```
deployment.apps/dv-mergen-tlegen-7343-app 
REVISION  CHANGE-CAUSE
1         <none>
3         deploy d65d383
4         <none>
5         <none>
6         cd: image f12e8ba, commit 057a699
7         cd: image ba5e468, commit ba5e468
8         cd: image 1.0.0, commit ba5e468
10        cd: image 9.9.9-broken, commit ba5e468
11        cd: image 9.9.9-broken, commit ba5e468

dv-mergen-tlegen-7343-app-74bf658b9c   5         5        360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:1.0.0
dv-mergen-tlegen-7343-app-76cb846c77   0         <none>   360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:3731e7c
dv-mergen-tlegen-7343-app-7f6985db97   0         <none>   360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:d65d383
dv-mergen-tlegen-7343-app-dddfc5465    0         <none>   360831508573.dkr.ecr.eu-central-1.amazonaws.com/dv-mergen-tlegen-7343-campus-app:ba5e468

```
(5 replicas at that moment: the HPA had scaled up because of the load test.)

## Documented rollback
See `k8s/README.md` → "Delivery (CD) and rollback": re-run the previous release (with `prod` approval), or run `kubectl rollout undo` for the fast path. The fast path was also shown under load in stage 4 (4680/4680 × 200).
