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
BEGIN
    UPDATE events
    SET average_rating = (
        SELECT AVG(rating)::DECIMAL(3,2)
        FROM reviews
        WHERE event_id = COALESCE(NEW.event_id, OLD.event_id)
    )
    WHERE id = COALESCE(NEW.event_id, OLD.event_id);
    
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