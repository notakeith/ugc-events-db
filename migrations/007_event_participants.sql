--liquibase formatted sql
--changeset notakeith:007

CREATE TABLE event_participants (
    id SERIAL PRIMARY KEY,
    event_id INTEGER NOT NULL REFERENCES events(id) ON DELETE CASCADE,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role VARCHAR(63) NOT NULL,
    joined_at TIMESTAMP DEFAULT NOW(),
    UNIQUE(event_id, user_id, role)
);

--rollback DROP TABLE IF EXISTS event_participants CASCADE;