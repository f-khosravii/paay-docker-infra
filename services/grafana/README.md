# Grafana Module (`services/grafana`)

Self-contained Grafana module (`13.3.2` default) with auto-provisioned Prometheus datasource and host overview dashboard (`paay-host-overview.json`).

## Contents

- `compose.yml` — Base Grafana service (`grafana` / `monitoring` / `all` profiles), `/api/health` check, `infra` + `proxy` networks
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays (`read_only: true`, `GF_SECURITY_ADMIN_PASSWORD` / `__FILE` check in `prod`)
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates
- `provisioning/` & `dashboards/` — Read-only datasource and dashboard definitions

## Root Hub Usage (via `Makefile`)

```bash
make grafana-up ENV=prod
# Or full monitoring stack:
make up ENV=prod PROFILES=monitoring
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod   # Set GF_SECURITY_ADMIN_PASSWORD (or GF_SECURITY_ADMIN_PASSWORD__FILE)
docker network inspect backend-prod >/dev/null 2>&1 || docker network create backend-prod
docker network inspect proxy-prod >/dev/null 2>&1 || docker network create proxy-prod
PAAY_ENV=prod docker compose --profile grafana -f compose.yml -f compose.prod.yml up -d
```

> Keep `GRAFANA_TRAEFIK_ENABLE=false` in `prod` and use an SSH tunnel (`docker inspect` IP + `ssh -N -L`) unless exposing behind strict access control.
