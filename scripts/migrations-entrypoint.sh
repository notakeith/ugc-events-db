#!/bin/bash
set -e

echo "Creating test database ${POSTGRES_TEST_DB}..."
PGPASSWORD=${POSTGRES_PASSWORD} psql -h ${POSTGRES_HOST} -U ${POSTGRES_USER} -d postgres -c "CREATE DATABASE ${POSTGRES_TEST_DB}" 2>/dev/null || echo "Database already exists"

seqwall staircase \
    --postgres-url "postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@${POSTGRES_HOST}:${POSTGRES_PORT}/${POSTGRES_TEST_DB}?sslmode=disable" \
    --migrations-path migrations \
    --upgrade scripts/ci-up-one.sh \
    --downgrade scripts/ci-down-one.sh

if [ $? -eq 0 ]; then
    echo "Tests passed! Applying migrations to main database"

    if [ -n "$MIGRATION_VERSION" ]; then
        echo "Applying migrations up to version: $MIGRATION_VERSION"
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
else
    echo "Tests failed! Aborting"
    exit 1
fi