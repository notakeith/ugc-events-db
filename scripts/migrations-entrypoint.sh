#!/bin/bash
set -euo pipefail

echo "Creating test database ${POSTGRES_TEST_DB}..."
PGPASSWORD=${POSTGRES_PASSWORD} psql \
    -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d postgres \
    -tAc "SELECT 1 FROM pg_database WHERE datname = '${POSTGRES_TEST_DB}'" \
    | grep -q 1 \
    || PGPASSWORD=${POSTGRES_PASSWORD} psql \
        -h "${POSTGRES_HOST}" -p "${POSTGRES_PORT}" -U "${POSTGRES_USER}" -d postgres \
        -v ON_ERROR_STOP=1 -c "CREATE DATABASE ${POSTGRES_TEST_DB}"

if [ "${RUN_STAIRCASE:-false}" = "true" ]; then
    echo "Running migration staircase on ${POSTGRES_TEST_DB}..."
    seqwall staircase \
        --postgres-url "postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@${POSTGRES_HOST}:${POSTGRES_PORT}/${POSTGRES_TEST_DB}?sslmode=disable" \
        --migrations-path migrations \
        --upgrade scripts/ci-up-one.sh \
        --downgrade scripts/ci-down-one.sh

    echo "Migration staircase passed - applying to the main database"
else
    echo "Skipping migration staircase (set RUN_STAIRCASE=true to enable)"
fi

if [ -n "${MIGRATION_VERSION:-}" ]; then
    echo "Applying migrations up to changeset count: $MIGRATION_VERSION"
    liquibase \
        --url="${LIQUIBASE_COMMAND_URL}" \
        --username="${POSTGRES_USER}" \
        --password="${POSTGRES_PASSWORD}" \
        --changelog-file=master.yaml \
        update-count "$MIGRATION_VERSION"
else
    echo "Applying all migrations"
    liquibase \
        --url="${LIQUIBASE_COMMAND_URL}" \
        --username="${POSTGRES_USER}" \
        --password="${POSTGRES_PASSWORD}" \
        --changelog-file=master.yaml \
        update
fi

echo "Migrations completed"