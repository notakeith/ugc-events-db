DO $$
DECLARE
    seed_count INT := current_setting('seed.count', true);
BEGIN
    INSERT INTO budget_items (
        event_id,
        category_id,
        title,
        description,
        planned_amount,
        actual_amount
    )
    SELECT
        (SELECT id FROM events
         WHERE status IN ('published', 'rejected', 'cancelled')
         ORDER BY random() LIMIT 1),
        (SELECT id FROM budget_categories ORDER BY random() LIMIT 1),
        sentence(3),
        paragraph(2),
        1000 + (random() * 499000)::INT,
        (1000 + (random() * 499000)::INT) * (0.8 + random() * 0.5)
    FROM generate_series(1, 8 * seed_count) g;

    RAISE NOTICE '- budget_items: %', (SELECT COUNT(*) FROM budget_items);
END $$;