# Redis Module (`services/redis`)

Self-contained Redis module (`8.2.9-alpine` default) with persistent AOF/RDB storage in `local`/`prod`, RAM-only `tmpfs` in `test`, and read-only root filesystem in `prod`.

## Contents

- `compose.yml` — Base Redis service (core, always active in root `make up`), `redis.conf` mount, password-aware `healthcheck`, `infra` network (`${DOCKER_NETWORK:-backend}`)
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (supports `REDIS_PASSWORD_FILE`, `REDIS_MAXMEMORY`, `REDIS_MAXMEMORY_POLICY`)
- `redis.conf` — Base Redis configuration mounted read-only

## Root Hub Usage (via `Makefile`)

```bash
make redis-up ENV=prod
make redis-exec ENV=prod
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod   # Set REDIS_PASSWORD (or REDIS_PASSWORD_FILE)
docker network inspect backend-prod >/dev/null 2>&1 || docker network create backend-prod
PAAY_ENV=prod docker compose -f compose.yml -f compose.prod.yml up -d
```

> On Linux production hosts, `sysctl vm.overcommit_memory=1` is recommended to avoid background RDB/AOF rewrite warnings.
