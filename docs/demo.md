# Demo (3–5 min): app, a deploy through the pipeline, a dashboard, a log query

Prepared terminal (WSL, in the repository) and browser tabs. Everything below is read-only, except merging the prepared PR.

| # | Show | How |
|---|---|---|
| 1 | Architecture | README → Architecture diagram (public: Traefik 80/443 only; MySQL ClusterIP; AWS managed services; CI/CD via OIDC + SSM) |
| 2 | App via URL | `$APP_URL/` (version, pod), `$APP_URL/docs` → `GET /api/routes` → Execute |
| 3 | Deploy through the pipeline | open PR → 6 green checks → **Squash and merge** → Actions → `cd` run (build `:<sha>` → ECR → SSM deploy → smoke test) → `$APP_URL/info` shows the new SHA |
| 4 | Dashboard | `ops/ui.sh grafana` → http://localhost:3000 → dashboard "dv-mergen-tlegen-7343 — Transport routes RED" |
| 5 | Log query | `curl -si $APP_URL/api/routes/999` → copy `x-request-id` → wait ~20 s → `ops/find-request.sh <id>` |
| 6 | Health | `ops/healthcheck.sh` → HEALTHY |

`APP_URL` = `terraform -chdir=terraform output -raw app_url`.
