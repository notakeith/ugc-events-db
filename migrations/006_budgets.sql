--liquibase formatted sql
--changeset notakeith:006
CREATE TABLE
    budget_items (
        id SERIAL PRIMARY KEY,
        event_id INTEGER NOT NULL REFERENCES events (id),
        category_id INTEGER NOT NULL REFERENCES budget_categories (id),
        title VARCHAR(255) NOT NULL,
        description TEXT,
        planned_amount DECIMAL NOT NULL DEFAULT 0,
        actual_amount DECIMAL DEFAULT 0
    );

--rollback DROP TABLE IF EXISTS budget_items