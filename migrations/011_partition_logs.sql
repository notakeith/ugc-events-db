--liquibase formatted sql
--changeset notakeith:011-partition-status-logs splitStatements:false

ALTER TABLE event_status_logs RENAME TO event_status_logs_old;

ALTER SEQUENCE event_status_logs_id_seq RENAME TO event_status_logs_old_id_seq;

CREATE TABLE event_status_logs (
    id         SERIAL,
    event_id   INTEGER NOT NULL,
    changed_by INTEGER,
    old_status VARCHAR(255),
    new_status VARCHAR(255) NOT NULL,
    created_at TIMESTAMP DEFAULT NOW() NOT NULL,
    PRIMARY KEY (id, created_at)
) PARTITION BY RANGE (created_at);

CREATE OR REPLACE FUNCTION ensure_status_log_partitions(
    months_back  INTEGER DEFAULT 12,
    months_ahead INTEGER DEFAULT 12
)
RETURNS INTEGER AS $fn$
DECLARE
    m_start   DATE;
    m_end     DATE;
    part_name TEXT;
    created   INTEGER := 0;
    i         INTEGER;
BEGIN
    FOR i IN -months_back .. months_ahead - 1 LOOP
        m_start   := date_trunc('month', CURRENT_DATE)::DATE + (i || ' months')::INTERVAL;
        m_end     := m_start + INTERVAL '1 month';
        part_name := 'event_status_logs_' || to_char(m_start, 'YYYY_MM');

        IF to_regclass('public.' || part_name) IS NULL THEN
            EXECUTE format(
                'CREATE TABLE %I PARTITION OF event_status_logs FOR VALUES FROM (%L) TO (%L)',
                part_name, m_start, m_end
            );
            created := created + 1;
        END IF;
    END LOOP;

    RETURN created;
END;
$fn$ LANGUAGE plpgsql;

COMMENT ON FUNCTION ensure_status_log_partitions(INTEGER, INTEGER) IS
'Idempotently create monthly partitions of event_status_logs around the current date. Call from cron/pg_cron before the window runs out.';

SELECT ensure_status_log_partitions(12, 12);

CREATE TABLE event_status_logs_default PARTITION OF event_status_logs DEFAULT;

ALTER TABLE event_status_logs
    ADD CONSTRAINT fk_event_status_logs_event
    FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE;

ALTER TABLE event_status_logs
    ADD CONSTRAINT fk_event_status_logs_user
    FOREIGN KEY (changed_by) REFERENCES users(id) ON DELETE SET NULL;

CREATE INDEX idx_event_status_logs_partitioned_event_date
ON event_status_logs(event_id, created_at DESC);

INSERT INTO event_status_logs (id, event_id, changed_by, old_status, new_status, created_at)
SELECT id, event_id, changed_by, old_status, new_status, created_at
FROM event_status_logs_old;

SELECT setval(
    pg_get_serial_sequence('event_status_logs', 'id'),
    COALESCE((SELECT MAX(id) FROM event_status_logs), 0) + 1,
    false
);

ANALYZE event_status_logs;

COMMENT ON TABLE event_status_logs IS 'Partitioned by month for time-series inserts and range scans. Partition window is maintained by ensure_status_log_partitions().';

CREATE OR REPLACE VIEW v_status_log_partition_stats AS
SELECT
    c.relname                                   AS partition_name,
    pg_size_pretty(pg_relation_size(c.oid))     AS size,
    pg_relation_size(c.oid)                     AS size_bytes,
    COALESCE(s.n_live_tup, 0)                   AS approx_rows
FROM pg_inherits i
JOIN pg_class c   ON c.oid = i.inhrelid
LEFT JOIN pg_stat_user_tables s ON s.relid = c.oid
WHERE i.inhparent = 'event_status_logs'::regclass
ORDER BY c.relname;

--rollback DROP VIEW IF EXISTS v_status_log_partition_stats;
--rollback DROP TABLE IF EXISTS event_status_logs CASCADE;
--rollback DROP FUNCTION IF EXISTS ensure_status_log_partitions(INTEGER, INTEGER);
--rollback ALTER TABLE event_status_logs_old RENAME TO event_status_logs;
--rollback ALTER SEQUENCE event_status_logs_old_id_seq RENAME TO event_status_logs_id_seq;
