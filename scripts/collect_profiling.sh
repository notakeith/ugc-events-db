#!/bin/bash

OUTPUT_DIR=${1:-"profiling/1"}
mkdir -p "$OUTPUT_DIR/explain"

echo "=== Collecting profiling data to $OUTPUT_DIR ==="

PG_CONTAINER=$(docker ps -qf "name=patroni1" | head -1)

if [ -z "$PG_CONTAINER" ]; then
    echo "ERROR: Patroni container not found!"
    exit 1
fi

echo "Using container: $PG_CONTAINER"

explain_query() {
    local query_name=$1
    local query=$2
    echo "Collecting EXPLAIN for: $query_name"
    
    local temp_file="/tmp/explain_${query_name}.sql"
    echo "EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)" > "$temp_file"
    echo "$query" >> "$temp_file"
    
    docker cp "$temp_file" "$PG_CONTAINER:/tmp/query.sql"
    docker exec "$PG_CONTAINER" psql -U postgres -d ugc_platform -f /tmp/query.sql > "$OUTPUT_DIR/explain/${query_name}.txt" 2>&1
    
    rm -f "$temp_file"
    
    if [ -s "$OUTPUT_DIR/explain/${query_name}.txt" ]; then
        echo "  Saved ($(wc -l < "$OUTPUT_DIR/explain/${query_name}.txt" | tr -d ' ') lines)"
    else
        echo "  Failed"
    fi
}

echo "Collecting EXPLAIN outputs..."

MASTER_CONTAINER=$(docker exec "$PG_CONTAINER" patronictl list -f json 2>/dev/null | grep -o '"Member":"patroni[^"]*"' | head -1 | cut -d'"' -f4)
if [ -n "$MASTER_CONTAINER" ]; then
    MASTER_CONTAINER=$(docker ps -qf "name=$MASTER_CONTAINER")
fi
if [ -n "$MASTER_CONTAINER" ]; then
    PG_CONTAINER=$MASTER_CONTAINER
    echo "Using master node: $PG_CONTAINER"
fi

EVENT_ID=$(docker exec "$PG_CONTAINER" psql -U postgres -d ugc_platform -t -A -c "SELECT id FROM events LIMIT 1;" 2>/dev/null | tr -d ' ')

if ! [[ "$EVENT_ID" =~ ^[0-9]+$ ]]; then
    echo "WARNING: Could not get event_id, using default 1"
    EVENT_ID=1
fi

echo "Using event_id: $EVENT_ID"

USER_ID=$(docker exec "$PG_CONTAINER" psql -U postgres -d ugc_platform -t -A -c "SELECT id FROM users LIMIT 1;" 2>/dev/null | tr -d ' ')
if ! [[ "$USER_ID" =~ ^[0-9]+$ ]]; then
    USER_ID=1
fi

echo "Using user_id: $USER_ID"

explain_query "oltp_event_details" "
SELECT 
    e.id, e.title, e.description, e.start_time, e.end_time, e.status,
    u.full_name as author_name, u.email as author_email,
    vh.name as hall_name, vh.capacity as hall_capacity,
    v.name as venue_name, v.address as venue_address,
    c.name as city_name, c.country_code,
    ec.name as category_name
FROM events e
JOIN users u ON e.author_id = u.id
JOIN venue_halls vh ON e.hall_id = vh.id
JOIN venues v ON vh.venue_id = v.id
JOIN cities c ON v.city_id = c.id
JOIN event_categories ec ON e.category_id = ec.id
WHERE e.id = $EVENT_ID;
"

explain_query "oltp_insert_ticket" "
INSERT INTO tickets (event_id, user_id, ticket_code, status, created_at)
VALUES ($EVENT_ID, $USER_ID, 'TEST_TICKET', 'issued', NOW());
"

explain_query "oltp_update_event_status" "
UPDATE events SET status = 'published' WHERE id = $EVENT_ID;
"

explain_query "olap_revenue_by_category" "
SELECT 
    ec.name as category_name,
    COUNT(DISTINCT e.id) as total_events,
    COUNT(t.id) as total_tickets_sold,
    SUM(bi.actual_amount) as total_spent,
    AVG(bi.actual_amount) as avg_budget_per_event,
    MAX(bi.actual_amount) as max_budget,
    MIN(bi.actual_amount) as min_budget
FROM event_categories ec
LEFT JOIN events e ON ec.id = e.category_id
LEFT JOIN tickets t ON e.id = t.event_id
LEFT JOIN budget_items bi ON e.id = bi.event_id
WHERE e.created_at BETWEEN '2024-01-01' AND '2024-12-31'
GROUP BY ec.id, ec.name
ORDER BY total_tickets_sold DESC;
"

explain_query "olap_venue_utilization" "
WITH venue_stats AS (
    SELECT 
        v.id, v.name as venue_name, c.name as city_name,
        COUNT(e.id) as events_count,
        SUM(vh.capacity) as total_capacity,
        COUNT(t.id) as total_tickets
    FROM venues v
    JOIN cities c ON v.city_id = c.id
    LEFT JOIN venue_halls vh ON v.id = vh.venue_id
    LEFT JOIN events e ON vh.id = e.hall_id 
        AND e.start_time >= NOW() - INTERVAL '30 days'
    LEFT JOIN tickets t ON e.id = t.event_id
    GROUP BY v.id, v.name, c.name
)
SELECT 
    venue_name, city_name, events_count, total_tickets, total_capacity,
    CASE 
        WHEN total_capacity > 0 
        THEN ROUND((total_tickets::numeric / total_capacity) * 100, 2)
        ELSE 0 
    END as utilization_pct,
    RANK() OVER (ORDER BY events_count DESC) as venue_rank,
    ROW_NUMBER() OVER (PARTITION BY city_name ORDER BY events_count DESC) as city_rank
FROM venue_stats
ORDER BY events_count DESC;
"

explain_query "log_insert_status_change" "
INSERT INTO event_status_logs 
(event_id, changed_by, old_status, new_status, created_at)
VALUES ($EVENT_ID, $USER_ID, 'draft', 'published', NOW());
"

echo "Collecting pg_stat_statements data..."

docker exec "$PG_CONTAINER" psql -U postgres -d ugc_platform -c "\COPY (SELECT query, calls, mean_exec_time, total_exec_time, shared_blks_hit, shared_blks_read FROM pg_stat_statements WHERE query NOT LIKE '%pg_stat_statements%' ORDER BY mean_exec_time DESC LIMIT 50) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/pg_stat_statements.csv" 2>/dev/null

echo "Collecting database statistics..."

docker exec "$PG_CONTAINER" psql -U postgres -d ugc_platform -c "\COPY (SELECT schemaname, tablename, pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename)) AS size, pg_total_relation_size(schemaname||'.'||tablename) AS size_bytes FROM pg_tables WHERE schemaname = 'public' ORDER BY pg_total_relation_size(schemaname||'.'||tablename) DESC) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/table_sizes.csv" 2>/dev/null

docker exec "$PG_CONTAINER" psql -U postgres -d ugc_platform -c "\COPY (SELECT schemaname, relname as tablename, indexrelname as indexname, idx_scan, idx_tup_read, idx_tup_fetch, pg_size_pretty(pg_relation_size(indexrelid)) as index_size FROM pg_stat_user_indexes ORDER BY idx_scan DESC) TO STDOUT WITH CSV HEADER" > "$OUTPUT_DIR/index_usage.csv" 2>/dev/null

echo ""
echo "=== Collection Complete ==="
echo "Results saved to: $OUTPUT_DIR/"
echo ""
echo "Files created:"
ls -la "$OUTPUT_DIR/explain/"
echo ""
ls -la "$OUTPUT_DIR"/*.csv 2>/dev/null