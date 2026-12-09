CREATE OR REPLACE FUNCTION public.get_roll_state()
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_player public.number_roll_players%rowtype;
  v_recent_rolls jsonb;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required'
      USING errcode = '28000';
  END IF;

  INSERT INTO public.number_roll_players (user_id)
  VALUES (v_user_id)
  ON CONFLICT (user_id) DO NOTHING;

  v_player := private.regenerate_number_roll_energy(v_user_id);

  SELECT coalesce(
    pg_catalog.jsonb_agg(
      pg_catalog.jsonb_build_object(
        'roll_value', recent.roll_value,
        'score_gain', recent.score_gain,
        'rarity', recent.rarity,
        'badges', recent.badges
      )
      ORDER BY recent.created_at DESC, recent.id DESC
    ),
    '[]'::jsonb
  )
    INTO v_recent_rolls
    FROM (
      SELECT r.id, r.roll_value, r.score_gain, r.rarity, r.badges, r.created_at
        FROM public.number_rolls AS r
       WHERE r.user_id = v_user_id
    ) AS recent;

  RETURN pg_catalog.jsonb_build_object(
    'currentEnergy', v_player.current_energy,
    'maxEnergy', v_player.max_energy,
    'totalScore', v_player.total_score,
    'bestScore', v_player.best_score,
    'canRoll', v_player.current_energy > 0,
    'recentRolls', v_recent_rolls
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_roll_state() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_roll_state() FROM anon;
GRANT EXECUTE ON FUNCTION public.get_roll_state() TO authenticated;