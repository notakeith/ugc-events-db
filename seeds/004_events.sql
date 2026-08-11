DO $$
DECLARE
    seed_count  INT := current_setting('seed.count', true);
    user_ids    INT[];
    hall_ids    INT[];
    cat_ids     INT[];
    n_user      INT;
    n_hall      INT;
    n_cat       INT;
BEGIN
    user_ids := ARRAY(SELECT id FROM users ORDER BY id);
    hall_ids := ARRAY(SELECT id FROM venue_halls ORDER BY id);
    cat_ids  := ARRAY(SELECT id FROM event_categories ORDER BY id);
    n_user := array_length(user_ids, 1);
    n_hall := array_length(hall_ids, 1);
    n_cat  := array_length(cat_ids, 1);

    IF n_user IS NULL OR n_hall IS NULL OR n_cat IS NULL THEN
        RAISE EXCEPTION 'seeds 001-003 must run before 004';
    END IF;

    INSERT INTO events (
        author_id, hall_id, category_id,
        title, description, start_time, end_time, status, created_at
    )
    SELECT
        user_ids[1 + floor(random() * n_user)::INT],
        hall_ids[1 + floor(random() * n_hall)::INT],
        cat_ids[1 + floor(random() * n_cat)::INT],
        sentence(3),
        paragraph(3),
        s.start_date,
        s.start_date + (1 + floor(random() * 6)) * INTERVAL '1 hour',
        (ARRAY['draft','published','published','published','rejected','cancelled'])[1 + floor(random() * 6)::INT],
        s.created
    FROM (
        SELECT
            NOW() + (random() * 90 - 30) * INTERVAL '1 day' AS start_date,
            NOW() - (random() * 180)     * INTERVAL '1 day' AS created
        FROM generate_series(1, 10 * seed_count) g
    ) s;

    INSERT INTO event_status_logs (event_id, changed_by, new_status, created_at)
    SELECT
        e.id,
        user_ids[1 + floor(random() * n_user)::INT],
        e.status,
        e.created_at
    FROM events e;

    RAISE NOTICE '- events: % (% distinct halls, % distinct authors)',
        (SELECT COUNT(*) FROM events),
        (SELECT COUNT(DISTINCT hall_id) FROM events),
        (SELECT COUNT(DISTINCT author_id) FROM events);
    RAISE NOTICE '- event_status_logs: % (spanning % months)',
        (SELECT COUNT(*) FROM event_status_logs),
        (SELECT COUNT(DISTINCT date_trunc('month', created_at)) FROM event_status_logs);
END $$;
