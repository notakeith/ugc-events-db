DO $$
DECLARE
    seed_count INT := current_setting('seed.count', true);
    event_ids  INT[];
    user_ids   INT[];
    n_event    INT;
    n_user     INT;
    inserted   INT;
BEGIN
    event_ids := ARRAY(SELECT id FROM events ORDER BY id);
    user_ids  := ARRAY(SELECT id FROM users  ORDER BY id);
    n_event := array_length(event_ids, 1);
    n_user  := array_length(user_ids, 1);

    IF n_event IS NULL OR n_user IS NULL THEN
        RAISE NOTICE 'Skipping event_participants seed - no events or users found';
        RETURN;
    END IF;

    INSERT INTO event_participants (event_id, user_id, role, joined_at)
    SELECT DISTINCT ON (ev, us, ro) ev, us, ro, joined
    FROM (
        SELECT
            event_ids[1 + floor(random() * n_event)::INT] AS ev,
            user_ids[1 + floor(random() * n_user)::INT]   AS us,
            (ARRAY['organizer','volunteer','partner','speaker','sponsor','staff'])[1 + floor(random() * 6)::INT] AS ro,
            NOW() - (random() * 365) * INTERVAL '1 day'   AS joined
        FROM generate_series(1, 15 * seed_count) g
    ) s
    ON CONFLICT (event_id, user_id, role) DO NOTHING;

    GET DIAGNOSTICS inserted = ROW_COUNT;

    INSERT INTO event_participants (event_id, user_id, role, joined_at)
    SELECT e.id, e.author_id, 'organizer', e.created_at
    FROM events e
    ON CONFLICT (event_id, user_id, role) DO NOTHING;

    RAISE NOTICE '- event_participants: % (% from the random draw, across % events)',
        (SELECT COUNT(*) FROM event_participants),
        inserted,
        (SELECT COUNT(DISTINCT event_id) FROM event_participants);
END $$;
