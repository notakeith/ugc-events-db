DO $$
DECLARE
    v_seed_count INTEGER;
    v_event_id INTEGER;
    v_user_id INTEGER;
    v_role TEXT;
    v_roles TEXT[] := ARRAY['organizer', 'volunteer', 'partner', 'speaker', 'sponsor', 'staff'];
    v_event_count INTEGER;
    v_user_count INTEGER;
    i INTEGER;
BEGIN
    v_seed_count := COALESCE(NULLIF(current_setting('app.seed_count', TRUE), '')::INTEGER, 50000);
    
    RAISE NOTICE 'Seeding event_participants with approximately % records', v_seed_count / 2;
    
    SELECT COUNT(*) INTO v_event_count FROM events;
    SELECT COUNT(*) INTO v_user_count FROM users;
    
    IF v_event_count = 0 OR v_user_count = 0 THEN
        RAISE NOTICE 'Skipping event_participants seed - no events or users found';
        RETURN;
    END IF;
    
    FOR i IN 1..(v_seed_count / 2) LOOP
        v_event_id := (SELECT id FROM events ORDER BY random() LIMIT 1);
        
        v_user_id := (SELECT id FROM users ORDER BY random() LIMIT 1);
        
        v_role := v_roles[1 + floor(random() * array_length(v_roles, 1))];
        
        INSERT INTO event_participants (event_id, user_id, role, joined_at)
        VALUES (
            v_event_id,
            v_user_id,
            v_role,
            NOW() - (random() * INTERVAL '365 days')
        )
        ON CONFLICT (event_id, user_id, role) DO NOTHING;
        
        IF i % 10000 = 0 THEN
            RAISE NOTICE 'Inserted % event participants', i;
            COMMIT;
        END IF;
    END LOOP;
    
    INSERT INTO event_participants (event_id, user_id, role, joined_at)
    SELECT 
        e.id,
        e.author_id,
        'organizer',
        e.created_at
    FROM events e
    WHERE NOT EXISTS (
        SELECT 1 FROM event_participants ep 
        WHERE ep.event_id = e.id AND ep.role = 'organizer'
    )
    ON CONFLICT DO NOTHING;
    
    RAISE NOTICE 'event_participants seed completed';
END $$;