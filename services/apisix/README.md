# Apache APISIX Module (`services/apisix`)

Self-contained Apache APISIX API gateway (`3.21.0-debian`) paired with an isolated `etcd` (`v3.5.34`) control-plane store over an internal-only Docker network (`paay-${PAAY_ENV}-apisix-internal`).

## Contents

- `compose.yml` — Base `apisix-etcd` + `apisix` services (`apisix` / `all` profiles), healthchecks, `proxy` + internal networks
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays (read-only `etcd` in `prod`, Admin/Viewer key validation)
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (`APISIX_ADMIN_KEY`, `APISIX_VIEWER_KEY`)
- `conf/config.yaml` & `conf/config.prod.yaml` — Gateway configuration (`prod` binds Admin API to `127.0.0.1` inside container)

## Root Hub Usage (via `Makefile`)

```bash
make apisix-up ENV=prod
make apisix-logs ENV=prod
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod   # Set alphanumeric/hex APISIX_ADMIN_KEY & APISIX_VIEWER_KEY
docker network inspect proxy-prod >/dev/null 2>&1 || docker network create proxy-prod
PAAY_ENV=prod docker compose --profile apisix -f compose.yml -f compose.prod.yml up -d
```
