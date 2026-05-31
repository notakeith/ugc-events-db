DO $$
DECLARE
    seed_count INT := current_setting('seed.count', true);
BEGIN
    INSERT INTO venues (city_id, name, address, contact_phone)
    SELECT
        (SELECT id FROM cities ORDER BY random() LIMIT 1),
        company() || ' ' || word(),
        address(),
        phone_number()
    FROM generate_series(1, 3 * seed_count) g;

    INSERT INTO venue_halls (venue_id, name, capacity)
    SELECT
        v.id,
        (ARRAY['Большой зал', 'Малый зал', 'Конференц-зал', 'Переговорная'])[1 + floor(random() * 4)::INT],
        20 + (random() * 480)::INT
    FROM venues v
    CROSS JOIN generate_series(1, 1 + floor(random() * 3)::INT) g
    WHERE random() < 0.7;

    INSERT INTO venue_equipment (venue_id, type_id, inventory_number, is_working)
    SELECT
        v.id,
        (SELECT id FROM equipment_types ORDER BY random() LIMIT 1),
        'INV-' || substr(md5(random()::text), 1, 8),
        random() > 0.1
    FROM venues v
    CROSS JOIN generate_series(1, 1 + floor(random() * 10)::INT) g
    WHERE random() < 0.5;

    RAISE NOTICE '- venues: %', (SELECT COUNT(*) FROM venues);
    RAISE NOTICE '- venues_halls: %', (SELECT COUNT(*) FROM venue_halls);
    RAISE NOTICE '- venue_equipment: %', (SELECT COUNT(*) FROM venue_equipment);
END $$;