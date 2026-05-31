--liquibase formatted sql
--changeset notakeith:005
CREATE TABLE
    tickets (
        id SERIAL PRIMARY KEY,
        event_id INTEGER NOT NULL REFERENCES events (id),
        user_id INTEGER NOT NULL REFERENCES users (id),
        ticket_code varchar(63) NOT NULL UNIQUE,
        status varchar(255) NOT NULL DEFAULT 'issued',
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );

CREATE TABLE
    reviews (
        id SERIAL PRIMARY KEY,
        event_id INTEGER NOT NULL REFERENCES events (id),
        user_id INTEGER NOT NULL REFERENCES users (id),
        rating INTEGER NOT NULL,
        comment TEXT,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );

--rollback DROP TABLE IF EXISTS tickets, reviews