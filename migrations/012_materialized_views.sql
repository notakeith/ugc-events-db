--liquibase formatted sql
--changeset notakeith:012-materialized-views  splitStatements:false

CREATE MATERIALIZED VIEW mv_category_revenue_stats AS
SELECT 
    ec.id as category_id,
    ec.name as category_name,
    COUNT(DISTINCT e.id) as total_events,
    COUNT(DISTINCT t.id) as total_tickets_sold,
    COALESCE(SUM(bi.actual_amount), 0) as total_actual_spent,
    COALESCE(SUM(bi.planned_amount), 0) as total_planned_budget,
    COALESCE(AVG(bi.actual_amount), 0) as avg_budget_per_event,
    COALESCE(MAX(bi.actual_amount), 0) as max_budget,
    COALESCE(MIN(bi.actual_amount), 0) as min_budget,
    COUNT(DISTINCT CASE WHEN e.status = 'completed' THEN e.id END) as completed_events,
    COUNT(DISTINCT CASE WHEN e.status = 'published' THEN e.id END) as published_events,
    MAX(e.created_at) as last_event_created_at,
    NOW() as refreshed_at
FROM event_categories ec
LEFT JOIN events e ON ec.id = e.category_id
LEFT JOIN tickets t ON e.id = t.event_id
LEFT JOIN budget_items bi ON e.id = bi.event_id
GROUP BY ec.id, ec.name;

CREATE UNIQUE INDEX idx_mv_category_revenue_stats_category_id 
ON mv_category_revenue_stats(category_id);

CREATE INDEX idx_mv_category_revenue_stats_tickets 
ON mv_category_revenue_stats(total_tickets_sold DESC);

COMMENT ON MATERIALIZED VIEW mv_category_revenue_stats IS 
'Pre-aggregated statistics for category revenue analysis. Refresh periodically.';

CREATE MATERIALIZED VIEW mv_venue_utilization_stats AS
WITH venue_events AS (
    SELECT 
        v.id as venue_id,
        v.name as venue_name,
        c.id as city_id,
        c.name as city_name,
        vh.id as hall_id,
        vh.name as hall_name,
        vh.capacity as hall_capacity,
        e.id as event_id,
        e.start_time,
        e.status,
        COUNT(t.id) as tickets_sold
    FROM venues v
    JOIN cities c ON v.city_id = c.id
    LEFT JOIN venue_halls vh ON v.id = vh.venue_id
    LEFT JOIN events e ON vh.id = e.hall_id
    LEFT JOIN tickets t ON e.id = t.event_id
    GROUP BY v.id, v.name, c.id, c.name, vh.id, vh.name, vh.capacity, e.id, e.start_time, e.status
)
SELECT 
    venue_id,
    venue_name,
    city_id,
    city_name,
    COUNT(DISTINCT hall_id) as total_halls,
    SUM(hall_capacity) as total_capacity,
    COUNT(DISTINCT event_id) as total_events,
    COUNT(DISTINCT CASE WHEN start_time >= NOW() - INTERVAL '30 days' THEN event_id END) as events_last_30d,
    COUNT(DISTINCT CASE WHEN start_time >= NOW() - INTERVAL '90 days' THEN event_id END) as events_last_90d,
    SUM(tickets_sold) as total_tickets_sold,
    CASE 
        WHEN SUM(hall_capacity) > 0 
        THEN ROUND((SUM(tickets_sold)::numeric / SUM(hall_capacity)) * 100, 2)
        ELSE 0 
    END as overall_utilization_pct,
    MAX(start_time) as last_event_date,
    NOW() as refreshed_at
FROM venue_events
GROUP BY venue_id, venue_name, city_id, city_name;

CREATE UNIQUE INDEX idx_mv_venue_utilization_stats_venue_id 
ON mv_venue_utilization_stats(venue_id);

CREATE INDEX idx_mv_venue_utilization_stats_city 
ON mv_venue_utilization_stats(city_id);

CREATE INDEX idx_mv_venue_utilization_stats_events 
ON mv_venue_utilization_stats(total_events DESC);

COMMENT ON MATERIALIZED VIEW mv_venue_utilization_stats IS 
'Pre-aggregated venue utilization statistics. Refresh hourly or daily.';

CREATE OR REPLACE FUNCTION refresh_analytics_views()
RETURNS void AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_category_revenue_stats;
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_venue_utilization_stats;
    
    RAISE NOTICE 'Analytics materialized views refreshed at %', NOW();
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION refresh_analytics_views() IS 
'Refresh all analytics materialized views. Call this periodically (e.g., via cron or pg_cron)';

REFRESH MATERIALIZED VIEW mv_category_revenue_stats;
REFRESH MATERIALIZED VIEW mv_venue_utilization_stats;

--rollback DROP FUNCTION IF EXISTS refresh_analytics_views();
--rollback DROP MATERIALIZED VIEW IF EXISTS mv_venue_utilization_stats;
--rollback DROP MATERIALIZED VIEW IF EXISTS mv_category_revenue_stats;