DO $$
DECLARE
    seed_count INT := current_setting('seed.count', true);
    i INT;
    event_id INT;
    start_date TIMESTAMP;
    end_date TIMESTAMP;
    status TEXT;
BEGIN
    FOR i IN 1..(10 * seed_count) LOOP
        status := (ARRAY['draft', 'published', 'published', 'published', 'rejected', 'cancelled'])[1 + floor(random() * 6)::INT];

        start_date := NOW() + (random() * 90 - 30) * interval '1 day';
        end_date := start_date + (1 + floor(random() * 6)) * interval '1 hour';

        INSERT INTO events (
            author_id, hall_id, category_id,
            title, description,
            start_time, end_time,
            status, created_at
        )
        SELECT
            (SELECT id FROM users ORDER BY random() LIMIT 1),
            (SELECT id FROM venue_halls ORDER BY random() LIMIT 1),
            (SELECT id FROM event_categories ORDER BY random() LIMIT 1),
            sentence(3),
            paragraph(3),
            start_date,
            end_date,
            status,
            NOW() - (random() * 180) * interval '1 day'
        RETURNING id INTO event_id;

        INSERT INTO event_status_logs (event_id, changed_by, new_status)
        SELECT
            event_id,
            (SELECT id FROM users ORDER BY random() LIMIT 1),
            status;
    END LOOP;

    RAISE NOTICE '- events: %', (SELECT COUNT(*) FROM events);
    RAISE NOTICE '- event_tags: %', (SELECT COUNT(*) FROM event_tags);
    RAISE NOTICE '- event_equipment_reservations: %', (SELECT COUNT(*) FROM event_equipment_reservations);
    RAISE NOTICE '- event_status_logs: %', (SELECT COUNT(*) FROM event_status_logs);
    RAISE NOTICE '- event_files: %', (SELECT COUNT(*) FROM event_files);
END $$;