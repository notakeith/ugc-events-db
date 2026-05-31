--liquibase formatted sql
--changeset notakeith:002
CREATE TABLE
    users (
        id SERIAL PRIMARY KEY,
        role_id INTEGER NOT NULL REFERENCES roles (id),
        email VARCHAR(255) NOT NULL UNIQUE,
        full_name VARCHAR(255) NOT NULL,
        password_hash VARCHAR(255) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );
--rollback DROP TABLE IF EXISTS users