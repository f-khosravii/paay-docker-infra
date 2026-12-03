#!/usr/bin/env sh
set -eu

env_name="${1:-}"
db_name="${2:-}"
role_name="${3:-}"
role_pass="${4:-}"

case "$env_name" in
    local|test|prod) ;;
    *)
        echo "Usage: $0 <local|test|prod> <db_name> <user_name> <password>" >&2
        exit 1
        ;;
esac

validate_identifier() {
    value="$1"
    label="$2"
    if [ -z "$value" ]; then
        echo "Invalid empty $label." >&2
        exit 1
    fi
    case "$value" in
        *[!a-zA-Z0-9_-]*|[0-9-]*)
            echo "Invalid $label: '$value'" >&2
            exit 1
            ;;
    esac
}

validate_identifier "$db_name" "database name"
validate_identifier "$role_name" "user name"
if [ -z "$role_pass" ]; then
    echo "Password must not be empty." >&2
    exit 1
fi

container="${CONTAINER_NAME:-paay-${env_name}-mariadb}"
PAAY_APP_DB="$db_name" PAAY_APP_USER="$role_name" PAAY_APP_PASS="$role_pass" \
    docker exec -e MARIADB_MULTIPLE_DATABASES= -e MARIADB_APP_USERS= -e PAAY_APP_DB -e PAAY_APP_USER -e PAAY_APP_PASS "$container" \
    sh /docker-entrypoint-initdb.d/01-create-multiple-dbs.sh

echo "Provisioned isolated database '$db_name' for least-privilege user '$role_name' in '$container'."
