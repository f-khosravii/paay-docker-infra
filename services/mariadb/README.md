# MariaDB Module (`services/mariadb`)

Self-contained MariaDB module (`11.4` default) supporting `local`, `test` (`tmpfs`), and hardened `prod` environments.

## Contents

- `compose.yml` — Base MariaDB service, `mariadb` / `all` profiles, healthcheck, `infra` network (`${DOCKER_NETWORK:-backend}`)
- `compose.override.yml` — Automatically delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (supports `MARIADB_ROOT_PASSWORD_FILE`)
- `init/01-create-multiple-dbs.sh` — First-boot & runtime provisioning for `MARIADB_MULTIPLE_DATABASES` and least-privilege `MARIADB_APP_USERS`
- `scripts/backup.sh` — Compressed `.sql.gz` cluster or single-DB backup with `gzip -t` verification and `BACKUP_KEEP_DAYS` retention pruning
- `scripts/restore.sh` — Restores `.sql` or `.sql.gz` backups (blocked in `prod` without `CONFIRM_RESTORE=yes`)
- `scripts/create-app.sh` — Provisions an isolated database and least-privilege user inside a running container

## Root Hub Usage (via `Makefile`)

```bash
make mariadb-up ENV=prod
make mariadb-exec ENV=prod [DB=app_prod]
make mariadb-create-app ENV=prod DB=app_prod USER=app_user PASS=strong_pass
make mariadb-backup ENV=prod [DB=app_prod] [BACKUP_KEEP_DAYS=30]
make mariadb-restore ENV=prod BACKUP=backups/file.sql.gz [DB=app_prod] CONFIRM_RESTORE=yes
```

## Standalone Usage (Copying Only `services/mariadb`)

This directory has no runtime dependency on other modules in the root repository:

```bash
cp .env.prod.example .env.prod   # Edit MARIADB_ROOT_PASSWORD (or MARIADB_ROOT_PASSWORD_FILE)
docker network inspect backend-prod >/dev/null 2>&1 || docker network create backend-prod
PAAY_ENV=prod docker compose --profile mariadb -f compose.yml -f compose.prod.yml up -d

# Host-side operational scripts work standalone (backups stored in ./backups unless BACKUP_DIR is set):
sh ./scripts/create-app.sh prod app_prod app_user strong_pass
sh ./scripts/backup.sh prod [app_prod]
CONFIRM_RESTORE=yes sh ./scripts/restore.sh prod ./backups/<file>.sql.gz [app_prod]
```
