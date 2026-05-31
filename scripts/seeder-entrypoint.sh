#!/bin/bash
set -e

if [ "${APP_ENV}" = "prod" ]; then
    exit 0
fi

echo "Waiting for PostgreSQL to be ready via HAProxy..."
until PGPASSWORD=${POSTGRES_PASSWORD} psql -h ${POSTGRES_HOST} -p ${POSTGRES_PORT} -U ${POSTGRES_USER} -d ${POSTGRES_DB} -c "SELECT 1" > /dev/null 2>&1; do
    echo "HAProxy not ready yet, waiting..."
    sleep 2
done

export PGOPTIONS="-c seed.count=${SEED_COUNT}"

echo "SEED_COUNT=${SEED_COUNT}"

echo "Database is ready, starting seeding..."

for seed in /seeds/*.sql; do
    if [ -f "$seed" ]; then
        filename=$(basename "$seed")
        version=${filename:0:3}

        if [ -n "$MIGRATION_VERSION" ] && [[ "$version" > "$MIGRATION_VERSION" ]]; then
            continue
        fi

        PGPASSWORD=${POSTGRES_PASSWORD} psql \
            -h ${POSTGRES_HOST} \
            -p ${POSTGRES_PORT} \
            -U ${POSTGRES_USER} \
            -d ${POSTGRES_DB} \
            -v seed_count=${SEED_COUNT} \
            -f "$seed"
    fi
done