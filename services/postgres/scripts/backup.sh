#!/usr/bin/env sh
set -eu

env_name="${1:-local}"
db_name="${2:-}"

case "$env_name" in
    local|test|prod) ;;
    *)
        echo "Usage: $0 [local|test|prod] [optional_db_name]" >&2
        exit 1
        ;;
esac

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

script_dir="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
service_dir="$(dirname "$script_dir")"
parent_dir="$(dirname "$service_dir")"
grandparent_dir="$(dirname "$parent_dir")"
if [ "$(basename "$parent_dir")" = "services" ] && [ -f "$grandparent_dir/compose.yml" ]; then
    root_dir="$grandparent_dir"
else
    root_dir="$service_dir"
fi

env_file="$service_dir/.env.$env_name"
backup_dir="${BACKUP_DIR:-$root_dir/backups}"
container="${CONTAINER_NAME:-paay-${env_name}-postgres}"

pg_user="${POSTGRES_USER:-}"
if [ -z "$pg_user" ]; then
    pg_user="$(read_env_var "$env_file" "POSTGRES_USER")"
fi
pg_user="${pg_user:-postgres}"

if [ -n "$db_name" ]; then
    case "$db_name" in
        *[!a-zA-Z0-9_-]*|[0-9-]*)
            echo "Invalid database name: '$db_name'" >&2
            exit 1
            ;;
    esac
fi

mkdir -p "$backup_dir"
timestamp="$(date +%Y%m%d-%H%M%S)"
tmp_file=""
trap 'rm -f "$tmp_file"' EXIT INT TERM

if [ -n "$db_name" ]; then
    out_file="$backup_dir/paay-${env_name}-postgres-${db_name}-${timestamp}.sql.gz"
    tmp_file="${out_file}.tmp"
    echo "Backing up database '$db_name' from container '$container'..."
    docker exec "$container" sh -c '
        set -eu
        trap "rm -f /tmp/pg_backup.sql" EXIT
        pw="${POSTGRES_PASSWORD:-}"
        if [ -z "$pw" ] && [ -n "${POSTGRES_PASSWORD_FILE:-}" ] && [ -r "$POSTGRES_PASSWORD_FILE" ]; then
            pw="$(cat "$POSTGRES_PASSWORD_FILE")"
        fi
        if [ -n "$pw" ]; then export PGPASSWORD="$pw"; fi
        pg_dump -U "$1" -d "$2" --clean --if-exists > /tmp/pg_backup.sql
        gzip -c /tmp/pg_backup.sql
    ' sh "$pg_user" "$db_name" > "$tmp_file"
else
    out_file="$backup_dir/paay-${env_name}-postgres-all-${timestamp}.sql.gz"
    tmp_file="${out_file}.tmp"
    echo "Backing up full PostgreSQL cluster from container '$container'..."
    docker exec "$container" sh -c '
        set -eu
        trap "rm -f /tmp/pg_backup.sql" EXIT
        pw="${POSTGRES_PASSWORD:-}"
        if [ -z "$pw" ] && [ -n "${POSTGRES_PASSWORD_FILE:-}" ] && [ -r "$POSTGRES_PASSWORD_FILE" ]; then
            pw="$(cat "$POSTGRES_PASSWORD_FILE")"
        fi
        if [ -n "$pw" ]; then export PGPASSWORD="$pw"; fi
        pg_dumpall -U "$1" --clean --if-exists > /tmp/pg_backup.sql
        gzip -c /tmp/pg_backup.sql
    ' sh "$pg_user" > "$tmp_file"
fi

gzip -t "$tmp_file"
mv "$tmp_file" "$out_file"
tmp_file=""
echo "Backup saved and verified: $out_file"

keep_days="$(printf '%s' "${BACKUP_KEEP_DAYS:-}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
if [ -z "$keep_days" ]; then
    keep_days="$(read_env_var "$root_dir/.env.$env_name" "BACKUP_KEEP_DAYS" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
fi
if [ -z "$keep_days" ]; then
    keep_days="$(read_env_var "$env_file" "BACKUP_KEEP_DAYS" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
fi

if [ -n "$keep_days" ]; then
    case "$keep_days" in
        *[!0-9]*|"")
            echo "Ignoring invalid BACKUP_KEEP_DAYS='$keep_days'" >&2
            ;;
        *)
            if [ "$keep_days" -gt 0 ]; then
                find "$backup_dir" -maxdepth 1 -type f -name "paay-${env_name}-postgres-*.sql.gz" -mtime +"$((keep_days - 1))" -delete
            fi
            ;;
    esac
fi
