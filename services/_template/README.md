# Service Module Template (`services/_template`)

Use this template when adding new infrastructure modules (for example: `traefik`, `nginx`, `apache`, `mariadb`, `rustfs`).

## Checklist to Add a New Service `<name>`

1. Copy `services/_template` to `services/<name>`.
2. Replace placeholders:
   - `__SERVICE__` -> lowercase service/directory name (e.g., `mariadb`)
   - `__SERVICE_UPPER__` -> uppercase prefix (e.g., `MARIADB`)
   - `__IMAGE__` -> official Docker image (e.g., `mariadb`)
3. Define a real `healthcheck` in `compose.yml` and remove unused volumes/tmpfs if the service is stateless (e.g., `nginx`/`apache`).
4. Choose **network & port exposure** according to service role:
   - **Internal datastores/queues (`mariadb`, `postgres`, `redis`, `rabbitmq`):**
     - Attach ONLY to `infra` (`name: ${DOCKER_NETWORK:-backend}`).
     - Omit `ports:` in `compose.prod.yml` so only backend app containers can reach them.
   - **Edge ingress proxies (`traefik`, `nginx`, `apache`):**
     - Expose `80:80` / `443:443` in `compose.prod.yml`.
     - Use a dedicated edge network (`PROXY_NETWORK`, e.g., `proxy`) instead of `DOCKER_NETWORK` (`backend-prod`) so proxies never have direct network access to databases:
       ```yaml
       networks:
         - proxy
       # ...
       networks:
         proxy:
           external: true
           name: ${PROXY_NETWORK:-proxy}
       ```
       App web containers join BOTH `proxy` (for incoming HTTP from Traefik/Nginx) and `backend-prod` (to talk to Postgres/Redis).
5. Register the module in the root Compose files (root `compose.override.yml` automatically delegates to `compose.local.yml`):
   - `compose.yml` -> `- services/<name>/compose.yml`
   - `compose.local.yml` -> `- services/<name>/compose.local.yml`
   - `compose.test.yml` -> `- services/<name>/compose.test.yml`
   - `compose.prod.yml` -> `- services/<name>/compose.prod.yml`
6. If the service requires host-side operational helpers (such as backup/restore), keep them inside `services/<name>/scripts/` and document standalone usage in `services/<name>/README.md`.
7. Verify integrity & parity:
   ```bash
   make verify
   ```
   `Makefile` automatically discovers every service under `services/<name>/` (except `_template`) and exposes:
   - `make setup ENV=local|test|prod`
   - `make <name>-up / down / restart / logs / ps / config / clean ENV=...`
