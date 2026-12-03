# Node Exporter Module (`services/node-exporter`)

Self-contained Prometheus Node Exporter module (`v1.13.1-busybox` default) on `${DOCKER_NETWORK:-backend}` collecting host CPU, RAM, disk, and network metrics.

## Contents

- `compose.yml` — Base Node Exporter service (`node-exporter` / `monitoring` / `all` profiles), read-only host rootfs mount (`NODE_EXPORTER_MOUNT_MODE`), `infra` network
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays (`read_only: true`, `cap_drop: [ALL]` in `prod`)
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates

## Root Hub Usage (via `Makefile`)

```bash
make node-exporter-up ENV=prod
# Or full monitoring stack:
make up ENV=prod PROFILES=monitoring
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod
docker network inspect backend-prod >/dev/null 2>&1 || docker network create backend-prod
PAAY_ENV=prod docker compose --profile node-exporter -f compose.yml -f compose.prod.yml up -d
```

> On Windows Docker Desktop, set `NODE_EXPORTER_MOUNT_MODE=ro` in `.env.local` / `.env.test` (Linux production hosts default to `ro,rslave`).
