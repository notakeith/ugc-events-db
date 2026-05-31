--liquibase formatted sql
--changeset notakeith:003
CREATE TABLE
    venues (
        id SERIAL PRIMARY KEY,
        city_id INTEGER NOT NULL REFERENCES cities (id),
        name VARCHAR(255) NOT NULL,
        address VARCHAR(511) NOT NULL,
        contact_phone VARCHAR(31)
    );

CREATE TABLE
    venue_halls (
        id SERIAL PRIMARY KEY,
        venue_id INTEGER NOT NULL REFERENCES venues (id),
        name VARCHAR(127) NOT NULL,
        capacity INTEGER NOT NULL
    );

CREATE TABLE
    venue_equipment (
        id SERIAL PRIMARY KEY,
        venue_id INTEGER NOT NULL REFERENCES venues (id),
        type_id INTEGER NOT NULL REFERENCES equipment_types (id),
        inventory_number VARCHAR(127) NOT NULL,
        is_working BOOLEAN DEFAULT TRUE
    );

--rollback DROP TABLE IF EXISTS venue_equipment, venues, venue_halls