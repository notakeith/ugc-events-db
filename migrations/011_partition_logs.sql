--liquibase formatted sql
--changeset notakeith:011-partition-status-logs

ALTER TABLE event_status_logs RENAME TO event_status_logs_old;

CREATE TABLE event_status_logs (
    id SERIAL,
    event_id INTEGER NOT NULL,
    changed_by INTEGER NOT NULL,
    old_status VARCHAR(255),
    new_status VARCHAR(255) NOT NULL,
    created_at TIMESTAMP DEFAULT NOW() NOT NULL
) PARTITION BY RANGE (created_at);

CREATE TABLE event_status_logs_2024_01 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-01-01') TO ('2024-02-01');

CREATE TABLE event_status_logs_2024_02 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-02-01') TO ('2024-03-01');

CREATE TABLE event_status_logs_2024_03 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-03-01') TO ('2024-04-01');

CREATE TABLE event_status_logs_2024_04 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-04-01') TO ('2024-05-01');

CREATE TABLE event_status_logs_2024_05 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-05-01') TO ('2024-06-01');

CREATE TABLE event_status_logs_2024_06 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-06-01') TO ('2024-07-01');

CREATE TABLE event_status_logs_2024_07 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-07-01') TO ('2024-08-01');

CREATE TABLE event_status_logs_2024_08 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-08-01') TO ('2024-09-01');

CREATE TABLE event_status_logs_2024_09 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-09-01') TO ('2024-10-01');

CREATE TABLE event_status_logs_2024_10 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-10-01') TO ('2024-11-01');

CREATE TABLE event_status_logs_2024_11 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-11-01') TO ('2024-12-01');

CREATE TABLE event_status_logs_2024_12 PARTITION OF event_status_logs
    FOR VALUES FROM ('2024-12-01') TO ('2025-01-01');

CREATE TABLE event_status_logs_2025_01 PARTITION OF event_status_logs
    FOR VALUES FROM ('2025-01-01') TO ('2025-02-01');

CREATE TABLE event_status_logs_2025_02 PARTITION OF event_status_logs
    FOR VALUES FROM ('2025-02-01') TO ('2025-03-01');

CREATE TABLE event_status_logs_2025_03 PARTITION OF event_status_logs
    FOR VALUES FROM ('2025-03-01') TO ('2025-04-01');

CREATE TABLE event_status_logs_2025_04 PARTITION OF event_status_logs
    FOR VALUES FROM ('2025-04-01') TO ('2025-05-01');

CREATE TABLE event_status_logs_2025_05 PARTITION OF event_status_logs
    FOR VALUES FROM ('2025-05-01') TO ('2025-06-01');

CREATE TABLE event_status_logs_2025_06 PARTITION OF event_status_logs
    FOR VALUES FROM ('2025-06-01') TO ('2025-07-01');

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

SELECT setval('event_status_logs_id_seq', (SELECT MAX(id) FROM event_status_logs));

ANALYZE event_status_logs;

COMMENT ON TABLE event_status_logs IS 'Partitioned by month for efficient time-series queries and inserts';

--rollback DROP TABLE IF EXISTS event_status_logs CASCADE;
--rollback ALTER TABLE event_status_logs_old RENAME TO event_status_logs;