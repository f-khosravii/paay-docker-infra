# Paay Docker Infra

مرکز زیرساخت ماژولار و چندمحیطی (`local`، `test`، `prod`) مبتنی بر Docker Compose؛ طراحی‌شده برای اینکه پروژه‌های مختلف بدون تکرار فایل‌های Compose و تنظیمات زیرساخت، از یک مرجع استاندارد و مشترک استفاده کنند.

## سرویس‌های موجود

### سرویس‌های پایه (اجرای پیش‌فرض با `make up`)
* **PostgreSQL 17** (`services/postgres`) — ایزوله‌سازی کم‌دسترسی برای هر پروژه + بکاپ و بازیابی فشرده
* **Redis 8** (`services/redis`) — پایدار (AOF/RDB) در `local`/`prod`، تماماً در حافظه (`tmpfs`) در `test` و `read_only` در `prod`

### سرویس‌های اختیاری (فعال‌سازی با `make <service>-up` یا `PROFILES=...`)
* **Traefik v3** (`services/traefik`) — روتر ورودی اصلی روی شبکه `proxy*` همراه با Let's Encrypt در `prod`
* **Nginx 1.27** (`services/nginx`) — وب‌سرور / Reverse Proxy روی شبکه `proxy*` (پشت Traefik در `prod`)
* **Apache httpd 2.4** (`services/apache`) — وب‌سرور / Reverse Proxy روی شبکه `proxy*` (پشت Traefik در `prod`)
* **MariaDB 11.4** (`services/mariadb`) — ایزوله‌سازی کم‌دسترسی هر پروژه با `MARIADB_APP_USERS`
* **MySQL 8.4** (`services/mysql`) — ایزوله‌سازی کم‌دسترسی هر پروژه با `MYSQL_APP_USERS`
* **Elasticsearch 9.5** (`services/elasticsearch`) — موتور جست‌وجوی تک‌نود (با امنیت فعال در `prod`)
* **Mailpit 1.34** (`services/mailpit`) — سرور SMTP تست + رابط وب برای مشاهده ایمیل‌های محیط توسعه و تست
* **RustFS 1.0** (`services/rustfs`) — ذخیره‌سازی شی‌ء سازگار با S3 (جایگزین مدرن MinIO با لایسنس Apache 2.0)
* **Prometheus 3.13 LTS** (`services/prometheus`) — جمع‌آوری متریک‌ها و پایگاه‌داده سری‌زمانی (همراه با پروفایل گروهی `monitoring`)
* **Node Exporter 1.13** (`services/node-exporter`) — استخراج متریک‌های CPU/RAM/Disk/شبکه هاست (همراه با پروفایل گروهی `monitoring`)
* **Grafana 13.3** (`services/grafana`) — داشبورد مانیتورینگ با اتصال خودکار به Prometheus (پروفایل گروهی `monitoring` + برچسب اختیاری Traefik در `prod`)
* **Portainer CE 2.45 LTS** (`services/portainer`) — رابط وب مدیریت داکر روی شبکه `proxy*` (پشت Traefik در `prod`)
* **Apache APISIX 3.21 + etcd 3.5** (`services/apisix`) — API Gateway روی شبکه `proxy*` با شبکه داخلی ایزوله برای `etcd`
* **الگوی سرویس جدید** (`services/_template`) — قالب استاندارد برای افزودن سرویس‌های آینده

---

## معماری شبکه و پورت‌ها

دو شبکه مجزا برای جداسازی لایه وب از دیتابیس‌ها:
* **شبکه دیتاستور (`DOCKER_NETWORK`):** `backend` (`local`)، `backend-test` (`test`)، `backend-prod` (`prod`)
* **شبکه Edge/وب (`PROXY_NETWORK`):** `proxy` (`local`)، `proxy-test` (`test`)، `proxy-prod` (`prod`)

کانتینر هر اپلیکیشن برای دریافت ترافیک وب به `proxy*` و برای اتصال به دیتابیس/Redis/Elasticsearch/Mailpit/RustFS به `backend*` وصل می‌شود؛ سرویس‌های Edge هرگز به شبکه دیتابیس (`backend-prod`) دسترسی ندارند.

| سرویس | پروفایل | شبکه | پورت `local` | پورت `test` (`tmpfs`) | پورت `prod` |
|---|---|---|---|---|---|
| `postgres` | *(پایه)* | `backend*` | `127.0.0.1:5432` | `127.0.0.1:5433` | هیچ |
| `redis` | *(پایه)* | `backend*` | `127.0.0.1:6379` | `127.0.0.1:6380` | هیچ |
| `mariadb` | `mariadb` | `backend*` | `127.0.0.1:3306` | `127.0.0.1:3307` | هیچ |
| `mysql` | `mysql` | `backend*` | `127.0.0.1:3308` | `127.0.0.1:3309` | هیچ |
| `elasticsearch` | `elasticsearch` | `backend*` | `127.0.0.1:9200` | `127.0.0.1:9201` | هیچ |
| `mailpit` | `mailpit` | `backend*` | `127.0.0.1:1025`، `8025` | `127.0.0.1:2526`، `8026` | هیچ |
| `rustfs` | `rustfs` | `backend*` | `127.0.0.1:9000`، `9001` | `127.0.0.1:9400`، `9401` | هیچ |
| `prometheus` | `prometheus`، `monitoring` | `backend*` | `127.0.0.1:9090` | `127.0.0.1:9490` | هیچ |
| `node-exporter` | `node-exporter`، `monitoring` | `backend*` | `127.0.0.1:9100` | `127.0.0.1:9491` | هیچ |
| `grafana` | `grafana`، `monitoring` | `backend*` + `proxy*` | `127.0.0.1:3000` | `127.0.0.1:3001` | هیچ *(Traefik اختیاری)* |
| `traefik` | `traefik` | `proxy*` | `80`، `443`، `127.0.0.1:8080` | `127.0.0.1:8088`، `8089` | `80`، `443` |
| `nginx` | `nginx` | `proxy*` | `127.0.0.1:8081` | `127.0.0.1:8083` | هیچ *(پشت Traefik)* |
| `apache` | `apache` | `proxy*` | `127.0.0.1:8082` | `127.0.0.1:8084` | هیچ *(پشت Traefik)* |
| `portainer` | `portainer` | `proxy*` | `127.0.0.1:9410` | `127.0.0.1:9411` | هیچ *(پشت Traefik)* |
| `apisix` | `apisix` | `proxy*` + داخلی | `127.0.0.1:9080`، `9443`، `9180`، `9091`، `9092` | `127.0.0.1:9480`، `9481`، `9482` | هیچ *(پشت Traefik)* |

---

## شروع سریع

### محیط توسعه (`local`)
```bash
# سرویس‌های پایه (postgres + redis)
make init

# یا با سرویس‌های انتخابی:
make init PROFILES=traefik,mariadb
make mariadb-up
make elasticsearch-up

# یا همه سرویس‌ها با هم:
make init PROFILES=all
```
> در صورت اجرای مستقیم `docker compose up -d` بدون `Make`، ابتدا فایل‌های `.env.local` را بسازید (`make setup` یا کپی از `.env.local.example`) و از وجود شبکه‌های `backend` و `proxy` مطمئن شوید.

### محیط تست (`test` — تماماً ایزوله و روی RAM)
```bash
make init ENV=test
make mariadb-up ENV=test
make nginx-up ENV=test
```

### محیط پروداکشن (`prod`)
۱. ساخت فایل‌های محیطی (`make setup ENV=prod`) یا ایجاد `.env.prod` فقط برای سرویس‌هایی که قصد اجرای آن‌ها را دارید (دستور `make up ENV=prod PROFILES=...` برای سرویس‌های غیرفعال نیاز به `.env.prod` ندارد):
```bash
make setup ENV=prod
```
۲. تمام مقادیر `CHANGE_ME_*` را در `services/*/.env.prod` سرویس‌های فعال تغییر دهید (یا فایل‌های سکرت را از طریق `*_PASSWORD_FILE`، `GF_SECURITY_ADMIN_PASSWORD__FILE` یا `RUSTFS_*_FILE` متصل کنید).
۳. اعتبارسنجی نهایی و اجرای فقط سرویس‌های مورد نیاز سرور:
```bash
make verify
make up ENV=prod PROFILES=traefik,mariadb
```
> **ظرفیت‌سنجی روی سرورهای با رم محدود (مثلاً VPS ~2 GiB RAM):** در محیط `prod` روی سرورهای کوچک از اجرای `PROFILES=all` خودداری کنید؛ فقط پروفایل‌های لازم را فعال کرده و مقادیر `*_MEM_LIMIT` (و در صورت نیاز `ES_JAVA_OPTS`) را متناسب با رم واقعی در `services/*/.env.prod` تنظیم کنید.
> **استاندارد نام‌گذاری Compose:** فایل‌های ریشه با ساختار `compose.yml`، `compose.override.yml` (ارجاع به `compose.local.yml`)، `compose.test.yml` و `compose.prod.yml` یکپارچه شده‌اند.

---

## ایزوله‌سازی دیتابیس و بکاپ

* **PostgreSQL:** `POSTGRES_APP_USERS=db:user:pass,...` یا `make postgres-create-app ENV=prod DB=app USER=app_user PASS=strong_pass`
* **MariaDB:** `MARIADB_APP_USERS=db:user:pass,...` یا `make mariadb-create-app ENV=prod DB=app USER=app_user PASS=strong_pass`
* **MySQL:** `MYSQL_APP_USERS=db:user:pass,...` یا `make mysql-create-app ENV=prod DB=app USER=app_user PASS=strong_pass`

```bash
# بکاپ و بازیابی فشرده PostgreSQL (برای پاک‌سازی خودکار بکاپ‌های قدیمی BACKUP_KEEP_DAYS=30 را تنظیم کنید)
make postgres-backup ENV=prod
make postgres-backup ENV=prod DB=paliz_prod
make postgres-restore ENV=prod BACKUP=backups/file.sql.gz [DB=paliz_prod] [OWNER=paliz_user] CONFIRM_RESTORE=yes

# بکاپ و بازیابی فشرده MariaDB و MySQL
make mariadb-backup ENV=prod [DB=app_prod]
make mariadb-restore ENV=prod BACKUP=backups/file.sql.gz [DB=app_prod] CONFIRM_RESTORE=yes
make mysql-backup ENV=prod [DB=app_prod]
make mysql-restore ENV=prod BACKUP=backups/file.sql.gz [DB=app_prod] CONFIRM_RESTORE=yes
```

> **محافظت در پروداکشن:** اجرای `make clean ENV=prod` و `make <service>-clean ENV=prod` بدون تایید صریح `CONFIRM_DESTROY=yes` مسدود است.

---

## اتصال مخزن اپلیکیشن‌ها به این زیرساخت

پروژه‌های اپلیکیشن فقط کافی است در `compose.yml` خود به شبکه‌های خارجی `proxy*` و `backend*` وصل شوند و دیگر نیازی به تکرار تنظیمات دیتابیس یا Traefik ندارند:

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

> در محیط `local` به‌جای پیشوند `paay-prod-*` از `paay-local-*` و شبکه‌های پیش‌فرض `proxy` و `backend` استفاده کنید.

---

## دسترسی امن به داشبوردها در پروداکشن (SSH Tunnel)

سرویس‌های مدیریتی مثل `grafana`، `portainer`، `prometheus` و `mailpit` در محیط `prod` هیچ پورت عمومی باز نمی‌کنند. برای دسترسی امن بدون بازکردن پورت روی اینترنت، از تانل SSH استفاده کنید:

```bash
# روی سرور: دریافت IP کانتینر (مثلاً Grafana روی شبکه backend-prod)
docker inspect -f '{{(index .NetworkSettings.Networks "backend-prod").IPAddress}}' paay-prod-grafana

# روی سیستم خودتان: فوروارد پورت محلی ۳۰۰۰ به IP کانتینر
ssh -N -L 3000:<CONTAINER_IP>:3000 <user>@<server> -p <ssh_port>
# سپس باز کردن http://127.0.0.1:3000 در مرورگر محلی
```

