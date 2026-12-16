# Stage 2 evidence — CI security gates

PR: [#14](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/pull/14) · workflow: [`.github/workflows/ci.yml`](../../.github/workflows/ci.yml) · gates and exceptions: [`docs/security-gates.md`](../security-gates.md)

Required checks on `main` (branch protection, admins included): `test, gitleaks, pip-audit, iac-scan, image-scan, password-policy`

## A PR blocked by a gate, and the fix

1. First push of PR #14 (`cd29fbb`) — run [49743161300](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/49743161300): **`pip-audit` failed**, merge state `BLOCKED`.
   Job log: [pip-audit](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/49743161300/job/153236401346)
   ```
Found 2 known vulnerabilities in 1 package
Name   Version ID              Fix Versions
------ ------- --------------- ------------
pytest 8.3.5   PYSEC-2026-1845 9.0.3
pytest 8.3.5   PYSEC-2026-1845 9.0.3
   ```
2. Fix (`9816e26`, `fix: bump pytest to 9.0.3`) — run [49743420304](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/49743420304): all six checks green, merge state `CLEAN`.

## Password policy gate (variant: min 13, symbol not required)
Job log: [password-policy](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/49743420304/job/153237238929)
```
ok:   weak example rejected (length 12)
ok:   weak example rejected (length 13)
ok:   weak example rejected (length 13)
ok:   weak example rejected (length 13)
ok:   weak example rejected (length 11)
ok:   weak example rejected (length 9)
ok:   strong example accepted (length 13)
ok:   strong example accepted (length 13)
ok:   strong example accepted (length 20)
password policy check passed (min length 13, symbol not required)
```

## Image gate
Job log: [image-scan](https://github.com/mergentlegen/dv-mergen-tlegen-7343-campus-platform/actions/runs/49743420304/job/153237238812)
```
size=116400825 bytes user=app
trivy image: exit code 0 (no HIGH/CRITICAL with an available fix)
```
`trivy image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1` passes; unfixed Debian findings are the accepted exception in `docs/security-gates.md`.
