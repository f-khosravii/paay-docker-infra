#!/usr/bin/env sh
set -eu

env_name="${1:-}"
backup_file="${2:-}"
db_name="${3:-}"
owner_role="${4:-${OWNER:-}}"

case "$env_name" in
    local|test|prod) ;;
    *)
        echo "Usage: $0 <local|test|prod> <backup_file.sql.gz> [optional_db_name] [optional_owner_role]" >&2
        exit 1
        ;;
esac

if [ -z "$backup_file" ] || [ ! -f "$backup_file" ]; then
    echo "Backup file not found: '$backup_file'" >&2
    exit 1
fi

if [ "$env_name" = "prod" ] && [ "${CONFIRM_RESTORE:-}" != "yes" ]; then
    echo "Refusing to restore into production without CONFIRM_RESTORE=yes." >&2
    exit 1
fi

read_env_var() {
    file="$1"
    key="$2"
    [ -f "$file" ] || return 0
    awk -v k="$key" '
        /^[[:space:]]*(#|$)/ { next }
        {
            line = $0
            sub(/^[[:space:]]*export[[:space:]]+/, "", line)
            idx = index(line, "=")
            if (idx == 0) next
            name = substr(line, 1, idx - 1)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", name)
            if (name != k) next
            val = substr(line, idx + 1)
            sub(/\r$/, "", val)
            sub(/^[[:space:]]+/, "", val)
            if ((val ~ /^".*"$/) || (val ~ /^'\''.*'\''$/)) {
                val = substr(val, 2, length(val) - 2)
            } else {
                sub(/[[:space:]]+#.*$/, "", val)
                sub(/[[:space:]]+$/, "", val)
            }
            print val
            exit
        }
    ' "$file"
}

script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
service_dir="$(dirname "$script_dir")"
env_file="$service_dir/.env.$env_name"
container="${CONTAINER_NAME:-paay-${env_name}-postgres}"

pg_user="${POSTGRES_USER:-}"
if [ -z "$pg_user" ]; then
    pg_user="$(read_env_var "$env_file" "POSTGRES_USER")"
fi
pg_user="${pg_user:-postgres}"

case "$pg_user" in
    *[!a-zA-Z0-9_-]*|"")
        echo "Invalid POSTGRES_USER identifier: '$pg_user'" >&2
        exit 1
        ;;
esac

if [ -n "$db_name" ]; then
    case "$db_name" in
        *[!a-zA-Z0-9_-]*|[0-9-]*)
            echo "Invalid database name: '$db_name'" >&2
            exit 1
            ;;
    esac
fi

if [ -n "$owner_role" ]; then
    case "$owner_role" in
        *[!a-zA-Z0-9_-]*|[0-9-]*)
            echo "Invalid owner role name: '$owner_role'" >&2
            exit 1
            ;;
    esac
fi

target_db="${db_name:-postgres}"

echo "Restoring '$backup_file' into '$container' (database: $target_db)..."
case "$backup_file" in
    *.gz)
        gzip -t "$backup_file"
        if [ -n "$db_name" ]; then
            docker exec -i "$container" sh -c '
                set -eu
                trap "rm -f /tmp/restore.sql" EXIT
                pw="${POSTGRES_PASSWORD:-}"
                if [ -z "$pw" ] && [ -n "${POSTGRES_PASSWORD_FILE:-}" ] && [ -r "$POSTGRES_PASSWORD_FILE" ]; then
                    pw="$(cat "$POSTGRES_PASSWORD_FILE")"
                fi
                if [ -n "$pw" ]; then export PGPASSWORD="$pw"; fi
                gunzip -c > /tmp/restore.sql
                exists="$(psql -tA -U "$1" -d "${POSTGRES_DB:-postgres}" -v db="$2" <<-"EOSQL"
                    SELECT 1 FROM pg_database WHERE datname = :'db';
EOSQL
                )"
                if [ "$exists" != "1" ]; then
                    psql -v ON_ERROR_STOP=1 -U "$1" -d "${POSTGRES_DB:-postgres}" -v db="$2" <<-"EOSQL"
                        SELECT format('CREATE DATABASE %I', :'db')\gexec
EOSQL
                fi
                psql -v ON_ERROR_STOP=1 -U "$1" -d "$2" < /tmp/restore.sql
                if [ -n "$3" ]; then
                    psql -v ON_ERROR_STOP=1 -U "$1" -d "${POSTGRES_DB:-postgres}" -v db="$2" -v owner="$3" <<-"EOSQL"
                        SELECT format('ALTER DATABASE %I OWNER TO %I', :'db', :'owner')\gexec
                        SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', :'db')\gexec
                        SELECT format('GRANT ALL ON DATABASE %I TO %I', :'db', :'owner')\gexec
EOSQL
                elif [ "$exists" != "1" ]; then
                    echo "Note: database '$2' was auto-created owned by '$1'. Pass OWNER=<role> or run 'make postgres-create-app' to restrict PUBLIC access."
                fi
            ' sh "$pg_user" "$target_db" "$owner_role" < "$backup_file"
        else
            docker exec -i "$container" sh -c '
                set -eu
                trap "rm -f /tmp/restore.raw.sql /tmp/restore.sql" EXIT
                pw="${POSTGRES_PASSWORD:-}"
                if [ -z "$pw" ] && [ -n "${POSTGRES_PASSWORD_FILE:-}" ] && [ -r "$POSTGRES_PASSWORD_FILE" ]; then
                    pw="$(cat "$POSTGRES_PASSWORD_FILE")"
                fi
                if [ -n "$pw" ]; then export PGPASSWORD="$pw"; fi
                gunzip -c > /tmp/restore.raw.sql
                sed -e "/^DROP ROLE IF EXISTS $1;$/d" -e "/^CREATE ROLE $1;$/d" -e "/^DROP ROLE IF EXISTS .$1.;$/d" -e "/^CREATE ROLE .$1.;$/d" /tmp/restore.raw.sql > /tmp/restore.sql
                rm -f /tmp/restore.raw.sql
                psql -v ON_ERROR_STOP=1 -U "$1" -d "$2" < /tmp/restore.sql
            ' sh "$pg_user" "$target_db" < "$backup_file"
        fi
        ;;
    *)
        if [ -n "$db_name" ]; then
            docker exec -i "$container" sh -c '
                set -eu
                trap "rm -f /tmp/restore.sql" EXIT
                pw="${POSTGRES_PASSWORD:-}"
                if [ -z "$pw" ] && [ -n "${POSTGRES_PASSWORD_FILE:-}" ] && [ -r "$POSTGRES_PASSWORD_FILE" ]; then
                    pw="$(cat "$POSTGRES_PASSWORD_FILE")"
                fi
                if [ -n "$pw" ]; then export PGPASSWORD="$pw"; fi
                cat > /tmp/restore.sql
                exists="$(psql -tA -U "$1" -d "${POSTGRES_DB:-postgres}" -v db="$2" <<-"EOSQL"
                    SELECT 1 FROM pg_database WHERE datname = :'db';
EOSQL
                )"
                if [ "$exists" != "1" ]; then
                    psql -v ON_ERROR_STOP=1 -U "$1" -d "${POSTGRES_DB:-postgres}" -v db="$2" <<-"EOSQL"
                        SELECT format('CREATE DATABASE %I', :'db')\gexec
EOSQL
                fi
                psql -v ON_ERROR_STOP=1 -U "$1" -d "$2" < /tmp/restore.sql
                if [ -n "$3" ]; then
                    psql -v ON_ERROR_STOP=1 -U "$1" -d "${POSTGRES_DB:-postgres}" -v db="$2" -v owner="$3" <<-"EOSQL"
                        SELECT format('ALTER DATABASE %I OWNER TO %I', :'db', :'owner')\gexec
                        SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', :'db')\gexec
                        SELECT format('GRANT ALL ON DATABASE %I TO %I', :'db', :'owner')\gexec
EOSQL
                elif [ "$exists" != "1" ]; then
                    echo "Note: database '$2' was auto-created owned by '$1'. Pass OWNER=<role> or run 'make postgres-create-app' to restrict PUBLIC access."
                fi
            ' sh "$pg_user" "$target_db" "$owner_role" < "$backup_file"
        else
            docker exec -i "$container" sh -c '
                set -eu
                trap "rm -f /tmp/restore.raw.sql /tmp/restore.sql" EXIT
                pw="${POSTGRES_PASSWORD:-}"
                if [ -z "$pw" ] && [ -n "${POSTGRES_PASSWORD_FILE:-}" ] && [ -r "$POSTGRES_PASSWORD_FILE" ]; then
                    pw="$(cat "$POSTGRES_PASSWORD_FILE")"
                fi
                if [ -n "$pw" ]; then export PGPASSWORD="$pw"; fi
                cat > /tmp/restore.raw.sql
                sed -e "/^DROP ROLE IF EXISTS $1;$/d" -e "/^CREATE ROLE $1;$/d" -e "/^DROP ROLE IF EXISTS .$1.;$/d" -e "/^CREATE ROLE .$1.;$/d" /tmp/restore.raw.sql > /tmp/restore.sql
                rm -f /tmp/restore.raw.sql
                psql -v ON_ERROR_STOP=1 -U "$1" -d "$2" < /tmp/restore.sql
            ' sh "$pg_user" "$target_db" < "$backup_file"
        fi
        ;;
esac

echo "Restore completed."
