#!/bin/bash
set -e

echo "Patroni post_init: Running init scripts..."

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres <<-EOSQL
    SELECT 'CREATE DATABASE ugc_platform' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'ugc_platform')\gexec
EOSQL

echo "Databases created"

for script in /docker-entrypoint-initdb.d/*; do
    if [ -f "$script" ]; then
        echo "Running: $script"
        if [[ "$script" == *.sql ]]; then
            psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname ugc_platform -f "$script"
        elif [[ "$script" == *.sh ]]; then
            bash "$script"
        fi
    fi
done

echo "Patroni post_init: Init scripts completed."