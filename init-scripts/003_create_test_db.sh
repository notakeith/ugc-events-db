#!/bin/bash
set -e

TEST_DB="${POSTGRES_TEST_DB:-test_db}"

psql -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}" --dbname postgres <<-EOSQL
    SELECT 'CREATE DATABASE ${TEST_DB}'
    WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '${TEST_DB}')\gexec
EOSQL

echo "Test database '${TEST_DB}' created or already exists"
