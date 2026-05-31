#!/bin/bash
set -e

cat <<EOF > /docker-entrypoint-initdb.d/002_monitor.sql
CREATE USER ${MONITOR_USER} WITH PASSWORD '${MONITOR_PASSWORD}';
GRANT pg_monitor TO ${MONITOR_USER};
EOF