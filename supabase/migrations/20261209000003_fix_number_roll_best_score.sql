-- best_score is the best individual roll, not the cumulative total score.
create or replace function public.roll_number(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_player public.number_roll_players%rowtype;
  v_existing public.number_rolls%rowtype;
  v_result jsonb;
  v_bytes bytea;
  v_random bigint;
  v_roll integer;
  v_score integer;
  v_badges jsonb;
  v_rarity text;
  v_response jsonb;
  v_track_id uuid;
  v_score_step bigint;
  v_points_per_marker integer;
  v_previous_points bigint;
  v_score_remainder bigint;
  v_points_earned bigint := 0;
  v_new_points bigint;
  v_new_remainder bigint;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;

  if p_request_id is null then
    raise exception 'request_id is required' using errcode = '22023';
  end if;

  insert into public.number_roll_players (user_id)
  values (v_user_id)
  on conflict (user_id) do nothing;

  v_player := private.regenerate_number_roll_energy(v_user_id);

  select *
    into v_existing
    from public.number_rolls
   where user_id = v_user_id
     and request_id = p_request_id;

  if found then
    return pg_catalog.jsonb_build_object(
      'roll', v_existing.roll_value,
      'scoreGain', v_existing.score_gain,
      'badges', v_existing.badges,
      'rarity', v_existing.rarity,
      'currentEnergy', v_player.current_energy,
      'maxEnergy', v_player.max_energy,
      'energyRegenAt', v_player.energy_regen_at,
      'totalScore', v_player.total_score,
      'bestScore', v_player.best_score,
      'canRoll', v_player.current_energy > 0
    );
  end if;

  if v_player.current_energy < 1 then
    raise exception 'insufficient energy' using errcode = '55000';
  end if;

  loop
    v_bytes := extensions.gen_random_bytes(4);
    v_random := pg_catalog.get_byte(v_bytes, 0)::bigint * 16777216
              + pg_catalog.get_byte(v_bytes, 1)::bigint * 65536
              + pg_catalog.get_byte(v_bytes, 2)::bigint * 256
              + pg_catalog.get_byte(v_bytes, 3)::bigint;
    exit when v_random < 4294967000;
  end loop;

  v_roll := (v_random % 1000)::integer + 1;

  select public.number_roll_result(v_roll)
    into strict v_result;

  v_score := (v_result->>'scoreGain')::integer;
  v_badges := v_result->'badges';
  v_rarity := v_result->>'rarity';

  -- Lock the selected active track while applying this roll's score.
  select s.track_id, t.score_step, t.points_per_score_milestone
    into v_track_id, v_score_step, v_points_per_marker
    from public.user_reward_track_selections as s
    join public.reward_tracks as t
      on t.id = s.track_id
     and t.is_active
   where s.user_id = v_user_id
   for share of s, t;

  update public.number_roll_players
     set current_energy = current_energy - 1,
         energy_regen_at = case
           when current_energy >= max_energy
             then pg_catalog.clock_timestamp()
           else energy_regen_at
         end,
         total_score = total_score + v_score,
         best_score = greatest(best_score, v_score),
         updated_at = pg_catalog.clock_timestamp()
   where user_id = v_user_id
   returning * into strict v_player;

  v_response := pg_catalog.jsonb_build_object(
    'roll', v_roll,
    'scoreGain', v_score,
    'badges', v_badges,
    'rarity', v_rarity,
    'currentEnergy', v_player.current_energy,
    'maxEnergy', v_player.max_energy,
    'energyRegenAt', v_player.energy_regen_at,
    'totalScore', v_player.total_score,
    'bestScore', v_player.best_score,
    'canRoll', v_player.current_energy > 0
  );

  insert into public.number_rolls (
    user_id, request_id, roll_value, score_gain, rarity, badges
  ) values (
    v_user_id, p_request_id, v_roll, v_score, v_rarity, v_badges
  );

  if v_track_id is not null and v_score > 0 then
    insert into public.user_reward_track_progress (
      user_id,
      track_id,
      points,
      last_score_marker
    )
    values (
      v_user_id,
      v_track_id,
      0,
      0
    )
    on conflict (user_id, track_id) do nothing;

    select points, score_remainder
      into v_previous_points, v_score_remainder
      from public.user_reward_track_progress
     where user_id = v_user_id
       and track_id = v_track_id
     for update;

    v_points_earned := floor(
      (v_score_remainder + v_score)::numeric / v_score_step
    )::bigint * v_points_per_marker;

    v_new_remainder := mod(v_score_remainder + v_score, v_score_step);
    v_new_points := v_previous_points + v_points_earned;

    update public.user_reward_track_progress
       set points = v_new_points,
           score_remainder = v_new_remainder,
           last_score_marker = last_score_marker + v_score,
           updated_at = pg_catalog.now()
     where user_id = v_user_id
       and track_id = v_track_id;

    insert into public.user_reward_grants (
      user_id,
      milestone_id,
      track_id,
      reward_name,
      reward_payload
    )
    select
      v_user_id,
      m.id,
      m.track_id,
      m.name,
      m.reward_payload
      from public.reward_track_milestones as m
     where m.track_id = v_track_id
       and m.points_required <= v_new_points
    on conflict (user_id, milestone_id) do nothing;
  end if;

  return v_response;
end;
$function$;

revoke all on function public.roll_number(uuid) from public, anon;
grant execute on function public.roll_number(uuid) to authenticated;

-- Repair values written by the previously deployed cumulative-total logic.
update public.number_roll_players as p
   set best_score = coalesce(
     (
       select max(r.score_gain)
         from public.number_rolls as r
        where r.user_id = p.user_id
     ),
     0
   ),
       updated_at = pg_catalog.clock_timestamp()
 where p.best_score is distinct from coalesce(
   (
     select max(r.score_gain)
       from public.number_rolls as r
      where r.user_id = p.user_id
   ),
   0
 );
