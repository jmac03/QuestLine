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
    CASE WHEN new.is_anonymous THEN 'QuestLine demo player' ELSE null END
  );

  IF new.email IS NOT NULL THEN
    UPDATE public.users AS u
       SET auth_user_id = new.id,
           username = coalesce(u.username, v_username)
     WHERE u.email = new.email
       AND u.auth_user_id IS NULL;
  END IF;

  UPDATE public.users AS u
     SET email = coalesce(u.email, new.email),
         username = coalesce(u.username, v_username)
   WHERE u.auth_user_id = new.id;

  INSERT INTO public.users (auth_user_id, email, username)
  SELECT new.id, new.email, v_username
   WHERE NOT EXISTS (
     SELECT 1
       FROM public.users AS u
      WHERE u.auth_user_id = new.id
   );

  SELECT rt.id
    INTO v_default_track_id
    FROM public.reward_tracks AS rt
   WHERE rt.is_active
   ORDER BY CASE
     WHEN rt.slug = 'test' THEN 0
     WHEN rt.slug = 'adventurer' THEN 1
     WHEN pg_catalog.lower(rt.name) LIKE '%test%' THEN 2
     ELSE 3
   END,
   rt.id
   LIMIT 1;

  IF v_default_track_id IS NOT NULL THEN
    INSERT INTO public.user_reward_track_selections (user_id, track_id)
    VALUES (new.id, v_default_track_id)
    ON CONFLICT (user_id) DO NOTHING;
  END IF;

  RETURN new;
END;
$function$;

DROP TRIGGER IF EXISTS create_public_user_after_auth_signup ON auth.users;
CREATE TRIGGER create_public_user_after_auth_signup
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_auth_user();

DO $function$
DECLARE
  v_default_track_id uuid;
BEGIN
  SELECT rt.id
    INTO v_default_track_id
    FROM public.reward_tracks AS rt
   WHERE rt.is_active
   ORDER BY CASE
     WHEN rt.slug = 'test' THEN 0
     WHEN rt.slug = 'adventurer' THEN 1
     WHEN pg_catalog.lower(rt.name) LIKE '%test%' THEN 2
     ELSE 3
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