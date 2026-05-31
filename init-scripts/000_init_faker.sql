CREATE EXTENSION IF NOT EXISTS plpython3u;
CREATE EXTENSION IF NOT EXISTS faker;
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

SELECT pg_stat_statements_reset();

DO $$
BEGIN
    RAISE NOTICE 'Faker extension installed. Sample: %', name();
END $$;