# Prometheus Module (`services/prometheus`)

Self-contained Prometheus metrics scraper & TSDB module (`v3.13.5` default) on `${DOCKER_NETWORK:-backend}`, hardened with `read_only: true` and `cap_drop: [ALL]` in `prod`.

## Contents

- `compose.yml` — Base Prometheus service (`prometheus` / `monitoring` / `all` profiles), `/-/ready` healthcheck, `infra` network
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (`PROMETHEUS_RETENTION`)
- `prometheus.yml` — Scrape configuration mounted read-only (scrapes Prometheus & `node-exporter`)

## Root Hub Usage (via `Makefile`)

```bash
make prometheus-up ENV=prod
# Or full monitoring stack (prometheus + node-exporter + grafana):
make up ENV=prod PROFILES=monitoring
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod
docker network inspect backend-prod >/dev/null 2>&1 || docker network create backend-prod
PAAY_ENV=prod docker compose --profile prometheus -f compose.yml -f compose.prod.yml up -d
```
