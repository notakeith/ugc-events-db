#!/usr/bin/env bash

set -euo pipefail

MODE="${1:-collect}"
OUTPUT_DIR="${2:-profiling/run}"
DB="${POSTGRES_DB:-ugc_platform}"
DBUSER="${POSTGRES_USER:-postgres}"

find_primary() {
    local c
    for c in patroni1 patroni2; do
        if docker ps --format '{{.Names}}' | grep -qx "$c"; then
            local in_recovery
            in_recovery=$(docker exec "$c" psql -U "$DBUSER" -d "$DB" -tAc \
                "SELECT pg_is_in_recovery()" 2>/dev/null | tr -d '[:space:]' || true)
            if [ "$in_recovery" = "f" ]; then
                echo "$c"
                return 0
            fi
        fi
    done
    return 1
}

PG_CONTAINER=$(find_primary) || {
    echo "ERROR: no Patroni node is currently primary" >&2
    exit 1
}
echo "Primary node: $PG_CONTAINER"

psql_run() {
    docker exec -i "$PG_CONTAINER" psql -U "$DBUSER" -d "$DB" "$@"
}

if [ "$MODE" = "reset" ]; then
    psql_run -c "SELECT pg_stat_statements_reset();" >/dev/null
    psql_run -c "SELECT pg_stat_reset();" >/dev/null
    echo "pg_stat_statements and cumulative table/index statistics reset."
    echo "Run the load test now; collect immediately afterwards."
    exit 0
fi

mkdir -p "$OUTPUT_DIR/explain"

echo "Capturing environment..."
{
    echo "collected_at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "primary_node: $PG_CONTAINER"
    echo "host_cpus: $(getconf _NPROCESSORS_ONLN 2>/dev/null || echo unknown)"
    echo "seed_count: ${SEED_COUNT:-unset}"
    echo
    echo "--- postgres settings ---"
    psql_run -tAc "
        SELECT name || ' = ' || setting || COALESCE(' ' || unit, '')
        FROM pg_settings
        WHERE name IN (
            'shared_buffers','work_mem','maintenance_work_mem',
            'effective_cache_size','max_connections','random_page_cost',
            'max_parallel_workers_per_gather','checkpoint_timeout',
            'max_wal_size','autovacuum','server_version'
        )
        ORDER BY name;"
    echo
    echo "--- dataset size vs cache ---"
    psql_run -tAc "
        SELECT 'database_size = ' || pg_size_pretty(pg_database_size(current_database()));"
    psql_run -tAc "
        SELECT 'fits_in_shared_buffers = ' ||
               (pg_database_size(current_database()) <
                (SELECT setting::BIGINT * 8192 FROM pg_settings WHERE name='shared_buffers'))::TEXT;"
} > "$OUTPUT_DIR/environment.txt" 2>&1

FITS=$(psql_run -tAc "
    SELECT (pg_database_size(current_database()) <
            (SELECT setting::BIGINT * 8192 FROM pg_settings WHERE name='shared_buffers'))::TEXT;" \
    | tr -d '[:space:]')
if [ "$FITS" = "true" ]; then
    echo
    echo "WARNING: the entire database fits inside shared_buffers."
    echo "         I/O-targeting optimizations cannot show an effect at this"
    echo "         scale. Raise SEED_COUNT or lower shared_buffers before"
    echo "         drawing any conclusion about indexes or partitioning."
    echo
    echo "WARNING: dataset fits entirely in shared_buffers" >> "$OUTPUT_DIR/environment.txt"
fi

explain_query() {
    local name=$1
    local sql=$2
    local wrap_in_transaction=${3:-no}
    echo "  EXPLAIN: $name"

    local body="EXPLAIN (ANALYZE, BUFFERS, VERBOSE, FORMAT TEXT)
$sql"

    if [ "$wrap_in_transaction" = "yes" ]; then
        body="BEGIN;
$body
ROLLBACK;"
    fi

    printf '%s\n' "$body" | psql_run -X > "$OUTPUT_DIR/explain/${name}.txt" 2>&1 || true
}

EVENT_ID=$(psql_run -tAc "SELECT id FROM events ORDER BY random() LIMIT 1;" | tr -d '[:space:]')
USER_ID=$(psql_run -tAc "SELECT id FROM users ORDER BY random() LIMIT 1;" | tr -d '[:space:]')
[[ "$EVENT_ID" =~ ^[0-9]+$ ]] || EVENT_ID=1
[[ "$USER_ID" =~ ^[0-9]+$ ]] || USER_ID=1
echo "Sampling event_id=$EVENT_ID user_id=$USER_ID"

echo "Collecting EXPLAIN output..."

explain_query "oltp_event_details" "
SELECT
    e.id, e.title, e.description, e.start_time, e.end_time, e.status,
    e.max_attendees, e.average_rating,
    u.full_name, u.email,
    vh.name, vh.capacity,
    v.name, v.address,
    c.name, c.country_code,
    ec.name,
    (SELECT COUNT(*) FROM event_participants ep WHERE ep.event_id = e.id),
    (SELECT COUNT(*) FROM tickets t WHERE t.event_id = e.id)
FROM events e
JOIN users u             ON e.author_id   = u.id
JOIN venue_halls vh      ON e.hall_id     = vh.id
JOIN venues v            ON vh.venue_id   = v.id
JOIN cities c            ON v.city_id     = c.id
JOIN event_categories ec ON e.category_id = ec.id
WHERE e.id = $EVENT_ID;
"

explain_query "oltp_insert_ticket" "
INSERT INTO tickets (event_id, user_id, ticket_code, status, created_at)
VALUES ($EVENT_ID, $USER_ID, 'PROFILE_' || substr(md5(random()::text), 1, 8), 'issued', NOW());
" yes

explain_query "oltp_update_event_status" "
UPDATE events SET status = 'published' WHERE id = $EVENT_ID;
" yes

explain_query "olap_revenue_by_category" "
SELECT
    ec.name,
    COUNT(DISTINCT e.id),
    COUNT(t.id),
    SUM(bi.actual_amount),
    AVG(bi.actual_amount),
    MAX(bi.actual_amount),
    MIN(bi.actual_amount)
FROM event_categories ec
LEFT JOIN events e
       ON ec.id = e.category_id
      AND e.created_at >= NOW() - INTERVAL '90 days'
LEFT JOIN tickets t       ON e.id = t.event_id
LEFT JOIN budget_items bi ON e.id = bi.event_id
GROUP BY ec.id, ec.name
ORDER BY 3 DESC;
"

explain_query "olap_revenue_by_category_mv" "
SELECT category_name, total_events, total_tickets_sold, total_actual_spent
FROM mv_category_revenue_stats
ORDER BY total_tickets_sold DESC;
"

explain_query "olap_venue_utilization" "
WITH venue_stats AS (
    SELECT
        v.id, v.name AS venue_name, c.name AS city_name,
        COUNT(e.id) AS events_count,
        SUM(vh.capacity) AS total_capacity,
        COUNT(t.id) AS total_tickets
    FROM venues v
    JOIN cities c ON v.city_id = c.id
    LEFT JOIN venue_halls vh ON v.id = vh.venue_id
    LEFT JOIN events e
           ON vh.id = e.hall_id
          AND e.start_time >= NOW() - INTERVAL '30 days'
    LEFT JOIN tickets t ON e.id = t.event_id
    GROUP BY v.id, v.name, c.name
)
SELECT venue_name, city_name, events_count, total_tickets, total_capacity,
       RANK() OVER (ORDER BY events_count DESC),
       ROW_NUMBER() OVER (PARTITION BY city_name ORDER BY events_count DESC)
FROM venue_stats
ORDER BY events_count DESC;
"

explain_query "olap_venue_utilization_mv" "
SELECT venue_name, city_name, total_events, total_tickets_sold, total_capacity
FROM mv_venue_utilization_stats
ORDER BY total_events DESC;
"

explain_query "log_insert_status_change" "
INSERT INTO event_status_logs (event_id, changed_by, old_status, new_status, created_at)
VALUES ($EVENT_ID, $USER_ID, 'draft', 'published', NOW());
" yes

explain_query "log_read_recent_by_event" "
SELECT id, new_status, created_at
FROM event_status_logs
WHERE event_id = $EVENT_ID
  AND created_at >= NOW() - INTERVAL '7 days'
ORDER BY created_at DESC
LIMIT 50;
"

echo "Collecting statistics..."

psql_run -c "\COPY (
    SELECT query, calls, mean_exec_time, total_exec_time, rows,
           shared_blks_hit, shared_blks_read, shared_blks_dirtied
    FROM pg_stat_statements
    WHERE query NOT ILIKE '%pg_stat_statements%'
      AND query NOT ILIKE '%generate_series%'
      AND query NOT ILIKE 'DO %'
      AND query NOT ILIKE '%information_schema%'
    ORDER BY total_exec_time DESC
    LIMIT 50
) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/pg_stat_statements.csv"

psql_run -c "\COPY (
    SELECT schemaname, tablename,
           pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename)) AS total_size,
           pg_total_relation_size(schemaname||'.'||tablename) AS total_bytes,
           pg_relation_size(schemaname||'.'||tablename) AS heap_bytes,
           pg_indexes_size(schemaname||'.'||tablename) AS index_bytes
    FROM pg_tables WHERE schemaname = 'public'
    ORDER BY pg_total_relation_size(schemaname||'.'||tablename) DESC
) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/table_sizes.csv"

psql_run -c "\COPY (
    SELECT schemaname, relname AS tablename, indexrelname AS indexname,
           idx_scan, idx_tup_read, idx_tup_fetch,
           pg_relation_size(indexrelid) AS index_bytes,
           pg_size_pretty(pg_relation_size(indexrelid)) AS index_size
    FROM pg_stat_user_indexes
    ORDER BY idx_scan DESC
) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/index_usage.csv"

psql_run -c "\COPY (
    SELECT relname, n_live_tup
    FROM pg_stat_user_tables
    ORDER BY n_live_tup DESC
) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/row_counts.csv"

psql_run -c "\COPY (
    SELECT * FROM v_status_log_partition_stats
) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/partition_stats.csv" 2>/dev/null || \
    echo "partition view not present (pre-011 schema)" > "$OUTPUT_DIR/partition_stats.csv"

psql_run -c "\COPY (
    SELECT relname, seq_scan, seq_tup_read, idx_scan, idx_tup_fetch,
           n_tup_ins, n_tup_upd, n_tup_del
    FROM pg_stat_user_tables
    ORDER BY seq_tup_read DESC
) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/scan_stats.csv"

psql_run -c "\COPY (
    SELECT view_name, started_at, duration_ms, used_concurrently, row_count
    FROM mv_refresh_log ORDER BY started_at DESC LIMIT 20
) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/mv_refresh_cost.csv" 2>/dev/null || \
    echo "mv_refresh_log not present (pre-013 schema)" > "$OUTPUT_DIR/mv_refresh_cost.csv"

DEFAULT_ROWS=$(psql_run -tAc "
    SELECT COALESCE(n_live_tup, 0) FROM pg_stat_user_tables
    WHERE relname = 'event_status_logs_default';" 2>/dev/null | tr -d '[:space:]' || echo 0)
if [ "${DEFAULT_ROWS:-0}" != "0" ] && [ -n "${DEFAULT_ROWS:-}" ]; then
    echo "WARNING: $DEFAULT_ROWS rows landed in event_status_logs_default."
    echo "         Partition pruning is not effective; extend the window with"
    echo "         SELECT ensure_status_log_partitions();"
fi

echo
echo "Snapshot written to $OUTPUT_DIR/"
ls -1 "$OUTPUT_DIR" "$OUTPUT_DIR/explain"
