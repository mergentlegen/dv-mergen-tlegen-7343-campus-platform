# Stage 1 evidence — local compose (app + MySQL)

Captured: 2026-12-14 16:37 UTC. Template `compose.yaml` unchanged; MySQL via its `mysql` profile.
`.env` = `.env.example` with `DB_URL` switched to the mysql line and random local values (gitignored, never committed).
The template also starts its default PostgreSQL service; the app does not use it (`db_engine: mysql`).

```console
$ docker compose --profile mysql up --build -d && docker compose --profile mysql ps
app  campus-app:dev  Up 15 seconds (healthy)
mysql  mysql:8.4.6  Up 26 seconds (healthy)
postgres  postgres:17.6  Up 26 seconds (healthy)

$ curl -s localhost:8000/readyz
{"ready":true,"checks":{"db":true,"storage":true}}

$ curl -s localhost:8000/info
{"app":"Transport routes","owner":"Mergen Tlegen (dv-mergen-tlegen-7343)","version":"dev","git_sha":"","hostname":"c333d2f7ce97","db_engine":"mysql","storage_backend":"local","analytics":false}

$ curl -s -X POST localhost:8000/api/routes -d '{"title":"Bus 12: Airport - Center",...}' ; curl -s localhost:8000/api/routes
[{"title":"Bus 12: Airport - Center","description":"every 15 min","id":1,"created_at":"2026-12-14T16:37:00","attachment_name":null}]

# example value 1: Tram12Route45 (13 chars, no symbol) -> must pass
$ curl -s -X POST localhost:8000/api/admin/check-password -d @example1.json
{"ok":true,"min_length":13,"require_symbol":false,"rules":{"min_length":true,"has_upper":true,"has_lower":true,"has_digit":true,"has_symbol":false,"not_common":true}}

# example value 2: Tram12Route4 (12 chars) -> must fail
$ curl -s -X POST localhost:8000/api/admin/check-password -d @example2.json
{"ok":false,"min_length":13,"require_symbol":false,"rules":{"min_length":false,"has_upper":true,"has_lower":true,"has_digit":true,"has_symbol":false,"not_common":true}}

$ curl -s localhost:8000/metrics | grep -E "^(routes_total|db_up)"
routes_total 1.0
db_up 1.0

$ docker image inspect campus-app:dev --format "{{.Size}} {{.Config.User}}"
116387111 bytes, user=app
```

Final image ≈ 111 MiB (python:3.12-slim multi-stage), runs as non-root user `app` (uid 10001).
