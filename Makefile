ENV ?= local
ifneq ($(filter $(ENV),local test prod),$(ENV))
  $(error Invalid ENV '$(ENV)'. Allowed values: local, test, prod)
endif

-include .env.$(ENV)

ifeq ($(ENV),test)
  DEFAULT_NETWORK := backend-test
  DEFAULT_PROXY_NETWORK := proxy-test
else ifeq ($(ENV),prod)
  DEFAULT_NETWORK := backend-prod
  DEFAULT_PROXY_NETWORK := proxy-prod
else
  DEFAULT_NETWORK := backend
  DEFAULT_PROXY_NETWORK := proxy
endif

DOCKER_NETWORK ?= $(DEFAULT_NETWORK)
NETWORK := $(strip $(DOCKER_NETWORK))
ifeq ($(NETWORK),)
  NETWORK := $(DEFAULT_NETWORK)
endif

PROXY_NETWORK ?= $(DEFAULT_PROXY_NETWORK)
PROXY_NET := $(strip $(PROXY_NETWORK))
ifeq ($(PROXY_NET),)
  PROXY_NET := $(DEFAULT_PROXY_NETWORK)
endif

COMPOSE_PROJECT_NAME ?= paay-$(ENV)

ifdef PROFILES
  COMPOSE_PROFILES := $(strip $(PROFILES))
endif

export PAAY_ENV := $(ENV)
export DOCKER_NETWORK := $(NETWORK)
export PROXY_NETWORK := $(PROXY_NET)
export COMPOSE_PROJECT_NAME := $(strip $(COMPOSE_PROJECT_NAME))
ifneq ($(strip $(COMPOSE_PROFILES)),)
  export COMPOSE_PROFILES := $(strip $(COMPOSE_PROFILES))
endif

# Auto-discover all modular services (excluding _template)
SERVICES := $(filter-out _template,$(patsubst services/%/,%,$(dir $(wildcard services/*/compose.yml))))

EXISTING_ROOT_ENV := $(wildcard .env.$(ENV))
EXISTING_SVC_ENVS := $(wildcard $(foreach s,$(SERVICES),services/$(s)/.env.$(ENV)))
COMPOSE_ENV_ARGS     := $(foreach f,$(EXISTING_ROOT_ENV) $(EXISTING_SVC_ENVS),--env-file $(f))
COMPOSE_ROOT         := docker compose $(COMPOSE_ENV_ARGS) -f compose.yml -f compose.$(ENV).yml
COMPOSE_ALL_IF_UNSET  = $(if $(strip $(COMPOSE_PROFILES)),,--profile all)

COMPOSE_SVC_ENV_ARGS = $(foreach f,$(wildcard .env.$(ENV) services/$*/.env.$(ENV)),--env-file $(f))
COMPOSE_SVC          = docker compose $(COMPOSE_SVC_ENV_ARGS) --profile $* -f services/$*/compose.yml -f services/$*/compose.$(ENV).yml

IS_CMD :=
ifeq ($(OS),Windows_NT)
  ifeq ($(strip $(shell where sh.exe 2>nul)),)
    IS_CMD := 1
  endif
endif

.DEFAULT_GOAL := help

.PHONY: help list verify setup init network up down restart logs ps config clean \
        postgres-exec postgres-create-app postgres-backup postgres-restore \
        mariadb-exec mariadb-create-app mariadb-backup mariadb-restore \
        mysql-exec mysql-create-app mysql-backup mysql-restore \
        redis-exec elasticsearch-health rustfs-health

help:
ifneq ($(IS_CMD),)
	@echo Paay Docker Infra (ENV=$(ENV), BACKEND=$(NETWORK), PROXY=$(PROXY_NET))
	@echo Services: $(SERVICES)
	@echo.
	@echo Usage: make ^<target^> [ENV=local^|test^|prod] [PROFILES=all^|traefik,nginx,...]
	@echo.
	@echo Core commands:
	@echo   make setup [ENV=...]          Copy missing .env.$(ENV) files for root and all services
	@echo   make init  [ENV=...]          Run setup, create networks, and start core services (or PROFILES=...)
	@echo   make up / down [ENV=...]      Start or stop services (core by default; add PROFILES=all or svc1,svc2)
	@echo   make restart [ENV=...]        Restart services
	@echo   make logs / ps [ENV=...]      Follow logs or show container status
	@echo   make config [ENV=...]         Validate merged Compose configuration
	@echo   make verify                   Verify root includes, Compose overlays, and overrides for all services
	@echo   make clean [ENV=...]          Stop services and remove volumes (blocked in prod without CONFIRM_DESTROY=yes)
	@echo   make list                     List auto-discovered service modules
	@echo.
	@echo Modular service commands (works for any service in services/*):
	@echo   make ^<service^>-up [ENV=...]
	@echo   make ^<service^>-down / restart / logs / ps / config / clean [ENV=...]
	@echo.
	@echo Operational helpers:
	@echo   make postgres-exec / postgres-create-app / postgres-backup / postgres-restore
	@echo   make mariadb-exec / mariadb-create-app / mariadb-backup / mariadb-restore
	@echo   make mysql-exec / mysql-create-app / mysql-backup / mysql-restore
	@echo   make redis-exec / elasticsearch-health / rustfs-health
else
	@printf '%s\n' \
		'Paay Docker Infra (ENV=$(ENV), BACKEND=$(NETWORK), PROXY=$(PROXY_NET))' \
		'Services: $(SERVICES)' \
		'' \
		'Usage: make <target> [ENV=local|test|prod] [PROFILES=all|traefik,nginx,...]' \
		'' \
		'Core commands:' \
		'  make setup [ENV=...]          Copy missing .env.$(ENV) files for root and all services' \
		'  make init  [ENV=...]          Run setup, create networks, and start core services (or PROFILES=...)' \
		'  make up / down [ENV=...]      Start or stop services (core by default; add PROFILES=all or svc1,svc2)' \
		'  make restart [ENV=...]        Restart services' \
		'  make logs / ps [ENV=...]      Follow logs or show container status' \
		'  make config [ENV=...]         Validate merged Compose configuration' \
		'  make verify                   Verify root includes, Compose overlays, and overrides for all services' \
		'  make clean [ENV=...]          Stop services and remove volumes (blocked in prod without CONFIRM_DESTROY=yes)' \
		'  make list                     List auto-discovered service modules' \
		'' \
		'Modular service commands (works for any service in services/*):' \
		'  make <service>-up [ENV=...]' \
		'  make <service>-down / restart / logs / ps / config / clean [ENV=...]' \
		'' \
		'Operational helpers:' \
		'  make postgres-exec / postgres-create-app / postgres-backup / postgres-restore' \
		'  make mariadb-exec / mariadb-create-app / mariadb-backup / mariadb-restore' \
		'  make mysql-exec / mysql-create-app / mysql-backup / mysql-restore' \
		'  make redis-exec / elasticsearch-health / rustfs-health'
endif

list:
	@echo "Discovered services: $(SERVICES)"

verify:
ifneq ($(IS_CMD),)
	@(findstr /r /c:"^ *- *compose\.local\.yml" compose.override.yml >nul || (echo Missing include in compose.override.yml: compose.local.yml & exit /b 1))
	@$(foreach s,$(SERVICES), \
		(findstr /r /c:"^ *- *services/$(s)/compose\.yml" compose.yml >nul || (echo Missing include in compose.yml: services/$(s)/compose.yml & exit /b 1)) && \
		(findstr /r /c:"^ *- *services/$(s)/compose\.local\.yml" compose.local.yml >nul || (echo Missing include in compose.local.yml: services/$(s)/compose.local.yml & exit /b 1)) && \
		(findstr /r /c:"^ *- *services/$(s)/compose\.test\.yml" compose.test.yml >nul || (echo Missing include in compose.test.yml: services/$(s)/compose.test.yml & exit /b 1)) && \
		(findstr /r /c:"^ *- *services/$(s)/compose\.prod\.yml" compose.prod.yml >nul || (echo Missing include in compose.prod.yml: services/$(s)/compose.prod.yml & exit /b 1)) && ) \
		echo All discovered services ($(SERVICES)) are registered in all root compose overlays.
else
	@grep -Eq "^[[:space:]]*-[[:space:]]*compose\.local\.yml([[:space:]]*#.*)?[[:space:]]*$$" compose.override.yml || { echo "Missing include in compose.override.yml: compose.local.yml" >&2; exit 1; }
	@for s in $(SERVICES); do \
		grep -Eq "^[[:space:]]*-[[:space:]]*services/$$s/compose\.yml([[:space:]]*#.*)?[[:space:]]*$$" compose.yml || { echo "Missing include in compose.yml: services/$$s/compose.yml" >&2; exit 1; }; \
		grep -Eq "^[[:space:]]*-[[:space:]]*services/$$s/compose\.local\.yml([[:space:]]*#.*)?[[:space:]]*$$" compose.local.yml || { echo "Missing include in compose.local.yml: services/$$s/compose.local.yml" >&2; exit 1; }; \
		grep -Eq "^[[:space:]]*-[[:space:]]*services/$$s/compose\.test\.yml([[:space:]]*#.*)?[[:space:]]*$$" compose.test.yml || { echo "Missing include in compose.test.yml: services/$$s/compose.test.yml" >&2; exit 1; }; \
		grep -Eq "^[[:space:]]*-[[:space:]]*services/$$s/compose\.prod\.yml([[:space:]]*#.*)?[[:space:]]*$$" compose.prod.yml || { echo "Missing include in compose.prod.yml: services/$$s/compose.prod.yml" >&2; exit 1; }; \
	done
	@echo "All discovered services ($(SERVICES)) are registered in all root compose overlays."
endif
	docker compose --profile all config --quiet
	docker compose --profile all -f compose.yml config --quiet
	docker compose --profile all -f compose.yml -f compose.local.yml config --quiet
	docker compose --profile all -f compose.yml -f compose.test.yml config --quiet
	$(foreach s,$(SERVICES),docker compose --profile $(s) -f services/$(s)/compose.yml -f services/$(s)/compose.override.yml config --quiet && ) echo Standalone service overrides validated.
	$(foreach s,$(SERVICES),docker compose --profile $(s) -f services/$(s)/compose.yml -f services/$(s)/compose.test.yml config --quiet && ) echo Standalone test service configs validated.
	docker compose -f services/_template/compose.yml -f services/_template/compose.override.yml config --quiet
	docker compose -f services/_template/compose.yml -f services/_template/compose.local.yml config --quiet
	docker compose -f services/_template/compose.yml -f services/_template/compose.test.yml config --quiet
	docker compose -f services/_template/compose.yml -f services/_template/compose.prod.yml config --quiet
	$(foreach s,$(SERVICES),docker compose --profile $(s) $(foreach f,$(wildcard .env.prod services/$(s)/.env.prod),--env-file $(f)) -f services/$(s)/compose.yml -f services/$(s)/compose.prod.yml config --quiet && ) echo Standalone prod service configs validated.
	$(MAKE) --no-print-directory config ENV=prod PROFILES=all

# ────────────────────────────────────────
# Bootstrap & Networks
# ────────────────────────────────────────

setup:
ifneq ($(IS_CMD),)
	@(if not exist ".env.$(ENV)" if exist ".env.$(ENV).example" copy ".env.$(ENV).example" ".env.$(ENV)" >nul) & $(foreach s,$(SERVICES),(if not exist "services\$(s)\.env.$(ENV)" if exist "services\$(s)\.env.$(ENV).example" copy "services\$(s)\.env.$(ENV).example" "services\$(s)\.env.$(ENV)" >nul) & ) rem
else
	@for f in .env.$(ENV).example $(foreach s,$(SERVICES),services/$(s)/.env.$(ENV).example); do \
		[ -f "$$f" ] || continue; \
		dst="$${f%.example}"; \
		[ -f "$$dst" ] || cp "$$f" "$$dst"; \
	done
endif

network:
ifneq ($(IS_CMD),)
	@docker network inspect $(NETWORK) >nul 2>&1 || docker network create $(NETWORK)
	@docker network inspect $(PROXY_NET) >nul 2>&1 || docker network create $(PROXY_NET)
else
	@docker network inspect $(NETWORK) >/dev/null 2>&1 || docker network create $(NETWORK)
	@docker network inspect $(PROXY_NET) >/dev/null 2>&1 || docker network create $(PROXY_NET)
endif

init: setup
	@$(MAKE) --no-print-directory up ENV=$(ENV) PROFILES="$(PROFILES)"

# ────────────────────────────────────────
# Root Stack (Core + Optional Profiles)
# ────────────────────────────────────────

up: network
	$(COMPOSE_ROOT) up -d

down:
	$(COMPOSE_ROOT) --profile all down

restart:
	$(COMPOSE_ROOT) $(COMPOSE_ALL_IF_UNSET) restart

logs:
	$(COMPOSE_ROOT) $(COMPOSE_ALL_IF_UNSET) logs -f

ps:
	$(COMPOSE_ROOT) $(COMPOSE_ALL_IF_UNSET) ps

config:
	$(COMPOSE_ROOT) config --quiet

clean:
ifeq ($(ENV),prod)
ifneq ($(CONFIRM_DESTROY),yes)
	@echo Refusing to destroy production volumes. Re-run with CONFIRM_DESTROY=yes if intended.
	@exit 1
endif
endif
	$(COMPOSE_ROOT) --profile all down -v

# ────────────────────────────────────────
# Generic Per-Service Lifecycle
# ────────────────────────────────────────

%-up: network
	$(COMPOSE_SVC) up -d

%-down:
	$(COMPOSE_SVC) down

%-restart: network
	$(COMPOSE_SVC) down
	$(COMPOSE_SVC) up -d

%-logs:
	$(COMPOSE_SVC) logs -f

%-ps:
	$(COMPOSE_SVC) ps

%-config:
	$(COMPOSE_SVC) config --quiet

%-clean:
ifeq ($(ENV),prod)
ifneq ($(CONFIRM_DESTROY),yes)
	@echo Refusing to destroy production volumes. Re-run with CONFIRM_DESTROY=yes if intended.
	@exit 1
endif
endif
	$(COMPOSE_SVC) down -v

# ────────────────────────────────────────
# PostgreSQL Helpers
# ────────────────────────────────────────

postgres-exec:
ifneq ($(IS_CMD),)
	docker exec -it paay-$(ENV)-postgres sh -c "pw=\"$${POSTGRES_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${POSTGRES_PASSWORD_FILE:-}\" ] && [ -r \"$$POSTGRES_PASSWORD_FILE\" ]; then pw=$$(cat \"$$POSTGRES_PASSWORD_FILE\"); fi; if [ -n \"$$pw\" ]; then export PGPASSWORD=\"$$pw\"; fi; exec psql -U \"$${POSTGRES_USER:-postgres}\" -d \"$(or $(DB),$${POSTGRES_DB:-postgres})\""
else
	docker exec -it paay-$(ENV)-postgres sh -c 'pw="$${POSTGRES_PASSWORD:-}"; if [ -z "$$pw" ] && [ -n "$${POSTGRES_PASSWORD_FILE:-}" ] && [ -r "$$POSTGRES_PASSWORD_FILE" ]; then pw=$$(cat "$$POSTGRES_PASSWORD_FILE"); fi; if [ -n "$$pw" ]; then export PGPASSWORD="$$pw"; fi; exec psql -U "$${POSTGRES_USER:-postgres}" -d "$(or $(DB),$${POSTGRES_DB:-postgres})"'
endif

postgres-create-app: export PAAY_APP_DB = $(DB)
postgres-create-app: export PAAY_APP_USER = $(USER)
postgres-create-app: export PAAY_APP_PASS = $(value PASS)
postgres-create-app:
ifndef DB
	$(error DB is required. Example: make postgres-create-app ENV=$(ENV) DB=paliz USER=paliz_user PASS=secret)
endif
ifndef USER
	$(error USER is required. Example: make postgres-create-app ENV=$(ENV) DB=paliz USER=paliz_user PASS=secret)
endif
ifndef PASS
	$(error PASS is required. Example: make postgres-create-app ENV=$(ENV) DB=paliz USER=paliz_user PASS=secret)
endif
	docker exec -e POSTGRES_MULTIPLE_DATABASES= -e POSTGRES_APP_USERS= -e PAAY_APP_DB -e PAAY_APP_USER -e PAAY_APP_PASS paay-$(ENV)-postgres sh /docker-entrypoint-initdb.d/01-create-multiple-dbs.sh

postgres-backup: export PAAY_BACKUP_KEEP_DAYS = $(strip $(BACKUP_KEEP_DAYS))
postgres-backup:
ifneq ($(IS_CMD),)
	@if not exist backups mkdir backups
	@for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do @if "$(DB)"=="" ( \
		(docker exec paay-$(ENV)-postgres sh -c "set -eu; trap 'rm -f /tmp/pg_backup.sql /tmp/pg_backup.sql.gz' EXIT; pw=\"$${POSTGRES_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${POSTGRES_PASSWORD_FILE:-}\" ] && [ -r \"$$POSTGRES_PASSWORD_FILE\" ]; then pw=$$(cat \"$$POSTGRES_PASSWORD_FILE\"); fi; if [ -n \"$$pw\" ]; then export PGPASSWORD=\"$$pw\"; fi; pg_dumpall -U \"$${POSTGRES_USER:-postgres}\" --clean --if-exists > /tmp/pg_backup.sql; gzip -c /tmp/pg_backup.sql > /tmp/pg_backup.sql.gz; gzip -t /tmp/pg_backup.sql.gz; cat /tmp/pg_backup.sql.gz" > "backups\paay-$(ENV)-postgres-all-%%t.sql.gz.tmp" && move /y "backups\paay-$(ENV)-postgres-all-%%t.sql.gz.tmp" "backups\paay-$(ENV)-postgres-all-%%t.sql.gz" >nul && echo Backup saved and verified: backups\paay-$(ENV)-postgres-all-%%t.sql.gz) || (del /f /q "backups\paay-$(ENV)-postgres-all-%%t.sql.gz.tmp" 2>nul & exit /b 1) \
	) else ( \
		(docker exec paay-$(ENV)-postgres sh -c "set -eu; trap 'rm -f /tmp/pg_backup.sql /tmp/pg_backup.sql.gz' EXIT; case \"$$1\" in ''|*[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid DB name' >&2; exit 1;; esac; pw=\"$${POSTGRES_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${POSTGRES_PASSWORD_FILE:-}\" ] && [ -r \"$$POSTGRES_PASSWORD_FILE\" ]; then pw=$$(cat \"$$POSTGRES_PASSWORD_FILE\"); fi; if [ -n \"$$pw\" ]; then export PGPASSWORD=\"$$pw\"; fi; pg_dump -U \"$${POSTGRES_USER:-postgres}\" -d \"$$1\" --clean --if-exists > /tmp/pg_backup.sql; gzip -c /tmp/pg_backup.sql > /tmp/pg_backup.sql.gz; gzip -t /tmp/pg_backup.sql.gz; cat /tmp/pg_backup.sql.gz" sh "$(DB)" > "backups\paay-$(ENV)-postgres-$(DB)-%%t.sql.gz.tmp" && move /y "backups\paay-$(ENV)-postgres-$(DB)-%%t.sql.gz.tmp" "backups\paay-$(ENV)-postgres-$(DB)-%%t.sql.gz" >nul && echo Backup saved and verified: backups\paay-$(ENV)-postgres-$(DB)-%%t.sql.gz) || (del /f /q "backups\paay-$(ENV)-postgres-$(DB)-%%t.sql.gz.tmp" 2>nul & exit /b 1) \
	)
	@powershell -NoProfile -Command "$$v=$$env:PAAY_BACKUP_KEEP_DAYS; if ([string]::IsNullOrWhiteSpace($$v)) { exit 0 }; if ($$v -notmatch '^\d+$$') { [Console]::Error.WriteLine('Ignoring invalid BACKUP_KEEP_DAYS=''' + $$v + ''''); exit 0 }; $$days=[int]$$v; if ($$days -gt 0) { $$cutoff=(Get-Date).AddDays(-$$days); Get-ChildItem -LiteralPath 'backups' -File -Filter 'paay-$(ENV)-postgres-*.sql.gz' | Where-Object { $$_.LastWriteTime -lt $$cutoff } | Remove-Item -Force }"
else
	@BACKUP_KEEP_DAYS="$(strip $(BACKUP_KEEP_DAYS))" sh ./services/postgres/scripts/backup.sh "$(ENV)" "$(DB)"
endif

postgres-restore:
ifndef BACKUP
	$(error BACKUP is required. Example: make postgres-restore ENV=$(ENV) BACKUP=backups/file.sql.gz)
endif
ifeq ($(ENV),prod)
ifneq ($(CONFIRM_RESTORE),yes)
	@echo Refusing to restore into production. Re-run with CONFIRM_RESTORE=yes if intended.
	@exit 1
endif
endif
ifneq ($(IS_CMD),)
	@if not exist "$(subst /,\,$(BACKUP))" (echo Backup file not found: $(BACKUP) & exit 1)
ifeq ($(DB),)
  ifeq ($(suffix $(BACKUP)),.gz)
	docker exec -i paay-$(ENV)-postgres sh -c "set -eu; trap 'rm -f /tmp/restore.raw.sql /tmp/restore.sql' EXIT; pw=\"$${POSTGRES_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${POSTGRES_PASSWORD_FILE:-}\" ] && [ -r \"$$POSTGRES_PASSWORD_FILE\" ]; then pw=$$(cat \"$$POSTGRES_PASSWORD_FILE\"); fi; if [ -n \"$$pw\" ]; then export PGPASSWORD=\"$$pw\"; fi; u=$${POSTGRES_USER:-postgres}; gunzip -c > /tmp/restore.raw.sql; sed -e '/^DROP ROLE IF EXISTS '$$u';$$/d' -e '/^CREATE ROLE '$$u';$$/d' -e '/^DROP ROLE IF EXISTS .'$$u'.;$$/d' -e '/^CREATE ROLE .'$$u'.;$$/d' /tmp/restore.raw.sql > /tmp/restore.sql; rm -f /tmp/restore.raw.sql; psql -v ON_ERROR_STOP=1 -U $$u -d postgres < /tmp/restore.sql" < "$(subst /,\,$(BACKUP))"
  else
	docker exec -i paay-$(ENV)-postgres sh -c "set -eu; trap 'rm -f /tmp/restore.sql' EXIT; pw=\"$${POSTGRES_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${POSTGRES_PASSWORD_FILE:-}\" ] && [ -r \"$$POSTGRES_PASSWORD_FILE\" ]; then pw=$$(cat \"$$POSTGRES_PASSWORD_FILE\"); fi; if [ -n \"$$pw\" ]; then export PGPASSWORD=\"$$pw\"; fi; u=$${POSTGRES_USER:-postgres}; sed -e '/^DROP ROLE IF EXISTS '$$u';$$/d' -e '/^CREATE ROLE '$$u';$$/d' -e '/^DROP ROLE IF EXISTS .'$$u'.;$$/d' -e '/^CREATE ROLE .'$$u'.;$$/d' > /tmp/restore.sql; psql -v ON_ERROR_STOP=1 -U $$u -d postgres < /tmp/restore.sql" < "$(subst /,\,$(BACKUP))"
  endif
else
  ifeq ($(suffix $(BACKUP)),.gz)
	docker exec -i paay-$(ENV)-postgres sh -c "set -eu; trap 'rm -f /tmp/restore.sql' EXIT; case \"$$1\" in ''|*[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid DB name' >&2; exit 1;; esac; if [ -n \"$$2\" ]; then case \"$$2\" in *[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid OWNER name' >&2; exit 1;; esac; fi; pw=\"$${POSTGRES_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${POSTGRES_PASSWORD_FILE:-}\" ] && [ -r \"$$POSTGRES_PASSWORD_FILE\" ]; then pw=$$(cat \"$$POSTGRES_PASSWORD_FILE\"); fi; if [ -n \"$$pw\" ]; then export PGPASSWORD=\"$$pw\"; fi; u=$${POSTGRES_USER:-postgres}; gunzip -c > /tmp/restore.sql; exists=$$(echo 'SELECT 1 FROM pg_database WHERE datname = @'$$1'@;' | tr '@' '\047' | psql -tA -U \"$$u\" -d \"$${POSTGRES_DB:-postgres}\"); if [ \"$$exists\" != '1' ]; then echo 'CREATE DATABASE @'$$1'@;' | tr '@' '\042' | psql -v ON_ERROR_STOP=1 -U \"$$u\" -d \"$${POSTGRES_DB:-postgres}\"; fi; psql -v ON_ERROR_STOP=1 -U \"$$u\" -d \"$$1\" < /tmp/restore.sql; if [ -n \"$$2\" ]; then echo 'ALTER DATABASE @'$$1'@ OWNER TO @'$$2'@; REVOKE ALL ON DATABASE @'$$1'@ FROM PUBLIC; GRANT ALL ON DATABASE @'$$1'@ TO @'$$2'@;' | tr '@' '\042' | psql -v ON_ERROR_STOP=1 -U \"$$u\" -d \"$${POSTGRES_DB:-postgres}\"; elif [ \"$$exists\" != '1' ]; then echo Note: database $$1 was auto-created owned by $$u. Pass OWNER=app_role or run make postgres-create-app to restrict PUBLIC access.; fi" sh "$(DB)" "$(OWNER)" < "$(subst /,\,$(BACKUP))"
  else
	docker exec -i paay-$(ENV)-postgres sh -c "set -eu; trap 'rm -f /tmp/restore.sql' EXIT; case \"$$1\" in ''|*[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid DB name' >&2; exit 1;; esac; if [ -n \"$$2\" ]; then case \"$$2\" in *[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid OWNER name' >&2; exit 1;; esac; fi; pw=\"$${POSTGRES_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${POSTGRES_PASSWORD_FILE:-}\" ] && [ -r \"$$POSTGRES_PASSWORD_FILE\" ]; then pw=$$(cat \"$$POSTGRES_PASSWORD_FILE\"); fi; if [ -n \"$$pw\" ]; then export PGPASSWORD=\"$$pw\"; fi; u=$${POSTGRES_USER:-postgres}; cat > /tmp/restore.sql; exists=$$(echo 'SELECT 1 FROM pg_database WHERE datname = @'$$1'@;' | tr '@' '\047' | psql -tA -U \"$$u\" -d \"$${POSTGRES_DB:-postgres}\"); if [ \"$$exists\" != '1' ]; then echo 'CREATE DATABASE @'$$1'@;' | tr '@' '\042' | psql -v ON_ERROR_STOP=1 -U \"$$u\" -d \"$${POSTGRES_DB:-postgres}\"; fi; psql -v ON_ERROR_STOP=1 -U \"$$u\" -d \"$$1\" < /tmp/restore.sql; if [ -n \"$$2\" ]; then echo 'ALTER DATABASE @'$$1'@ OWNER TO @'$$2'@; REVOKE ALL ON DATABASE @'$$1'@ FROM PUBLIC; GRANT ALL ON DATABASE @'$$1'@ TO @'$$2'@;' | tr '@' '\042' | psql -v ON_ERROR_STOP=1 -U \"$$u\" -d \"$${POSTGRES_DB:-postgres}\"; elif [ \"$$exists\" != '1' ]; then echo Note: database $$1 was auto-created owned by $$u. Pass OWNER=app_role or run make postgres-create-app to restrict PUBLIC access.; fi" sh "$(DB)" "$(OWNER)" < "$(subst /,\,$(BACKUP))"
  endif
endif
else
	@CONFIRM_RESTORE="$(CONFIRM_RESTORE)" OWNER="$(OWNER)" sh ./services/postgres/scripts/restore.sh "$(ENV)" "$(BACKUP)" "$(DB)" "$(OWNER)"
endif

# ────────────────────────────────────────
# MariaDB / MySQL Helpers
# ────────────────────────────────────────

mariadb-exec:
ifneq ($(IS_CMD),)
	docker exec -it paay-$(ENV)-mariadb sh -c "pw=\"$${MARIADB_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MARIADB_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MARIADB_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MARIADB_ROOT_PASSWORD_FILE\"); fi; exec env MYSQL_PWD=\"$$pw\" mariadb -u root $(DB)"
else
	docker exec -it paay-$(ENV)-mariadb sh -c 'pw="$${MARIADB_ROOT_PASSWORD:-}"; if [ -z "$$pw" ] && [ -n "$${MARIADB_ROOT_PASSWORD_FILE:-}" ] && [ -r "$$MARIADB_ROOT_PASSWORD_FILE" ]; then pw=$$(cat "$$MARIADB_ROOT_PASSWORD_FILE"); fi; exec env MYSQL_PWD="$$pw" mariadb -u root $(DB)'
endif

mariadb-create-app: export PAAY_APP_DB = $(DB)
mariadb-create-app: export PAAY_APP_USER = $(USER)
mariadb-create-app: export PAAY_APP_PASS = $(value PASS)
mariadb-create-app:
ifndef DB
	$(error DB is required. Example: make mariadb-create-app ENV=$(ENV) DB=app USER=app_user PASS=secret)
endif
ifndef USER
	$(error USER is required. Example: make mariadb-create-app ENV=$(ENV) DB=app USER=app_user PASS=secret)
endif
ifndef PASS
	$(error PASS is required. Example: make mariadb-create-app ENV=$(ENV) DB=app USER=app_user PASS=secret)
endif
	docker exec -e MARIADB_MULTIPLE_DATABASES= -e MARIADB_APP_USERS= -e PAAY_APP_DB -e PAAY_APP_USER -e PAAY_APP_PASS paay-$(ENV)-mariadb sh /docker-entrypoint-initdb.d/01-create-multiple-dbs.sh

mariadb-backup: export PAAY_BACKUP_KEEP_DAYS = $(strip $(BACKUP_KEEP_DAYS))
mariadb-backup:
ifneq ($(IS_CMD),)
	@if not exist backups mkdir backups
	@for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do @if "$(DB)"=="" ( \
		(docker exec paay-$(ENV)-mariadb sh -c "set -eu; trap 'rm -f /tmp/mdb_backup.sql /tmp/mdb_backup.sql.gz' EXIT; pw=\"$${MARIADB_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MARIADB_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MARIADB_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MARIADB_ROOT_PASSWORD_FILE\"); fi; MYSQL_PWD=\"$$pw\" mariadb-dump --protocol=socket -u root --all-databases --single-transaction --quick --events --routines --triggers > /tmp/mdb_backup.sql; gzip -c /tmp/mdb_backup.sql > /tmp/mdb_backup.sql.gz; gzip -t /tmp/mdb_backup.sql.gz; cat /tmp/mdb_backup.sql.gz" > "backups\paay-$(ENV)-mariadb-all-%%t.sql.gz.tmp" && move /y "backups\paay-$(ENV)-mariadb-all-%%t.sql.gz.tmp" "backups\paay-$(ENV)-mariadb-all-%%t.sql.gz" >nul && echo Backup saved and verified: backups\paay-$(ENV)-mariadb-all-%%t.sql.gz) || (del /f /q "backups\paay-$(ENV)-mariadb-all-%%t.sql.gz.tmp" 2>nul & exit /b 1) \
	) else ( \
		(docker exec paay-$(ENV)-mariadb sh -c "set -eu; trap 'rm -f /tmp/mdb_backup.sql /tmp/mdb_backup.sql.gz' EXIT; case \"$$1\" in ''|*[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid DB name' >&2; exit 1;; esac; pw=\"$${MARIADB_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MARIADB_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MARIADB_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MARIADB_ROOT_PASSWORD_FILE\"); fi; MYSQL_PWD=\"$$pw\" mariadb-dump --protocol=socket -u root --single-transaction --quick --events --routines --triggers \"$$1\" > /tmp/mdb_backup.sql; gzip -c /tmp/mdb_backup.sql > /tmp/mdb_backup.sql.gz; gzip -t /tmp/mdb_backup.sql.gz; cat /tmp/mdb_backup.sql.gz" sh "$(DB)" > "backups\paay-$(ENV)-mariadb-$(DB)-%%t.sql.gz.tmp" && move /y "backups\paay-$(ENV)-mariadb-$(DB)-%%t.sql.gz.tmp" "backups\paay-$(ENV)-mariadb-$(DB)-%%t.sql.gz" >nul && echo Backup saved and verified: backups\paay-$(ENV)-mariadb-$(DB)-%%t.sql.gz) || (del /f /q "backups\paay-$(ENV)-mariadb-$(DB)-%%t.sql.gz.tmp" 2>nul & exit /b 1) \
	)
	@powershell -NoProfile -Command "$$v=$$env:PAAY_BACKUP_KEEP_DAYS; if ([string]::IsNullOrWhiteSpace($$v)) { exit 0 }; if ($$v -notmatch '^\d+$$') { [Console]::Error.WriteLine('Ignoring invalid BACKUP_KEEP_DAYS=''' + $$v + ''''); exit 0 }; $$days=[int]$$v; if ($$days -gt 0) { $$cutoff=(Get-Date).AddDays(-$$days); Get-ChildItem -LiteralPath 'backups' -File -Filter 'paay-$(ENV)-mariadb-*.sql.gz' | Where-Object { $$_.LastWriteTime -lt $$cutoff } | Remove-Item -Force }"
else
	@BACKUP_KEEP_DAYS="$(strip $(BACKUP_KEEP_DAYS))" sh ./services/mariadb/scripts/backup.sh "$(ENV)" "$(DB)"
endif

mariadb-restore:
ifndef BACKUP
	$(error BACKUP is required. Example: make mariadb-restore ENV=$(ENV) BACKUP=backups/file.sql.gz)
endif
ifeq ($(ENV),prod)
ifneq ($(CONFIRM_RESTORE),yes)
	@echo Refusing to restore into production. Re-run with CONFIRM_RESTORE=yes if intended.
	@exit 1
endif
endif
ifneq ($(IS_CMD),)
	@if not exist "$(subst /,\,$(BACKUP))" (echo Backup file not found: $(BACKUP) & exit 1)
ifeq ($(DB),)
  ifeq ($(suffix $(BACKUP)),.gz)
	docker exec -i paay-$(ENV)-mariadb sh -c "set -eu; trap 'rm -f /tmp/mdb_restore.sql' EXIT; gunzip -c > /tmp/mdb_restore.sql; pw=\"$${MARIADB_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MARIADB_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MARIADB_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MARIADB_ROOT_PASSWORD_FILE\"); fi; MYSQL_PWD=\"$$pw\" mariadb --protocol=socket -u root < /tmp/mdb_restore.sql; MYSQL_PWD=\"$$pw\" mariadb --protocol=socket -u root -e \"FLUSH PRIVILEGES;\"" < "$(subst /,\,$(BACKUP))"
  else
	docker exec -i paay-$(ENV)-mariadb sh -c "set -eu; pw=\"$${MARIADB_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MARIADB_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MARIADB_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MARIADB_ROOT_PASSWORD_FILE\"); fi; MYSQL_PWD=\"$$pw\" mariadb --protocol=socket -u root; MYSQL_PWD=\"$$pw\" mariadb --protocol=socket -u root -e \"FLUSH PRIVILEGES;\"" < "$(subst /,\,$(BACKUP))"
  endif
else
  ifeq ($(suffix $(BACKUP)),.gz)
	docker exec -i paay-$(ENV)-mariadb sh -c "set -eu; trap 'rm -f /tmp/mdb_restore.sql' EXIT; case \"$$1\" in ''|*[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid DB name' >&2; exit 1;; esac; gunzip -c > /tmp/mdb_restore.sql; pw=\"$${MARIADB_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MARIADB_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MARIADB_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MARIADB_ROOT_PASSWORD_FILE\"); fi; sql=$$(echo 'CREATE DATABASE IF NOT EXISTS @'\"$$1\"'@ CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;' | tr '@' '\140'); MYSQL_PWD=\"$$pw\" mariadb --protocol=socket -u root -e \"$$sql\"; MYSQL_PWD=\"$$pw\" mariadb --protocol=socket -u root \"$$1\" < /tmp/mdb_restore.sql" sh "$(DB)" < "$(subst /,\,$(BACKUP))"
  else
	docker exec -i paay-$(ENV)-mariadb sh -c "set -eu; case \"$$1\" in ''|*[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid DB name' >&2; exit 1;; esac; pw=\"$${MARIADB_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MARIADB_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MARIADB_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MARIADB_ROOT_PASSWORD_FILE\"); fi; sql=$$(echo 'CREATE DATABASE IF NOT EXISTS @'\"$$1\"'@ CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;' | tr '@' '\140'); MYSQL_PWD=\"$$pw\" mariadb --protocol=socket -u root -e \"$$sql\"; MYSQL_PWD=\"$$pw\" mariadb --protocol=socket -u root \"$$1\"" sh "$(DB)" < "$(subst /,\,$(BACKUP))"
  endif
endif
else
	@CONFIRM_RESTORE="$(CONFIRM_RESTORE)" sh ./services/mariadb/scripts/restore.sh "$(ENV)" "$(BACKUP)" "$(DB)"
endif

mysql-exec:
ifneq ($(IS_CMD),)
	docker exec -it paay-$(ENV)-mysql sh -c "pw=\"$${MYSQL_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MYSQL_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MYSQL_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MYSQL_ROOT_PASSWORD_FILE\"); fi; exec env MYSQL_PWD=\"$$pw\" mysql -u root $(DB)"
else
	docker exec -it paay-$(ENV)-mysql sh -c 'pw="$${MYSQL_ROOT_PASSWORD:-}"; if [ -z "$$pw" ] && [ -n "$${MYSQL_ROOT_PASSWORD_FILE:-}" ] && [ -r "$$MYSQL_ROOT_PASSWORD_FILE" ]; then pw=$$(cat "$$MYSQL_ROOT_PASSWORD_FILE"); fi; exec env MYSQL_PWD="$$pw" mysql -u root $(DB)'
endif

mysql-create-app: export PAAY_APP_DB = $(DB)
mysql-create-app: export PAAY_APP_USER = $(USER)
mysql-create-app: export PAAY_APP_PASS = $(value PASS)
mysql-create-app:
ifndef DB
	$(error DB is required. Example: make mysql-create-app ENV=$(ENV) DB=app USER=app_user PASS=secret)
endif
ifndef USER
	$(error USER is required. Example: make mysql-create-app ENV=$(ENV) DB=app USER=app_user PASS=secret)
endif
ifndef PASS
	$(error PASS is required. Example: make mysql-create-app ENV=$(ENV) DB=app USER=app_user PASS=secret)
endif
	docker exec -e MYSQL_MULTIPLE_DATABASES= -e MYSQL_APP_USERS= -e PAAY_APP_DB -e PAAY_APP_USER -e PAAY_APP_PASS paay-$(ENV)-mysql sh /docker-entrypoint-initdb.d/01-create-multiple-dbs.sh

mysql-backup: export PAAY_BACKUP_KEEP_DAYS = $(strip $(BACKUP_KEEP_DAYS))
mysql-backup:
ifneq ($(IS_CMD),)
	@if not exist backups mkdir backups
	@for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do @if "$(DB)"=="" ( \
		(docker exec paay-$(ENV)-mysql sh -c "set -eu; trap 'rm -f /tmp/my_backup.sql /tmp/my_backup.sql.gz' EXIT; pw=\"$${MYSQL_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MYSQL_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MYSQL_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MYSQL_ROOT_PASSWORD_FILE\"); fi; MYSQL_PWD=\"$$pw\" mysqldump --protocol=socket -u root --all-databases --single-transaction --quick --events --routines --triggers > /tmp/my_backup.sql; gzip -c /tmp/my_backup.sql > /tmp/my_backup.sql.gz; gzip -t /tmp/my_backup.sql.gz; cat /tmp/my_backup.sql.gz" > "backups\paay-$(ENV)-mysql-all-%%t.sql.gz.tmp" && move /y "backups\paay-$(ENV)-mysql-all-%%t.sql.gz.tmp" "backups\paay-$(ENV)-mysql-all-%%t.sql.gz" >nul && echo Backup saved and verified: backups\paay-$(ENV)-mysql-all-%%t.sql.gz) || (del /f /q "backups\paay-$(ENV)-mysql-all-%%t.sql.gz.tmp" 2>nul & exit /b 1) \
	) else ( \
		(docker exec paay-$(ENV)-mysql sh -c "set -eu; trap 'rm -f /tmp/my_backup.sql /tmp/my_backup.sql.gz' EXIT; case \"$$1\" in ''|*[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid DB name' >&2; exit 1;; esac; pw=\"$${MYSQL_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MYSQL_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MYSQL_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MYSQL_ROOT_PASSWORD_FILE\"); fi; MYSQL_PWD=\"$$pw\" mysqldump --protocol=socket -u root --single-transaction --quick --events --routines --triggers \"$$1\" > /tmp/my_backup.sql; gzip -c /tmp/my_backup.sql > /tmp/my_backup.sql.gz; gzip -t /tmp/my_backup.sql.gz; cat /tmp/my_backup.sql.gz" sh "$(DB)" > "backups\paay-$(ENV)-mysql-$(DB)-%%t.sql.gz.tmp" && move /y "backups\paay-$(ENV)-mysql-$(DB)-%%t.sql.gz.tmp" "backups\paay-$(ENV)-mysql-$(DB)-%%t.sql.gz" >nul && echo Backup saved and verified: backups\paay-$(ENV)-mysql-$(DB)-%%t.sql.gz) || (del /f /q "backups\paay-$(ENV)-mysql-$(DB)-%%t.sql.gz.tmp" 2>nul & exit /b 1) \
	)
	@powershell -NoProfile -Command "$$v=$$env:PAAY_BACKUP_KEEP_DAYS; if ([string]::IsNullOrWhiteSpace($$v)) { exit 0 }; if ($$v -notmatch '^\d+$$') { [Console]::Error.WriteLine('Ignoring invalid BACKUP_KEEP_DAYS=''' + $$v + ''''); exit 0 }; $$days=[int]$$v; if ($$days -gt 0) { $$cutoff=(Get-Date).AddDays(-$$days); Get-ChildItem -LiteralPath 'backups' -File -Filter 'paay-$(ENV)-mysql-*.sql.gz' | Where-Object { $$_.LastWriteTime -lt $$cutoff } | Remove-Item -Force }"
else
	@BACKUP_KEEP_DAYS="$(strip $(BACKUP_KEEP_DAYS))" sh ./services/mysql/scripts/backup.sh "$(ENV)" "$(DB)"
endif

mysql-restore:
ifndef BACKUP
	$(error BACKUP is required. Example: make mysql-restore ENV=$(ENV) BACKUP=backups/file.sql.gz)
endif
ifeq ($(ENV),prod)
ifneq ($(CONFIRM_RESTORE),yes)
	@echo Refusing to restore into production. Re-run with CONFIRM_RESTORE=yes if intended.
	@exit 1
endif
endif
ifneq ($(IS_CMD),)
	@if not exist "$(subst /,\,$(BACKUP))" (echo Backup file not found: $(BACKUP) & exit 1)
ifeq ($(DB),)
  ifeq ($(suffix $(BACKUP)),.gz)
	docker exec -i paay-$(ENV)-mysql sh -c "set -eu; trap 'rm -f /tmp/my_restore.sql' EXIT; gunzip -c > /tmp/my_restore.sql; pw=\"$${MYSQL_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MYSQL_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MYSQL_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MYSQL_ROOT_PASSWORD_FILE\"); fi; MYSQL_PWD=\"$$pw\" mysql --protocol=socket -u root < /tmp/my_restore.sql; MYSQL_PWD=\"$$pw\" mysql --protocol=socket -u root -e \"FLUSH PRIVILEGES;\"" < "$(subst /,\,$(BACKUP))"
  else
	docker exec -i paay-$(ENV)-mysql sh -c "set -eu; pw=\"$${MYSQL_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MYSQL_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MYSQL_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MYSQL_ROOT_PASSWORD_FILE\"); fi; MYSQL_PWD=\"$$pw\" mysql --protocol=socket -u root; MYSQL_PWD=\"$$pw\" mysql --protocol=socket -u root -e \"FLUSH PRIVILEGES;\"" < "$(subst /,\,$(BACKUP))"
  endif
else
  ifeq ($(suffix $(BACKUP)),.gz)
	docker exec -i paay-$(ENV)-mysql sh -c "set -eu; trap 'rm -f /tmp/my_restore.sql' EXIT; case \"$$1\" in ''|*[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid DB name' >&2; exit 1;; esac; gunzip -c > /tmp/my_restore.sql; pw=\"$${MYSQL_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MYSQL_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MYSQL_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MYSQL_ROOT_PASSWORD_FILE\"); fi; sql=$$(echo 'CREATE DATABASE IF NOT EXISTS @'\"$$1\"'@ CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;' | tr '@' '\140'); MYSQL_PWD=\"$$pw\" mysql --protocol=socket -u root -e \"$$sql\"; MYSQL_PWD=\"$$pw\" mysql --protocol=socket -u root \"$$1\" < /tmp/my_restore.sql" sh "$(DB)" < "$(subst /,\,$(BACKUP))"
  else
	docker exec -i paay-$(ENV)-mysql sh -c "set -eu; case \"$$1\" in ''|*[!a-zA-Z0-9_-]*|[0-9-]*) echo 'Invalid DB name' >&2; exit 1;; esac; pw=\"$${MYSQL_ROOT_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${MYSQL_ROOT_PASSWORD_FILE:-}\" ] && [ -r \"$$MYSQL_ROOT_PASSWORD_FILE\" ]; then pw=$$(cat \"$$MYSQL_ROOT_PASSWORD_FILE\"); fi; sql=$$(echo 'CREATE DATABASE IF NOT EXISTS @'\"$$1\"'@ CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;' | tr '@' '\140'); MYSQL_PWD=\"$$pw\" mysql --protocol=socket -u root -e \"$$sql\"; MYSQL_PWD=\"$$pw\" mysql --protocol=socket -u root \"$$1\"" sh "$(DB)" < "$(subst /,\,$(BACKUP))"
  endif
endif
else
	@CONFIRM_RESTORE="$(CONFIRM_RESTORE)" sh ./services/mysql/scripts/restore.sh "$(ENV)" "$(BACKUP)" "$(DB)"
endif

# ────────────────────────────────────────
# Redis, Elasticsearch & RustFS Helpers
# ────────────────────────────────────────

redis-exec:
ifneq ($(IS_CMD),)
	docker exec -it paay-$(ENV)-redis sh -c "pw=\"$${REDIS_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${REDIS_PASSWORD_FILE:-}\" ] && [ -r \"$$REDIS_PASSWORD_FILE\" ]; then pw=$$(cat \"$$REDIS_PASSWORD_FILE\"); fi; if [ -n \"$$pw\" ]; then REDISCLI_AUTH=\"$$pw\" exec redis-cli; else exec redis-cli; fi"
else
	docker exec -it paay-$(ENV)-redis sh -c 'pw="$${REDIS_PASSWORD:-}"; if [ -z "$$pw" ] && [ -n "$${REDIS_PASSWORD_FILE:-}" ] && [ -r "$$REDIS_PASSWORD_FILE" ]; then pw=$$(cat "$$REDIS_PASSWORD_FILE"); fi; if [ -n "$$pw" ]; then REDISCLI_AUTH="$$pw" exec redis-cli; else exec redis-cli; fi'
endif

elasticsearch-health:
ifneq ($(IS_CMD),)
	docker exec paay-$(ENV)-elasticsearch sh -c "pw=\"$${ELASTIC_PASSWORD:-}\"; if [ -z \"$$pw\" ] && [ -n \"$${ELASTIC_PASSWORD_FILE:-}\" ] && [ -r \"$$ELASTIC_PASSWORD_FILE\" ]; then pw=$$(cat \"$$ELASTIC_PASSWORD_FILE\"); fi; if [ -n \"$$pw\" ]; then curl -fsS -u \"elastic:$$pw\" http://127.0.0.1:9200/_cluster/health?pretty; else curl -fsS http://127.0.0.1:9200/_cluster/health?pretty; fi"
else
	docker exec paay-$(ENV)-elasticsearch sh -c 'pw="$${ELASTIC_PASSWORD:-}"; if [ -z "$$pw" ] && [ -n "$${ELASTIC_PASSWORD_FILE:-}" ] && [ -r "$$ELASTIC_PASSWORD_FILE" ]; then pw=$$(cat "$$ELASTIC_PASSWORD_FILE"); fi; if [ -n "$$pw" ]; then curl -fsS -u "elastic:$$pw" http://127.0.0.1:9200/_cluster/health?pretty; else curl -fsS http://127.0.0.1:9200/_cluster/health?pretty; fi'
endif

rustfs-health:
	docker exec paay-$(ENV)-rustfs curl -fsS http://127.0.0.1:9000/health/ready