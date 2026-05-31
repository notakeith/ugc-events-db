#!/bin/bash
set -e

echo "Rolling back last migration"

liquibase \
    --url="jdbc:postgresql://${POSTGRES_HOST}:${POSTGRES_PORT}/${POSTGRES_TEST_DB}" \
    --username="${POSTGRES_USER}" \
    --password="${POSTGRES_PASSWORD}" \
    --changelog-file=master.yaml \
    rollback-count 1