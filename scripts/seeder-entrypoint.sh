#!/bin/bash
set -euo pipefail

if [ "${APP_ENV:-dev}" = "prod" ]; then
    echo "APP_ENV=prod - skipping seed"
    exit 0
fi

: "${POSTGRES_HOST:?}" "${POSTGRES_PORT:?}" "${POSTGRES_USER:?}" "${POSTGRES_DB:?}"
: "${SEED_COUNT:?SEED_COUNT must be set}"

if ! [[ "$SEED_COUNT" =~ ^[0-9]+$ ]] || [ "$SEED_COUNT" -lt 1 ]; then
    echo "SEED_COUNT must be a positive integer, got '${SEED_COUNT}'" >&2
    exit 1
fi

export PGPASSWORD="${POSTGRES_PASSWORD}"

psql_db() {
    psql -v ON_ERROR_STOP=1 \
        -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" \
        -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" "$@"
}

echo "Waiting for PostgreSQL via HAProxy..."
waited=0
until psql_db -c "SELECT 1" >/dev/null 2>&1; do
    sleep 2
    waited=$((waited + 2))
    if [ "$waited" -gt 300 ]; then
        echo "PostgreSQL did not become reachable within 5 minutes" >&2
        exit 1
    fi
done

export PGOPTIONS="-c seed.count=${SEED_COUNT}"

MAX_VERSION="${MIGRATION_VERSION:-}"
echo "SEED_COUNT=${SEED_COUNT}  MIGRATION_VERSION=${MAX_VERSION:-all}"

for seed in /seeds/*.sql; do
    [ -f "$seed" ] || continue
    filename=$(basename "$seed")
    version=${filename:0:3}

    if [ -n "$MAX_VERSION" ] && [ "$((10#$version))" -gt "$((10#$MAX_VERSION))" ]; then
        echo "skip  $filename (beyond migration level $MAX_VERSION)"
        continue
    fi

    echo "run   $filename"
    psql_db -f "$seed"
done

ROWS=$(psql_db -tAc "SELECT COUNT(*) FROM events")
if [ "$ROWS" -eq 0 ]; then
    echo "Seeding finished but events is empty - aborting" >&2
    exit 1
fi

echo "Seeding complete: ${ROWS} events"
