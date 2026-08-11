#!/bin/bash
set -e

PGUSER_NAME="${POSTGRES_USER:-${PATRONI_SUPERUSER_USERNAME:-postgres}}"
APP_DB="${POSTGRES_DB:-ugc_platform}"

export PGUSER="$PGUSER_NAME"

echo "Patroni post_init: creating ${APP_DB} as ${PGUSER_NAME}"

psql -v ON_ERROR_STOP=1 --username "$PGUSER_NAME" --dbname postgres <<-EOSQL
    SELECT 'CREATE DATABASE ${APP_DB}'
    WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '${APP_DB}')\gexec
EOSQL

echo "Databases created"

for script in $(ls /docker-entrypoint-initdb.d/* 2>/dev/null | sort); do
    [ -f "$script" ] || continue
    echo "Running: $script"
    case "$script" in
        *.sql) psql -v ON_ERROR_STOP=1 --username "$PGUSER_NAME" --dbname "$APP_DB" -f "$script" ;;
        *.sh)  bash "$script" ;;
        *)     echo "  skipped (unrecognised type)" ;;
    esac
done

echo "Patroni post_init: init scripts completed."
