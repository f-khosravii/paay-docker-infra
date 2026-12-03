# Apache Module (`services/apache`)

Self-contained Apache `httpd` module (`2.4-alpine` default) on `${PROXY_NETWORK:-proxy}`, hardened with `read_only: true` and minimal capabilities in `prod` (routed behind Traefik via labels).

## Contents

- `compose.yml` — Base Apache service (`apache` / `all` profiles), `/healthz` check, `proxy` network
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (`APACHE_TRAEFIK_ENABLE`, `APACHE_HOST`)
- `conf/paay.conf`, `conf/vhosts/`, `htdocs/` — Read-only Apache configuration, vhosts, and document root

## Root Hub Usage (via `Makefile`)

```bash
make apache-up ENV=prod
make apache-logs ENV=prod
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod
docker network inspect proxy-prod >/dev/null 2>&1 || docker network create proxy-prod
PAAY_ENV=prod docker compose --profile apache -f compose.yml -f compose.prod.yml up -d
```
