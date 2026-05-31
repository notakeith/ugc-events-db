--liquibase formatted sql
--changeset notakeith:010-add-indexes

CREATE INDEX idx_events_start_time ON events(start_time);
CREATE INDEX idx_events_created_at ON events(created_at);

CREATE INDEX idx_events_hall_category ON events(hall_id, category_id) 
WHERE status != 'cancelled';

CREATE INDEX idx_tickets_event_id ON tickets(event_id);
CREATE INDEX idx_tickets_user_event ON tickets(user_id, event_id);

CREATE INDEX idx_event_status_logs_event_date 
ON event_status_logs(event_id, created_at DESC);

CREATE INDEX idx_budget_items_event_id ON budget_items(event_id);

CREATE INDEX idx_reviews_event_id ON reviews(event_id);
CREATE INDEX idx_reviews_created_at ON reviews(created_at);

CREATE INDEX idx_event_participants_event_user 
ON event_participants(event_id, user_id);

CREATE INDEX idx_event_participants_user ON event_participants(user_id);

CREATE INDEX idx_venue_halls_venue_id ON venue_halls(venue_id);

CREATE INDEX idx_venues_city_id ON venues(city_id);

CREATE INDEX idx_events_active 
ON events(start_time, hall_id) 
WHERE status IN ('published', 'draft');

COMMENT ON INDEX idx_events_start_time IS 'Optimize date range queries';
COMMENT ON INDEX idx_tickets_event_id IS 'Optimize event-ticket JOINs';
COMMENT ON INDEX idx_event_status_logs_event_date IS 'Optimize log queries by event and time';

ANALYZE events;
ANALYZE tickets;
ANALYZE event_status_logs;
ANALYZE budget_items;
ANALYZE reviews;
ANALYZE event_participants;

--rollback DROP INDEX IF EXISTS idx_events_active;
--rollback DROP INDEX IF EXISTS idx_venues_city_id;
--rollback DROP INDEX IF EXISTS idx_venue_halls_venue_id;
--rollback DROP INDEX IF EXISTS idx_event_participants_user;
--rollback DROP INDEX IF EXISTS idx_event_participants_event_user;
--rollback DROP INDEX IF EXISTS idx_reviews_created_at;
--rollback DROP INDEX IF EXISTS idx_reviews_event_id;
--rollback DROP INDEX IF EXISTS idx_budget_items_event_id;
--rollback DROP INDEX IF EXISTS idx_event_status_logs_event_date;
--rollback DROP INDEX IF EXISTS idx_tickets_user_event;
--rollback DROP INDEX IF EXISTS idx_tickets_event_id;
--rollback DROP INDEX IF EXISTS idx_events_hall_category;
--rollback DROP INDEX IF EXISTS idx_events_created_at;
--rollback DROP INDEX IF EXISTS idx_events_start_time;