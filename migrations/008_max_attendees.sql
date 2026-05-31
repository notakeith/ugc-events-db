--liquibase formatted sql
--changeset notakeith:008

ALTER TABLE events
ADD COLUMN max_attendees INTEGER;

ALTER TABLE events
ADD CONSTRAINT check_max_attendees_positive
CHECK (max_attendees IS NULL OR max_attendees > 0);

--rollback ALTER TABLE events DROP CONSTRAINT IF EXISTS check_max_attendees_positive;
--rollback ALTER TABLE events DROP COLUMN IF EXISTS max_attendees;