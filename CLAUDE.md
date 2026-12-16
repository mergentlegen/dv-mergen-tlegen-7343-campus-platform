# CLAUDE.md — правила проекта

Индивидуальный финальный проект CSS4003 DevOps 2 (40% оценки), трек AWS.
Claude помогает построить проект, но на устной защите автор сам объясняет каждый кусок и выполняет живые задания.

Источник истины по требованиям: задание, рубрика, шаблон отчёта и free tier guide курса
(https://weeebdev-edu.github.io/css4003/pdfs/final-project.pdf и соседние PDF).
Текущее состояние по рубрике — `docs/PROGRESS.md`.

## ПРАВИЛА ПРОЕКТА

Мой вариант (применять везде, где требует задание):
  theme / APP_NAME: Transport routes (сущности приложения — маршруты транспорта)
  resource_prefix: dv-mergen-tlegen-7343 — начало имени КАЖДОГО облачного и Kubernetes-ресурса
  vpc_cidr: 10.96.0.0/16
  db_engine: mysql, self-hosted (managed БД запрещены)
  clickhouse_required: no
  cluster: k3s-1-node
  logging_stack: cloud-logging-fluentbit (Fluent Bit -> CloudWatch Logs)
  пароли: минимум 13 символов, символ не обязателен (MySQL validate_password + /api/admin/check-password + CI-проверка)
  hpa_cpu_target: 50%
  alert_error_rate_pct: 1 (5xx > 1%), alert_p95_ms: 500
  backup_cron_utc: "26 2 * * *", backup_retention_days: 14 (lifecycle rule на бакете)

Окружение и решения (согласованы со мной):
  - Облако AWS, мой личный аккаунт с кредитами ~$140, регион eu-central-1, CLI-профиль dv-mergen (AWS_PROFILE=dv-mergen). Я работаю в WSL (Ubuntu).
  - Инфраструктура ТОЛЬКО на Terraform (AWS-навыки и MCP могут предлагать CDK/CloudFormation — не использовать). State локально, в .gitignore. AWS MCP использовать только для чтения, изменения — через Terraform или aws CLI с моего подтверждения.
  - Сеть: VPC 10.96.0.0/16, публичная и приватная подсети, БЕЗ NAT Gateway, без EKS, без постоянного Load Balancer. Одна VM t3.medium (4 ГБ) в публичной подсети, наружу только 80/443. MySQL в кластере как StatefulSet с PVC, только ClusterIP, порт 3306 из интернета закрыт. Этот компромисс описать в ADR. Доступ к VM через SSM Session Manager, без открытого SSH. Доказать провалом подключения к БД с моего ноутбука.
  - Инстансы получают права через instance profile; никаких облачных ключей на VM, в подах, образах, репозитории и GitHub secrets.
  - Образы в ECR с тегами git SHA и semver, никогда latest.
  - Секреты в SSM Parameter Store (SecureString) -> External Secrets Operator -> Kubernetes Secret; показать ротацию.
  - CI -> AWS через GitHub OIDC-роль, которую создаёт Terraform (с ограничением по репозиторию, ветке main, тегам и Environment prod).
  - Мониторинг: kube-prometheus-stack (Helm) с урезанными лимитами и коротким retention + mysqld-exporter; Grafana RED-дашборд в JSON в репозитории; минимум 3 алерта, включая мои пороги; один сработать намеренно.
  - Логи: Fluent Bit DaemonSet -> CloudWatch Logs, retention 7 дней (обоснование в ADR), запрос по request_id.
  - Приложение менять минимально: APP_NAME, названия сущностей, заголовок README. Остальное не трогать.
  - Только HTTP по IP/DNS-имени EC2 (HTTPS как бонус, если останется время).

Жёсткие правила (нарушение = штрафы по рубрике):
  1. Никаких секретов в git, образах, CI-логах, Terraform state в git. Никогда не читай и не печатай ~/.aws/credentials и значения ключей. Перед коммитом проверяй gitleaks.
  2. MySQL недоступен из интернета.
  3. .gitignore с первого коммита: .env, *.tfstate*, .terraform/, *.pem, *.key, terraform.tfvars.
  4. Ничего необратимого и ничего, что стоит денег, без моего явного "да" в чате: terraform apply/destroy, создание и удаление ресурсов в AWS, force-push, удаление веток и данных. Перед apply показывай terraform plan и оценку стоимости. Все ресурсы тегируй Project=dv-mergen-tlegen-7343.
  5. Сливаю PR я сам: ты открываешь PR, ждёшь зелёный CI, пишешь мне, я отвечаю "мерж". Деплой в prod на GitHub утверждаю я.
  6. Секреты и пароли я ввожу сам. Если нужен секрет, скажи мне, где и как его задать.

Git-процесс (оценивается по истории во времени):
  - Issues -> ветка -> PR -> merge (squash, заголовок PR в conventional commits: feat:, fix:, ci:, docs:, chore:, ...).
  - main защищён: PR + обязательный проходящий check, без force-push, без обхода правил даже для администратора. Защиту включать только после первого запуска CI.
  - Минимум 8 смерженных PR, растянутых на несколько дней (не за один вечер), минимум 3 semver-тега с GitHub Releases + CHANGELOG.md, финальный тег final.

Этапы (по одному за раз, по моей команде "Этап N"; после каждого — коммит/PR):
  1. Репозиторий в порядке: защита main, squash, secret scanning/push protection, Environment prod, метки и Issues по этапам, compose работает локально.
  2. CI: lint, тесты, build, gitleaks, Trivy (HIGH/CRITICAL), pip-audit, IaC-скан, проверка password policy; все блокирующие; показать один PR, заблокированный гейтом, и фикс.
  3. Terraform: VPC, подсети, SG, VM + bootstrap (user data), k3s, ECR, S3-бакеты с lifecycle (backup 14 дней), IAM instance profile, OIDC-роль, placeholders секретов.
  4. App + MySQL в k3s: Deployment >=2 реплики, requests/limits, probes, Service+Ingress (Traefik), HPA 50%, ConfigMap/Secret, StatefulSet+PVC, rolling update без ошибок, rollback.
  5. БД: роли admin/app_rw/app_ro и доказательство least privilege, validate_password, бэкап по расписанию в S3, протестированный restore.
  6. Секреты: SSM -> ESO, ротация.
  7. Мониторинг и алерты.
  8. Логи.
  9. CD: на merge в main (SHA-тег), релиз по тегу v* через Environment prod с approval, документированный rollback.
  10. ops/backup.sh, restore.sh, healthcheck.sh (set -euo pipefail), расписание, troubleshooting в README.
  11. Docs: README с диаграммой и демо-видео (я запишу), минимум 4 ADR (k3s, логирование, доставка секретов, бэкапы/сеть), оценка стоимости, REPORT.md по шаблону, доказательство terraform destroy + apply. После защиты — teardown.

Как работаем:
  - После каждого этапа: коротко объясни, что сделано и зачем. (Изменено 14.12: «как показать на защите» и контрольные вопросы — только по моему запросу, когда проект будет готов.)
  - Доказательства для отчёта (вывод команд, ссылки на PR и запуски CI) складывай в docs/evidence/ по ходу, решения — в docs/adr/.
  - docs/PROGRESS.md — чек-лист по рубрике (13 областей + штрафы). Обновляй после каждого этапа, это твоя память между сессиями.
  - Один шаг за раз, ничего не генерируй "на будущее".

## Дополнения, согласованные позже (14.12.2026)

- Сроки: экзамен 19.12.2026, весь проект готов к 17.12.2026. Этапы сжаты (2–4 в день), PR распределены по 14–17.12.
- Авторство: все коммиты, PR, Issues, релизы и подтверждения — только от имени автора (Mergen Tlegen / mergentlegen). Никаких `Co-Authored-By: Claude` и подписей «Generated with Claude Code». Мерж и approval в `prod` делает автор сам.
- Политика паролей в приложении: минимальная правка кода разрешена — `PASSWORD_MIN_LENGTH=13`, `PASSWORD_REQUIRE_SYMBOL=false`, т.к. этого требует задание.
- CD в кластер: GitHub Actions -> OIDC-роль -> `aws ssm send-command` на VM (kubectl выполняется на ноде). Порт 6443 и SSH наружу не открываются.
- Аккаунт AWS на Paid plan. Бюджеты: `dv-mergen-tlegen-7343-zero-spend` ($1) и `dv-mergen-tlegen-7343-monthly-20usd` (50/80/100% + прогноз).
- Тип VM: предложен t3.large вместо t3.medium (запас RAM под мониторинг); решение фиксируется в Этапе 3.
- Отчёты: каждый день коротко — что делаем сегодня; когда этапы дня закончены, прямо сказать «на сегодня всё, продолжим завтра» и с чего начнём. Простым языком, без лишних деталей.
