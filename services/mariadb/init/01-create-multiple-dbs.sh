#!/usr/bin/env sh

# Initializes additional databases and least-privilege per-app users in MariaDB.
# Supports:
#   MARIADB_APP_USERS="db1:user1:pass1,db2:user2:pass2"
#   MARIADB_MULTIPLE_DATABASES="db1,db2"
(
    set -eu

    root_pw="${MARIADB_ROOT_PASSWORD:-}"
    if [ -z "$root_pw" ] && [ -n "${MARIADB_ROOT_PASSWORD_FILE:-}" ] && [ -r "$MARIADB_ROOT_PASSWORD_FILE" ]; then
        root_pw="$(cat "$MARIADB_ROOT_PASSWORD_FILE")"
    fi

    case "$root_pw" in
        CHANGE_ME_*)
            echo "Refusing to initialize MariaDB with placeholder MARIADB_ROOT_PASSWORD." >&2
            exit 1
            ;;
    esac

    run_sql() {
        MYSQL_PWD="$root_pw" mariadb --protocol=socket -u root "$@"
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

    escape_sql_str() {
        printf '%s' "$1" | sed "s/\\\\/\\\\\\\\/g; s/'/''/g"
    }

    create_database_if_missing() {
        database="$1"
        validate_identifier "$database" "database name"
        echo "Ensuring MariaDB database '$database' exists..."
        run_sql <<-EOSQL
            CREATE DATABASE IF NOT EXISTS \`${database}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
EOSQL
    }

    create_app_user_and_db() {
        database="$1"
        role="$2"
        password="$3"

        validate_identifier "$database" "database name"
        validate_identifier "$role" "user name"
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

        escaped_pw="$(escape_sql_str "$password")"
        create_database_if_missing "$database"

        user_exists="$(run_sql -NBe "SELECT 1 FROM mysql.user WHERE user='${role}' AND host='%' LIMIT 1;" 2>/dev/null || true)"
        if [ "$user_exists" = "1" ]; then
            echo "MariaDB user '$role' already exists; preserving existing password and ensuring privileges on '$database'."
        else
            echo "Ensuring least-privilege MariaDB user '$role' for '$database'..."
        fi
        run_sql <<-EOSQL
            CREATE USER IF NOT EXISTS '${role}'@'%' IDENTIFIED BY '${escaped_pw}';
            GRANT ALL PRIVILEGES ON \`${database}\`.* TO '${role}'@'%';
            FLUSH PRIVILEGES;
EOSQL
    }

    if [ -n "${MARIADB_MULTIPLE_DATABASES:-}" ]; then
        old_ifs="$IFS"
        IFS=','
        # shellcheck disable=SC2086
        for raw_db in $MARIADB_MULTIPLE_DATABASES; do
            IFS="$old_ifs"
            db="$(printf '%s' "$raw_db" | tr -d '[:space:]')"
            if [ -n "$db" ]; then
                create_database_if_missing "$db"
            fi
        done
        IFS="$old_ifs"
    fi

    if [ -n "${MARIADB_APP_USERS:-}" ]; then
        old_ifs="$IFS"
        IFS=','
        # shellcheck disable=SC2086
        for raw_entry in $MARIADB_APP_USERS; do
            IFS="$old_ifs"
            entry="$(printf '%s' "$raw_entry" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
            [ -z "$entry" ] && continue

            case "$entry" in
                *:*:*)
                    db="${entry%%:*}"
                    rest="${entry#*:}"
                    role="${rest%%:*}"
                    pass="${rest#*:}"
                    create_app_user_and_db "$db" "$role" "$pass"
                    ;;
                *)
                    echo "Invalid MARIADB_APP_USERS entry '$entry' (expected db:user:password)." >&2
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
