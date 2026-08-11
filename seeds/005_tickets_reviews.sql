DO $$
DECLARE
    seed_count INT := current_setting('seed.count', true);
    event_ids  INT[];
    user_ids   INT[];
    n_event    INT;
    n_user     INT;
BEGIN
    event_ids := ARRAY(SELECT id FROM events ORDER BY id);
    user_ids  := ARRAY(SELECT id FROM users  ORDER BY id);
    n_event := array_length(event_ids, 1);
    n_user  := array_length(user_ids, 1);

    IF n_event IS NULL OR n_user IS NULL THEN
        RAISE EXCEPTION 'seeds 002 and 004 must run before 005';
    END IF;

    INSERT INTO tickets (event_id, user_id, ticket_code, status, created_at)
    SELECT
        event_ids[1 + floor(random() * n_event)::INT],
        user_ids[1 + floor(random() * n_user)::INT],
        'TICKET-' || g || '-' || substr(md5(random()::text), 1, 8),
        (ARRAY['issued','confirmed','used','cancelled'])[1 + floor(random() * 4)::INT],
        NOW() - (random() * 60) * INTERVAL '1 day'
    FROM generate_series(1, 30 * seed_count) g;

    INSERT INTO reviews (event_id, user_id, rating, comment, created_at)
    SELECT DISTINCT ON (t.event_id, t.user_id)
        t.event_id,
        t.user_id,
        1 + floor(random() * 5)::INT,
        sentence(6),
        NOW() - (random() * 30) * INTERVAL '1 day'
    FROM (
        SELECT event_id, user_id FROM tickets
        WHERE status = 'used'
        ORDER BY random()
        LIMIT 15 * seed_count
    ) t;

    RAISE NOTICE '- tickets: % (across % distinct events)',
        (SELECT COUNT(*) FROM tickets), (SELECT COUNT(DISTINCT event_id) FROM tickets);
    RAISE NOTICE '- reviews: %', (SELECT COUNT(*) FROM reviews);
END $$;
