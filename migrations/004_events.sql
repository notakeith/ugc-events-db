--liquibase formatted sql
--changeset notakeith:004
CREATE TABLE
    events (
        id SERIAL PRIMARY KEY,
        author_id INTEGER NOT NULL references users (id),
        hall_id INTEGER NOT NULL references venue_halls (id),
        category_id INTEGER NOT NULL references event_categories (id),
        title VARCHAR(255) NOT NULL,
        description TEXT,
        start_time TIMESTAMP NOT NULL,
        end_time TIMESTAMP NOT NULL,
        status VARCHAR(255) NOT NULL DEFAULT 'draft',
        rejection_reason TEXT,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );

CREATE TABLE
    event_tags (
        event_id INTEGER NOT NULL REFERENCES events (id),
        tag_id INTEGER NOT NULL REFERENCES tags (id),
        PRIMARY KEY (event_id, tag_id)
    );

CREATE TABLE
    event_equipment_reservations (
        id SERIAL PRIMARY KEY,
        event_id INTEGER NOT NULL REFERENCES events (id),
        equipment_id INTEGER NOT NULL REFERENCES venue_equipment (id),
        reserved_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        start_time TIMESTAMP NOT NULL,
        end_time TIMESTAMP NOT NULL
    );

CREATE TABLE
    event_status_logs (
        id SERIAL PRIMARY KEY,
        event_id INTEGER NOT NULL REFERENCES events (id),
        changed_by INTEGER NOT NULL REFERENCES users (id),
        old_status VARCHAR(255),
        new_status VARCHAR(255) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );

CREATE TABLE
    event_files (
        id SERIAL PRIMARY KEY,
        event_id INTEGER NOT NULL REFERENCES events (id),
        file_url VARCHAR(511) NOT NULL,
        description TEXT
    );

--rollback DROP TABLE IF EXISTS events, event_tags, event_equipment_reservations, event_status_logs, event_files