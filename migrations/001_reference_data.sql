--liquibase formatted sql
--changeset notakeith:001
CREATE TABLE
    roles (
        id SERIAL PRIMARY KEY,
        name VARCHAR(63) NOT NULL UNIQUE,
        description TEXT
    );
CREATE TABLE
    cities (
        id SERIAL PRIMARY KEY,
        name VARCHAR(127) NOT NULL UNIQUE,
        country_code VARCHAR(2) NOT NULL
    );
CREATE TABLE
    equipment_types (
        id SERIAL PRIMARY KEY,
        name VARCHAR(255) NOT NULL UNIQUE
    );
CREATE TABLE
    tags (
        id SERIAL PRIMARY KEY,
        name VARCHAR(255) NOT NULL UNIQUE
    );
CREATE TABLE
    event_categories (
        id SERIAL PRIMARY KEY,
        name VARCHAR(255) NOT NULL UNIQUE
    );
CREATE TABLE
    budget_categories (
        id SERIAL PRIMARY KEY,
        name VARCHAR(255) NOT NULL UNIQUE
    );
--rollback DROP TABLE IF EXISTS roles, cities, equipment_types, tags, event_categories, budget_categories;