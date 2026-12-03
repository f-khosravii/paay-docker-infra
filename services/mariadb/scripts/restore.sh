#!/usr/bin/env sh
set -eu

env_name="${1:-}"
backup_file="${2:-}"
db_name="${3:-}"

case "$env_name" in
    local|test|prod) ;;
    *)
        echo "Usage: $0 <local|test|prod> <backup_file.sql.gz> [optional_db_name]" >&2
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

if [ -n "$db_name" ]; then
    case "$db_name" in
        *[!a-zA-Z0-9_-]*|[0-9-]*)
            echo "Invalid database name: '$db_name'" >&2
            exit 1
            ;;
    esac
fi

container="${CONTAINER_NAME:-paay-${env_name}-mariadb}"

restore_stream() {
    docker exec -i "$container" sh -c '
        set -eu
        pw="${MARIADB_ROOT_PASSWORD:-}"
        if [ -z "$pw" ] && [ -n "${MARIADB_ROOT_PASSWORD_FILE:-}" ] && [ -r "$MARIADB_ROOT_PASSWORD_FILE" ]; then
            pw="$(cat "$MARIADB_ROOT_PASSWORD_FILE")"
        fi
        db="$1"
        if [ -n "$db" ]; then
            MYSQL_PWD="$pw" mariadb --protocol=socket -u root -e "CREATE DATABASE IF NOT EXISTS \`${db}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
            MYSQL_PWD="$pw" exec mariadb --protocol=socket -u root "$db"
        else
            MYSQL_PWD="$pw" mariadb --protocol=socket -u root
            MYSQL_PWD="$pw" mariadb --protocol=socket -u root -e "FLUSH PRIVILEGES;"
        fi
    ' sh "$db_name"
}

echo "Restoring '$backup_file' into '$container' (database: ${db_name:-ALL})..."
case "$backup_file" in
    *.gz)
        gzip -t "$backup_file"
        gunzip -c "$backup_file" | restore_stream
        ;;
    *)
        restore_stream < "$backup_file"
        ;;
esac

echo "Restore completed."
