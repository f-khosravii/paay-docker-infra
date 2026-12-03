# Nginx Module (`services/nginx`)

Self-contained Nginx module (`1.27-alpine` default) on `${PROXY_NETWORK:-proxy}`, hardened with `read_only: true` and minimal capabilities in `prod` (routed behind Traefik via labels).

## Contents

- `compose.yml` — Base Nginx service (`nginx` / `all` profiles), `/healthz` check, `proxy` network
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (`NGINX_TRAEFIK_ENABLE`, `NGINX_HOST`)
- `conf.d/` & `html/` — Read-only Nginx server blocks and static site root

## Root Hub Usage (via `Makefile`)

```bash
make nginx-up ENV=prod
make nginx-logs ENV=prod
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod
docker network inspect proxy-prod >/dev/null 2>&1 || docker network create proxy-prod
PAAY_ENV=prod docker compose --profile nginx -f compose.yml -f compose.prod.yml up -d
```
