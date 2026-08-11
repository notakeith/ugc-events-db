--liquibase formatted sql
--changeset notakeith:013-mv-refresh-instrumentation splitStatements:false

CREATE TABLE mv_refresh_log (
    id           SERIAL PRIMARY KEY,
    view_name    TEXT        NOT NULL,
    started_at   TIMESTAMPTZ NOT NULL,
    finished_at  TIMESTAMPTZ NOT NULL,
    duration_ms  NUMERIC     NOT NULL,
    used_concurrently BOOLEAN NOT NULL,
    row_count    BIGINT
);

CREATE INDEX idx_mv_refresh_log_view_time ON mv_refresh_log(view_name, started_at DESC);

COMMENT ON TABLE mv_refresh_log IS 'One row per materialized view refresh. Source of the refresh-cost column in profiling/README.md.';

CREATE OR REPLACE FUNCTION refresh_analytics_views(use_concurrently BOOLEAN)
RETURNS TABLE (view_name TEXT, duration_ms NUMERIC, row_count BIGINT) AS $fn$
DECLARE
    v_name  TEXT;
    v_start TIMESTAMPTZ;
    v_end   TIMESTAMPTZ;
    v_rows  BIGINT;
BEGIN
    FOREACH v_name IN ARRAY ARRAY['mv_category_revenue_stats', 'mv_venue_utilization_stats'] LOOP
        v_start := clock_timestamp();

        IF use_concurrently THEN
            EXECUTE format('REFRESH MATERIALIZED VIEW CONCURRENTLY %I', v_name);
        ELSE
            EXECUTE format('REFRESH MATERIALIZED VIEW %I', v_name);
        END IF;

        v_end := clock_timestamp();
        EXECUTE format('SELECT COUNT(*) FROM %I', v_name) INTO v_rows;

        INSERT INTO mv_refresh_log (view_name, started_at, finished_at, duration_ms, used_concurrently, row_count)
        VALUES (v_name, v_start, v_end,
                EXTRACT(EPOCH FROM (v_end - v_start)) * 1000, use_concurrently, v_rows);

        view_name   := v_name;
        duration_ms := EXTRACT(EPOCH FROM (v_end - v_start)) * 1000;
        row_count   := v_rows;
        RETURN NEXT;
    END LOOP;
END;
$fn$ LANGUAGE plpgsql;

COMMENT ON FUNCTION refresh_analytics_views(BOOLEAN) IS
'Refresh analytics materialized views and record the cost in mv_refresh_log. Returns per-view duration.';

--rollback DROP FUNCTION IF EXISTS refresh_analytics_views(BOOLEAN);
--rollback DROP TABLE IF EXISTS mv_refresh_log;