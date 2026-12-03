# Elasticsearch Module (`services/elasticsearch`)

Self-contained single-node Elasticsearch module (`9.5.4` default) on `${DOCKER_NETWORK:-backend}`, with `xpack.security` enforced in `prod` (supporting `ELASTIC_PASSWORD` or `ELASTIC_PASSWORD_FILE`).

## Contents

- `compose.yml` — Base Elasticsearch service (`elasticsearch` / `all` profiles), cluster healthcheck, `infra` network
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays (`memlock` ulimits & resource caps in `prod`)
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (`ES_JAVA_OPTS`, `ELASTIC_PASSWORD`, `ELASTIC_PASSWORD_FILE`)

## Root Hub Usage (via `Makefile`)

```bash
make elasticsearch-up ENV=prod
make elasticsearch-health ENV=prod
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod   # Set ELASTIC_PASSWORD (or ELASTIC_PASSWORD_FILE) and ES_JAVA_OPTS
docker network inspect backend-prod >/dev/null 2>&1 || docker network create backend-prod
PAAY_ENV=prod docker compose --profile elasticsearch -f compose.yml -f compose.prod.yml up -d
```

> On Linux production hosts, ensure `sysctl -w vm.max_map_count=262144` and keep JVM heap (`ES_JAVA_OPTS`) at `<= 50%` of `ELASTIC_MEM_LIMIT`.
