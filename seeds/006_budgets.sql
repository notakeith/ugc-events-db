DO $$
DECLARE
    seed_count INT := current_setting('seed.count', true);
    event_ids  INT[];
    cat_ids    INT[];
    n_event    INT;
    n_cat      INT;
    planned    NUMERIC;
BEGIN
    event_ids := ARRAY(
        SELECT id FROM events
        WHERE status IN ('published', 'rejected', 'cancelled')
        ORDER BY id
    );
    cat_ids := ARRAY(SELECT id FROM budget_categories ORDER BY id);
    n_event := array_length(event_ids, 1);
    n_cat   := array_length(cat_ids, 1);

    IF n_event IS NULL OR n_cat IS NULL THEN
        RAISE EXCEPTION 'seeds 001 and 004 must run before 006';
    END IF;

    INSERT INTO budget_items (
        event_id, category_id, title, description, planned_amount, actual_amount
    )
    SELECT
        event_ids[1 + floor(random() * n_event)::INT],
        cat_ids[1 + floor(random() * n_cat)::INT],
        sentence(3),
        paragraph(2),
        s.planned,
        ROUND(s.planned * (0.8 + random() * 0.5)::NUMERIC, 2)
    FROM (
        SELECT (1000 + (random() * 499000)::INT)::NUMERIC AS planned
        FROM generate_series(1, 8 * seed_count) g
    ) s;

    RAISE NOTICE '- budget_items: % (across % distinct events, % categories)',
        (SELECT COUNT(*) FROM budget_items),
        (SELECT COUNT(DISTINCT event_id) FROM budget_items),
        (SELECT COUNT(DISTINCT category_id) FROM budget_items);
END $$;
