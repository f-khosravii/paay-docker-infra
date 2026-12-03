# Paay Docker Infra

Modular, multi-environment (`local`, `test`, `prod`) Docker infrastructure hub for the ecosystem. Designed so application repositories share centralized datastores, search, and edge proxies without duplicating infrastructure Compose setups per project.

## Included Services

### Core (Started by `make up`)
* **PostgreSQL 17** (`services/postgres`) — least-privilege per-app isolation + gzipped backup/restore
* **Redis 8** (`services/redis`) — persistent AOF/RDB in local/prod, in-memory `tmpfs` in test, `read_only` in prod

### Optional Profiles (Activated via `make <service>-up` or `PROFILES=...`)
* **Traefik v3** (`services/traefik`) — edge ingress router (`proxy*` network, ACME Let's Encrypt in prod)
* **Nginx 1.27** (`services/nginx`) — reverse proxy / static server (`proxy*` network, behind Traefik in prod)
* **Apache httpd 2.4** (`services/apache`) — reverse proxy / static server (`proxy*` network, behind Traefik in prod)
* **MariaDB 11.4** (`services/mariadb`) — least-privilege per-app isolation (`MARIADB_APP_USERS`)
* **MySQL 8.4** (`services/mysql`) — least-privilege per-app isolation (`MYSQL_APP_USERS`)
* **Elasticsearch 9.5** (`services/elasticsearch`) — single-node search engine (`xpack.security` enabled in prod)
* **Mailpit 1.34** (`services/mailpit`) — local/test SMTP sink + Web UI for capturing app emails
* **RustFS 1.0** (`services/rustfs`) — Apache 2.0 S3-compatible object storage (drop-in MinIO replacement)
* **Prometheus 3.13 LTS** (`services/prometheus`) — metrics scraper & TSDB (shares `monitoring` group profile)
* **Node Exporter 1.13** (`services/node-exporter`) — host CPU/RAM/Disk/network metrics exporter (shares `monitoring` group profile)
* **Grafana 13.3** (`services/grafana`) — dashboards UI with auto-provisioned Prometheus datasource (shares `monitoring` group profile; optional Traefik in prod)
* **Portainer CE 2.45 LTS** (`services/portainer`) — Docker management web UI (`proxy*` network, behind Traefik in prod)
* **Apache APISIX 3.21 + etcd 3.5** (`services/apisix`) — API gateway on `proxy*` with isolated internal `etcd` network
* **Service Blueprint** (`services/_template`) — starter template for future modules

---

## Requirements

* Docker
* Docker Compose `v2.20+` (for root `include` support)
* GNU Make (recommended — direct `docker compose` commands also work)

---

## Network & Port Architecture

Two separate external networks enforce defense-in-depth:
* **Datastore network (`DOCKER_NETWORK`):** `backend` (`local`), `backend-test` (`test`), `backend-prod` (`prod`)
* **Edge/Web network (`PROXY_NETWORK`):** `proxy` (`local`), `proxy-test` (`test`), `proxy-prod` (`prod`)

Web app containers join `proxy*` for HTTP traffic from Traefik/Nginx/Apache/APISIX and `backend*` for DB/Redis/Elasticsearch/Mailpit/RustFS access. Edge proxies never join `backend-prod`.

| Service | Profile | Network | `local` Ports | `test` Ports (`tmpfs`) | `prod` Ports |
|---|---|---|---|---|---|
| `postgres` | *(core)* | `backend*` | `127.0.0.1:5432` | `127.0.0.1:5433` | None |
| `redis` | *(core)* | `backend*` | `127.0.0.1:6379` | `127.0.0.1:6380` | None |
| `mariadb` | `mariadb` | `backend*` | `127.0.0.1:3306` | `127.0.0.1:3307` | None |
| `mysql` | `mysql` | `backend*` | `127.0.0.1:3308` | `127.0.0.1:3309` | None |
| `elasticsearch` | `elasticsearch` | `backend*` | `127.0.0.1:9200` | `127.0.0.1:9201` | None |
| `mailpit` | `mailpit` | `backend*` | `127.0.0.1:1025`, `8025` | `127.0.0.1:2526`, `8026` | None |
| `rustfs` | `rustfs` | `backend*` | `127.0.0.1:9000`, `9001` | `127.0.0.1:9400`, `9401` | None |
| `prometheus` | `prometheus`, `monitoring` | `backend*` | `127.0.0.1:9090` | `127.0.0.1:9490` | None |
| `node-exporter` | `node-exporter`, `monitoring` | `backend*` | `127.0.0.1:9100` | `127.0.0.1:9491` | None |
| `grafana` | `grafana`, `monitoring` | `backend*` + `proxy*` | `127.0.0.1:3000` | `127.0.0.1:3001` | None *(optional Traefik)* |
| `traefik` | `traefik` | `proxy*` | `80`, `443`, `127.0.0.1:8080` | `127.0.0.1:8088`, `8089` | `80`, `443` |
| `nginx` | `nginx` | `proxy*` | `127.0.0.1:8081` | `127.0.0.1:8083` | None *(via Traefik)* |
| `apache` | `apache` | `proxy*` | `127.0.0.1:8082` | `127.0.0.1:8084` | None *(via Traefik)* |
| `portainer` | `portainer` | `proxy*` | `127.0.0.1:9410` | `127.0.0.1:9411` | None *(via Traefik)* |
| `apisix` | `apisix` | `proxy*` + internal | `127.0.0.1:9080`, `9443`, `9180`, `9091`, `9092` | `127.0.0.1:9480`, `9481`, `9482` | None *(via Traefik)* |

---

## Quick Start

### Local Development
```bash
# Core services (postgres + redis)
make init

# Or include specific optional services:
make init PROFILES=traefik,mariadb
make mariadb-up
make elasticsearch-up

# Or everything at once:
make init PROFILES=all
```
> If running `docker compose up -d` directly without Make, create the `.env.local` files first (`make setup` or copy `.env.local.example`) and ensure the `backend` and `proxy` Docker networks exist.

### Ephemeral Test Suite (`ENV=test`)
Runs on isolated ports, isolated networks (`backend-test` / `proxy-test`), and RAM-only `tmpfs`:
```bash
make init ENV=test
make mariadb-up ENV=test
make nginx-up ENV=test
```

### Production (`ENV=prod`)
1. Generate env files (`make setup ENV=prod`), or create `.env.prod` only for the services you plan to run (root `make up ENV=prod PROFILES=...` does not require `.env.prod` for unused services):
```bash
make setup ENV=prod
```
2. Replace every `CHANGE_ME_*` placeholder in active `services/*/.env.prod` files (or mount secrets via `*_PASSWORD_FILE`, `GF_SECURITY_ADMIN_PASSWORD__FILE`, or `RUSTFS_*_FILE`).
3. Verify all configs and start only the services needed by your host:
```bash
make verify
make up ENV=prod PROFILES=traefik,mariadb
```
> **Single-Node Capacity Sizing (e.g., ~2 GiB RAM VPS):** Do **not** run `PROFILES=all` in production on constrained hosts. Enable only required profiles (`traefik`, selected datastore, optional lightweight monitoring) and tune `*_MEM_LIMIT` (and `ES_JAVA_OPTS` if enabling Elasticsearch) in `services/*/.env.prod` to match available RAM.
> **Standard Compose Files:** Root orchestration uses Compose Spec naming (`compose.yml`, `compose.override.yml` -> `compose.local.yml`, `compose.test.yml`, `compose.prod.yml`).

---

## Least-Privilege Database Isolation & Backups

* **PostgreSQL:** `POSTGRES_APP_USERS=db:user:pass,...` or `make postgres-create-app ENV=prod DB=app USER=app_user PASS=strong_pass`
* **MariaDB:** `MARIADB_APP_USERS=db:user:pass,...` or `make mariadb-create-app ENV=prod DB=app USER=app_user PASS=strong_pass`
* **MySQL:** `MYSQL_APP_USERS=db:user:pass,...` or `make mysql-create-app ENV=prod DB=app USER=app_user PASS=strong_pass`

```bash
# PostgreSQL gzipped backup & restore (set BACKUP_KEEP_DAYS=30 for retention pruning)
make postgres-backup ENV=prod
make postgres-backup ENV=prod DB=paliz_prod
make postgres-restore ENV=prod BACKUP=backups/file.sql.gz [DB=paliz_prod] [OWNER=paliz_user] CONFIRM_RESTORE=yes

# MariaDB / MySQL gzipped backup & restore
make mariadb-backup ENV=prod [DB=app_prod]
make mariadb-restore ENV=prod BACKUP=backups/file.sql.gz [DB=app_prod] CONFIRM_RESTORE=yes
make mysql-backup ENV=prod [DB=app_prod]
make mysql-restore ENV=prod BACKUP=backups/file.sql.gz [DB=app_prod] CONFIRM_RESTORE=yes
```

> **Production Safety:** `make clean ENV=prod` and `make <service>-clean ENV=prod` refuse to delete volumes unless `CONFIRM_DESTROY=yes` is explicitly provided.

---

## Connecting Application Repositories

Application repositories only need a lightweight `compose.yml` joining the external `proxy*` and/or `backend*` networks—no database or Traefik boilerplate duplicated per repo:

```yaml
services:
  app:
    build: .
    environment:
      DATABASE_URL: "postgresql://app_user:${APP_DB_PASS}@paay-prod-postgres:5432/app_prod"
      REDIS_URL: "redis://:${REDIS_PASS}@paay-prod-redis:6379/0"
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.my-app.rule=Host(`app.example.com`)"
      - "traefik.http.routers.my-app.entrypoints=websecure"
      - "traefik.http.routers.my-app.tls.certresolver=letsencrypt"
      - "traefik.http.services.my-app.loadbalancer.server.port=8000"
      - "traefik.docker.network=proxy-prod"
    networks:
      - proxy_net
      - backend_net

networks:
  proxy_net:
    external: true
    name: ${PROXY_NETWORK:-proxy-prod}
  backend_net:
    external: true
    name: ${DOCKER_NETWORK:-backend-prod}
```

> For `local` development, switch `paay-prod-*` hostnames to `paay-local-*` (or set `PAAY_ENV`) and use `PROXY_NETWORK=proxy` / `DOCKER_NETWORK=backend`.

---

## Secure Dashboard Access in Production (SSH Tunnel)

Admin UIs (`grafana`, `portainer`, `prometheus`, `mailpit`) bind no public ports in `prod`. To open them safely without exposing public routes, look up the container IP on the server and forward over SSH:

```bash
# On the server: find container IP (e.g., Grafana on backend-prod)
docker inspect -f '{{(index .NetworkSettings.Networks "backend-prod").IPAddress}}' paay-prod-grafana

# From your workstation: tunnel local port 3000 to that container IP
ssh -N -L 3000:<CONTAINER_IP>:3000 <user>@<server> -p <ssh_port>
# Then open http://127.0.0.1:3000 locally
```

