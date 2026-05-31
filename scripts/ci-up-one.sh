#!/bin/bash
set -e

liquibase \
    --url="jdbc:postgresql://${POSTGRES_HOST}:${POSTGRES_PORT}/${POSTGRES_TEST_DB}" \
    --username="${POSTGRES_USER}" \
    --password="${POSTGRES_PASSWORD}" \
    --changelog-file=master.yaml \
    update-count 1