DO $$
DECLARE
    seed_count INT := current_setting('seed.count', true);
    city_ids   INT[];
    eq_type_ids INT[];
    n_city     INT;
    n_eq       INT;
BEGIN
    city_ids    := ARRAY(SELECT id FROM cities ORDER BY id);
    eq_type_ids := ARRAY(SELECT id FROM equipment_types ORDER BY id);
    n_city := array_length(city_ids, 1);
    n_eq   := array_length(eq_type_ids, 1);

    IF n_city IS NULL OR n_eq IS NULL THEN
        RAISE EXCEPTION 'reference data is missing - seed 001 must run first';
    END IF;

    INSERT INTO venues (city_id, name, address, contact_phone)
    SELECT
        city_ids[1 + floor(random() * n_city)::INT],
        company() || ' ' || word(),
        address(),
        phone_number()
    FROM generate_series(1, 3 * seed_count) g;

    INSERT INTO venue_halls (venue_id, name, capacity)
    SELECT
        v.id,
        (ARRAY['Большой зал', 'Малый зал', 'Конференц-зал', 'Переговорная'])[1 + (v.id % 4)],
        20 + (random() * 480)::INT
    FROM venues v
    CROSS JOIN LATERAL generate_series(1, 1 + (v.id % 3)) g;

    INSERT INTO venue_equipment (venue_id, type_id, inventory_number, is_working)
    SELECT
        v.id,
        eq_type_ids[1 + floor(random() * n_eq)::INT],
        'INV-' || v.id || '-' || g,
        random() > 0.1
    FROM venues v
    CROSS JOIN LATERAL generate_series(1, 1 + (v.id % 10)) g;

    RAISE NOTICE '- venues: % (across % cities)',
        (SELECT COUNT(*) FROM venues), (SELECT COUNT(DISTINCT city_id) FROM venues);
    RAISE NOTICE '- venue_halls: %', (SELECT COUNT(*) FROM venue_halls);
    RAISE NOTICE '- venue_equipment: %', (SELECT COUNT(*) FROM venue_equipment);
END $$;
