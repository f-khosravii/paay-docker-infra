# RustFS Module (`services/rustfs`)

Self-contained RustFS S3-compatible object storage module (`1.0.7` default; Apache 2.0) on `${DOCKER_NETWORK:-backend}`, hardened with `read_only: true` and `cap_drop: [ALL]` in `prod`.

## Contents

- `compose.yml` — Base RustFS service (`rustfs` / `all` profiles), API (`9000`) & console (`9001`) healthchecks, `infra` network
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays (validates `RUSTFS_ACCESS_KEY`/`SECRET_KEY` or `*_FILE` in `prod`)
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates

## Root Hub Usage (via `Makefile`)

```bash
make rustfs-up ENV=prod
make rustfs-health ENV=prod
```

## Standalone Usage

```bash
cp .env.prod.example .env.prod   # Set RUSTFS_ACCESS_KEY & RUSTFS_SECRET_KEY (or *_FILE)
docker network inspect backend-prod >/dev/null 2>&1 || docker network create backend-prod
PAAY_ENV=prod docker compose --profile rustfs -f compose.yml -f compose.prod.yml up -d
```
