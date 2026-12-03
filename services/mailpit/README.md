# Mailpit Module (`services/mailpit`)

Self-contained Mailpit SMTP capture & Web UI module (`v1.34.1` default) on `${DOCKER_NETWORK:-backend}`, with `MP_UI_AUTH` authentication enforced in `prod`.

## Contents

- `compose.yml` — Base Mailpit service (`mailpit` / `all` profiles), `readyz` healthcheck, `infra` network
- `compose.override.yml` — Delegates to `compose.local.yml` when run standalone
- `compose.local.yml` / `compose.test.yml` / `compose.prod.yml` — Environment overlays (`read_only: true`, `cap_drop: [ALL]` in `prod`)
- `.env.local.example` / `.env.test.example` / `.env.prod.example` — Environment templates (`MP_UI_AUTH` required in `prod`)

## Root Hub Usage (via `Makefile`)

```bash
make mailpit-up ENV=local
make mailpit-logs ENV=local
```

## Standalone Usage

```bash
cp .env.local.example .env.local
docker network inspect backend >/dev/null 2>&1 || docker network create backend
docker compose --profile mailpit -f compose.yml -f compose.local.yml up -d
```
