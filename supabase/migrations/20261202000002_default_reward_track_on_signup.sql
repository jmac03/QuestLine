BEGIN;

-- Give every newly-created Auth user a starting reward track. The explicit
-- test/adventurer preference keeps demo and test accounts on the test track;
-- the fallback avoids making account creation fail if that track is renamed.
CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_username text;
  v_default_track_id uuid;
BEGIN
  v_username := coalesce(
    new.raw_user_meta_data ->> 'username',
    new.raw_user_meta_data ->> 'name',
    new.email,
    case when new.is_anonymous then 'QuestLine demo player' else null end
  );

  -- Link an existing, unlinked profile with the same non-null email.
  IF new.email IS NOT NULL THEN
    UPDATE public.users AS u
       SET auth_user_id = new.id,
           username = coalesce(u.username, v_username)
     WHERE u.email = new.email
       AND u.auth_user_id IS NULL;

  END IF;

  INSERT INTO public.users (auth_user_id, email, username)
  VALUES (new.id, new.email, v_username)
  ON CONFLICT (auth_user_id) DO UPDATE
    SET email = coalesce(public.users.email, excluded.email),
        username = coalesce(public.users.username, excluded.username);

  SELECT rt.id
    INTO v_default_track_id
    FROM public.reward_tracks AS rt
   WHERE rt.is_active
     AND (
       rt.slug IN ('test', 'adventurer')
       OR pg_catalog.lower(rt.name) LIKE '%test%'
     )
   ORDER BY CASE
     WHEN rt.slug = 'test' THEN 0
     WHEN rt.slug = 'adventurer' THEN 1
     ELSE 2
   END,
   rt.id
   LIMIT 1;

  IF v_default_track_id IS NULL THEN
    SELECT rt.id
      INTO v_default_track_id
      FROM public.reward_tracks AS rt
     WHERE rt.is_active
     ORDER BY rt.id
     LIMIT 1;
  END IF;

  IF v_default_track_id IS NOT NULL THEN
    INSERT INTO public.user_reward_track_selections (user_id, track_id)
    SELECT new.id, v_default_track_id
     WHERE NOT EXISTS (
       SELECT 1
         FROM public.user_reward_track_selections AS urs
        WHERE urs.user_id = new.id
     );
  END IF;

  RETURN new;
END;
$function$;

REVOKE ALL ON FUNCTION public.handle_new_auth_user()
  FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
