# Portainer CE Module (`services/portainer`)

Self-contained Portainer CE LTS module (`2.45.4-alpine` default) on `${PROXY_NETWORK:-proxy}`, hardened with `read_only: true`, `cap_drop: [ALL]`, and Traefik IP allowlist middleware in `prod`.

## Contents

- `compose.yml` — Base Portainer service (`portainer` / `all` profiles), Docker socket mount, status healthcheck, `proxy` network
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (`PORTAINER_TRAEFIK_ENABLE`, `PORTAINER_ALLOWED_IPS`)

## Root Hub Usage (via `Makefile`)

```bash
make portainer-up ENV=prod
make portainer-logs ENV=prod
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod
docker network inspect proxy-prod >/dev/null 2>&1 || docker network create proxy-prod
PAAY_ENV=prod docker compose --profile portainer -f compose.yml -f compose.prod.yml up -d
```

> Prefer `PORTAINER_TRAEFIK_ENABLE=false` with SSH tunneling in `prod`; if exposed via Traefik, restrict `PORTAINER_ALLOWED_IPS` to trusted admin CIDRs only.
