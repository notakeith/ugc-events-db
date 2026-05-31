DO $$
DECLARE
    seed_count INT := current_setting('seed.count', true);
    role_user_id INT;
    role_moderator_id INT;
    role_admin_id INT;
BEGIN
    SELECT id INTO role_user_id FROM roles WHERE name = 'user';
    SELECT id INTO role_moderator_id FROM roles WHERE name = 'moderator';
    SELECT id INTO role_admin_id FROM roles WHERE name = 'administrator';

    RAISE NOTICE 'SEED_COUNT=%', seed_count;

    INSERT INTO users (role_id, email, full_name, password_hash, created_at)
    SELECT
        CASE
            WHEN random() < 0.95 THEN role_user_id
            WHEN random() < 0.99 THEN role_moderator_id
            ELSE role_admin_id
        END,
        unique_email(),
        name(),
        password(),
        date_this_decade()::TIMESTAMP
    FROM generate_series(1, 20 * seed_count) g
    ON CONFLICT (email) DO NOTHING;

    RAISE NOTICE '- Users seeded: %', (SELECT COUNT(*) FROM users);
    RAISE NOTICE '  - users: %', (SELECT COUNT(*) FROM users WHERE role_id = role_user_id);
    RAISE NOTICE '  - moderators: %', (SELECT COUNT(*) FROM users WHERE role_id = role_moderator_id);
    RAISE NOTICE '  - administrators: %', (SELECT COUNT(*) FROM users WHERE role_id = role_admin_id);
END $$;