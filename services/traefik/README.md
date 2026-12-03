# Traefik Module (`services/traefik`)

Self-contained Traefik v3 edge ingress router (`v3.3` default) on `${PROXY_NETWORK:-proxy}`, with HTTP->HTTPS redirect and Let's Encrypt TLS challenge in `prod`.

## Contents

- `compose.yml` — Base Traefik service (`traefik` / `all` profiles), Docker socket read-only mount, ping `healthcheck`, `proxy` network
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays (read-only + `cap_drop: [ALL]` + `NET_BIND_SERVICE` in `prod`)
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (`TRAEFIK_ACME_EMAIL` required in `prod`)

## Root Hub Usage (via `Makefile`)

```bash
make traefik-up ENV=prod
make traefik-logs ENV=prod
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod   # Set a real TRAEFIK_ACME_EMAIL (never @example.com)
docker network inspect proxy-prod >/dev/null 2>&1 || docker network create proxy-prod
PAAY_ENV=prod docker compose --profile traefik -f compose.yml -f compose.prod.yml up -d
```

> In `prod`, Traefik only joins `proxy-prod` (never `backend-prod`) so ingress proxies cannot directly reach datastores.
