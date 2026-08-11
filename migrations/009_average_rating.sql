--liquibase formatted sql
--changeset notakeith:009 splitStatements:false

ALTER TABLE events 
ADD COLUMN average_rating DECIMAL(3,2);

COMMENT ON COLUMN events.average_rating IS 'Denormalized average rating from reviews table (needs to be updated on each review)';

ALTER TABLE events
ADD CONSTRAINT check_average_rating_range 
CHECK (average_rating IS NULL OR (average_rating >= 0 AND average_rating <= 5));

CREATE OR REPLACE FUNCTION update_event_average_rating()
RETURNS TRIGGER AS $$
DECLARE
    affected INT[];
BEGIN
    affected := ARRAY(
        SELECT DISTINCT x FROM unnest(ARRAY[
            CASE WHEN TG_OP <> 'DELETE' THEN NEW.event_id END,
            CASE WHEN TG_OP <> 'INSERT' THEN OLD.event_id END
        ]) AS x
        WHERE x IS NOT NULL
    );

    UPDATE events e
    SET average_rating = sub.avg_rating
    FROM (
        SELECT r.event_id, AVG(r.rating)::DECIMAL(3,2) AS avg_rating
        FROM reviews r
        WHERE r.event_id = ANY(affected)
        GROUP BY r.event_id
    ) sub
    WHERE e.id = sub.event_id;

    UPDATE events e
    SET average_rating = NULL
    WHERE e.id = ANY(affected)
      AND NOT EXISTS (SELECT 1 FROM reviews r WHERE r.event_id = e.id);

    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_update_event_rating
AFTER INSERT OR UPDATE OR DELETE ON reviews
FOR EACH ROW
EXECUTE FUNCTION update_event_average_rating();

--rollback DROP TRIGGER IF EXISTS trigger_update_event_rating ON reviews;
--rollback DROP FUNCTION IF EXISTS update_event_average_rating();
--rollback ALTER TABLE events DROP CONSTRAINT IF EXISTS check_average_rating_range;
--rollback ALTER TABLE events DROP COLUMN IF EXISTS average_rating;