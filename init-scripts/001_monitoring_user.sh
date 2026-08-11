#!/bin/bash
set -e

: "${MONITOR_USER:?MONITOR_USER must be set}"
: "${MONITOR_PASSWORD:?MONITOR_PASSWORD must be set}"

psql -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}" --dbname postgres <<-EOSQL
    DO \$\$
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${MONITOR_USER}') THEN
            CREATE ROLE ${MONITOR_USER} LOGIN PASSWORD '${MONITOR_PASSWORD}';
        ELSE
            ALTER ROLE ${MONITOR_USER} WITH LOGIN PASSWORD '${MONITOR_PASSWORD}';
        END IF;
    END
    \$\$;
    GRANT pg_monitor TO ${MONITOR_USER};
EOSQL

echo "Monitoring role ${MONITOR_USER} is present"
