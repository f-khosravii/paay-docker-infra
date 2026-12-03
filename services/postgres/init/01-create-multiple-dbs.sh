#!/usr/bin/env sh

# Initializes additional databases and least-privilege per-app users during initial container setup.
# Supports:
#   POSTGRES_APP_USERS="db1:user1:pass1,db2:user2:pass2"  (recommended: isolated non-superuser per DB)
#   POSTGRES_MULTIPLE_DATABASES="db1,db2"                 (simple local mode owned by POSTGRES_USER)
# POSIX-sh compatible and wrapped in a subshell so sourcing cannot leak options or functions.
(
    set -eu

    admin_pw="${POSTGRES_PASSWORD:-}"
    if [ -z "$admin_pw" ] && [ -n "${POSTGRES_PASSWORD_FILE:-}" ] && [ -r "$POSTGRES_PASSWORD_FILE" ]; then
        admin_pw="$(cat "$POSTGRES_PASSWORD_FILE")"
    fi

    case "$admin_pw" in
        CHANGE_ME_*)
            echo "Refusing to initialize PostgreSQL with placeholder POSTGRES_PASSWORD." >&2
            exit 1
            ;;
    esac

    admin_user="${POSTGRES_USER:-postgres}"
    admin_db="${POSTGRES_DB:-postgres}"

    run_psql() {
        if [ -n "$admin_pw" ]; then
            PGPASSWORD="$admin_pw" psql "$@"
        else
            psql "$@"
        fi
    }

    validate_identifier() {
        value="$1"
        label="$2"
        if [ -z "$value" ]; then
            echo "Invalid empty $label." >&2
            return 1
        fi
        case "$value" in
            *[!a-zA-Z0-9_-]*|[0-9-]*)
                echo "Invalid $label: '$value' (must start with a letter or underscore and use [a-zA-Z0-9_-])." >&2
                return 1
                ;;
        esac
    }

    create_database_if_missing() {
        database="$1"
        owner="$2"

        validate_identifier "$database" "database name"
        validate_identifier "$owner" "owner role"

        echo "Ensuring PostgreSQL database '$database' exists (owner: $owner)..."
        run_psql -v ON_ERROR_STOP=1 --username "$admin_user" --dbname "$admin_db" \
            -v db="$database" -v owner="$owner" <<-'EOSQL'
            SELECT format('CREATE DATABASE %I OWNER %I', :'db', :'owner')
            WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'db')\gexec
EOSQL
    }

    create_app_user_and_db() {
        database="$1"
        role="$2"
        password="$3"

        validate_identifier "$database" "database name"
        validate_identifier "$role" "role name"
        if [ -z "$password" ]; then
            echo "Password must not be empty for app user '$role' (database '$database')." >&2
            return 1
        fi
        case "$password" in
            CHANGE_ME_*)
                echo "Refusing placeholder password for app user '$role' (database '$database')." >&2
                return 1
                ;;
        esac

        role_exists="$(run_psql -tA --username "$admin_user" --dbname "$admin_db" -v role="$role" <<-'EOSQL' 2>/dev/null || true
            SELECT 1 FROM pg_roles WHERE rolname = :'role';
EOSQL
        )"
        if [ "$role_exists" = "1" ]; then
            echo "PostgreSQL role '$role' already exists; preserving existing password and verifying privileges on '$database'."
        else
            echo "Ensuring least-privilege role '$role' and isolated database '$database'..."
            run_psql -v ON_ERROR_STOP=1 --username "$admin_user" --dbname "$admin_db" \
                -v role="$role" -v pass="$password" <<-'EOSQL'
                SELECT format(
                    'CREATE ROLE %I WITH NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT LOGIN PASSWORD %L',
                    :'role',
                    :'pass'
                )
                WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'role')\gexec
EOSQL
        fi

        create_database_if_missing "$database" "$role"

        run_psql -v ON_ERROR_STOP=1 --username "$admin_user" --dbname "$admin_db" \
            -v db="$database" -v role="$role" <<-'EOSQL'
            SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', :'db')\gexec
            SELECT format('GRANT ALL ON DATABASE %I TO %I', :'db', :'role')\gexec
EOSQL

        run_psql -v ON_ERROR_STOP=1 --username "$admin_user" --dbname "$database" \
            -v role="$role" <<-'EOSQL'
            SELECT format('REVOKE CREATE ON SCHEMA public FROM PUBLIC')\gexec
            SELECT format('GRANT ALL ON SCHEMA public TO %I', :'role')\gexec
EOSQL
    }

    if [ -n "${POSTGRES_MULTIPLE_DATABASES:-}" ]; then
        echo "Multiple database creation requested: $POSTGRES_MULTIPLE_DATABASES"
        old_ifs="$IFS"
        IFS=','
        # shellcheck disable=SC2086
        for raw_db in $POSTGRES_MULTIPLE_DATABASES; do
            IFS="$old_ifs"
            db="$(printf '%s' "$raw_db" | tr -d '[:space:]')"
            if [ -n "$db" ] && [ "$db" != "${POSTGRES_DB:-}" ]; then
                create_database_if_missing "$db" "$admin_user"
            fi
        done
        IFS="$old_ifs"
    fi

    if [ -n "${POSTGRES_APP_USERS:-}" ] || [ -n "${PAAY_APP_DB:-}" ]; then
        echo "Least-privilege app user provisioning requested."
        run_psql -v ON_ERROR_STOP=1 --username "$admin_user" --dbname "$admin_db" \
            -v admindb="$admin_db" <<-'EOSQL'
            SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', :'admindb')\gexec
            REVOKE ALL ON DATABASE postgres FROM PUBLIC;
EOSQL
    fi

    if [ -n "${POSTGRES_APP_USERS:-}" ]; then
        old_ifs="$IFS"
        IFS=','
        # shellcheck disable=SC2086
        for raw_entry in $POSTGRES_APP_USERS; do
            IFS="$old_ifs"
            entry="$(printf '%s' "$raw_entry" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
            if [ -z "$entry" ]; then
                continue
            fi

            case "$entry" in
                *:*:*)
                    db="${entry%%:*}"
                    rest="${entry#*:}"
                    role="${rest%%:*}"
                    pass="${rest#*:}"
                    create_app_user_and_db "$db" "$role" "$pass"
                    ;;
                *)
                    echo "Invalid POSTGRES_APP_USERS entry '$entry' (expected db:user:password)." >&2
                    exit 1
                    ;;
            esac
        done
        IFS="$old_ifs"
    fi

    if [ -n "${PAAY_APP_DB:-}" ]; then
        create_app_user_and_db "${PAAY_APP_DB}" "${PAAY_APP_USER:-}" "${PAAY_APP_PASS:-}"
    fi
)
