DO $function$
DECLARE
  v_default_track_id uuid;
BEGIN
  SELECT rt.id
    INTO v_default_track_id
    FROM public.reward_tracks AS rt
   WHERE rt.is_active
     AND (
       rt.slug = 'test'
       OR rt.slug = 'adventurer'
       OR pg_catalog.lower(rt.name) LIKE '%test%'
     )
   ORDER BY CASE
     WHEN rt.slug = 'test' THEN 0
     WHEN rt.slug = 'adventurer' THEN 1
     ELSE 2
   END,
   rt.id
   LIMIT 1;

  IF v_default_track_id IS NOT NULL THEN
    INSERT INTO public.user_reward_track_selections (user_id, track_id)
    SELECT au.id, v_default_track_id
      FROM auth.users AS au
     WHERE NOT EXISTS (
       SELECT 1
         FROM public.user_reward_track_selections AS urs
        WHERE urs.user_id = au.id
     )
    ON CONFLICT (user_id) DO NOTHING;
  END IF;
END;
$function$;