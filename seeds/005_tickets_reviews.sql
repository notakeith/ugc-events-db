DO $$
DECLARE
    seed_count INT := current_setting('seed.count', true);
BEGIN
    INSERT INTO tickets (event_id, user_id, ticket_code, status, created_at)
    SELECT
        (SELECT id FROM events ORDER BY random() LIMIT 1),
        (SELECT id FROM users ORDER BY random() LIMIT 1),
        'TICKET-' || g || '-' || substr(md5(random()::text), 1, 8),
        (ARRAY['issued', 'confirmed', 'used', 'cancelled'])[1 + floor(random() * 4)::INT],
        NOW() - (random() * 60) * interval '1 day'
    FROM generate_series(1, 30 * seed_count) g;

    INSERT INTO reviews (event_id, user_id, rating, comment, created_at)
    SELECT
        t.event_id,
        t.user_id,
        1 + floor(random() * 5)::INT,
        sentence(6),
        NOW() - (random() * 30) * interval '1 day'
    FROM (
        SELECT * FROM tickets
        WHERE status = 'used'
        ORDER BY random()
        LIMIT 15 * seed_count
    ) t;

    RAISE NOTICE '- reviews: %', (SELECT COUNT(*) FROM reviews);
    RAISE NOTICE '- tickets: %', (SELECT COUNT(*) FROM tickets);
END $$;