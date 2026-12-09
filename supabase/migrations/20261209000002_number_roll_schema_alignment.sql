begin;

-- The current Number Roll schema uses number_roll_players and number_rolls.
-- No game_runs, rolls, run_id, last_roll, or response_snapshot objects are used.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists private.questline_energy_grants (
  user_id uuid not null references auth.users(id) on delete cascade,
  grant_id uuid not null,
  amount integer not null check (amount > 0),
  applied_amount integer not null check (applied_amount >= 0 and applied_amount <= amount),
  created_at timestamptz not null default now(),
  primary key (user_id, grant_id)
);

alter table private.questline_energy_grants enable row level security;
revoke all on private.questline_energy_grants from public, anon, authenticated;

create or replace function public.get_roll_state()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_player public.number_roll_players%rowtype;
  v_recent_rolls jsonb;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;

  insert into public.number_roll_players (user_id)
  values (v_user_id)
  on conflict (user_id) do nothing;

  v_player := private.regenerate_number_roll_energy(v_user_id);

  select coalesce(
    pg_catalog.jsonb_agg(
      pg_catalog.jsonb_build_object(
        'roll_value', recent.roll_value,
        'score_gain', recent.score_gain,
        'rarity', recent.rarity,
        'badges', recent.badges
      )
      order by recent.created_at desc, recent.id desc
    ),
    '[]'::jsonb
  )
    into v_recent_rolls
    from (
      select r.id, r.roll_value, r.score_gain, r.rarity, r.badges, r.created_at
        from public.number_rolls as r
       where r.user_id = v_user_id
    ) as recent;

  return pg_catalog.jsonb_build_object(
    'currentEnergy', v_player.current_energy,
    'maxEnergy', v_player.max_energy,
    'energyRegenAt', v_player.energy_regen_at,
    'totalScore', v_player.total_score,
    'bestScore', v_player.best_score,
    'canRoll', v_player.current_energy > 0,
    'recentRolls', v_recent_rolls
  );
end;
$function$;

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

  -- This locks the player and performs regeneration before the energy check.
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

  update public.number_roll_players
     set current_energy = current_energy - 1,
         energy_regen_at = case
           when current_energy >= max_energy then pg_catalog.clock_timestamp()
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

  return v_response;
end;
$function$;

create or replace function public.grant_questline_energy(
  p_user_id uuid,
  p_grant_id uuid,
  p_amount integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_player public.number_roll_players%rowtype;
  v_existing_amount integer;
  v_applied integer;
begin
  if p_user_id is null or p_grant_id is null then
    raise exception 'user_id and grant_id are required' using errcode = '22023';
  end if;

  if p_amount is null or p_amount < 1 or p_amount > 10 then
    raise exception 'amount must be between 1 and 10' using errcode = '22023';
  end if;

  insert into public.number_roll_players (user_id)
  values (p_user_id)
  on conflict (user_id) do nothing;

  v_player := private.regenerate_number_roll_energy(p_user_id);

  insert into private.questline_energy_grants (
    user_id, grant_id, amount, applied_amount
  ) values (
    p_user_id,
    p_grant_id,
    p_amount,
    least(p_amount, v_player.max_energy - v_player.current_energy)
  )
  on conflict (user_id, grant_id) do nothing;

  if not found then
    select amount
      into strict v_existing_amount
      from private.questline_energy_grants
     where user_id = p_user_id
       and grant_id = p_grant_id;

    if v_existing_amount <> p_amount then
      raise exception 'grant_id was already used with a different amount'
        using errcode = '22023';
    end if;

    return pg_catalog.jsonb_build_object(
      'currentEnergy', v_player.current_energy,
      'maxEnergy', v_player.max_energy,
      'energyRegenAt', v_player.energy_regen_at,
      'appliedAmount', 0,
      'alreadyApplied', true
    );
  end if;

  select applied_amount
    into strict v_applied
    from private.questline_energy_grants
   where user_id = p_user_id
     and grant_id = p_grant_id;

  update public.number_roll_players
     set current_energy = least(max_energy, current_energy + v_applied),
         updated_at = case
           when v_applied > 0 then pg_catalog.clock_timestamp()
           else updated_at
         end
   where user_id = p_user_id
   returning * into strict v_player;

  return pg_catalog.jsonb_build_object(
    'currentEnergy', v_player.current_energy,
    'maxEnergy', v_player.max_energy,
    'energyRegenAt', v_player.energy_regen_at,
    'appliedAmount', v_applied,
    'alreadyApplied', false
  );
end;
$function$;

revoke all on function public.get_roll_state() from public, anon;
grant execute on function public.get_roll_state() to authenticated;

revoke all on function public.roll_number(uuid) from public, anon;
grant execute on function public.roll_number(uuid) to authenticated;

revoke all on function public.grant_questline_energy(uuid, uuid, integer)
  from public, anon, authenticated;
grant execute on function public.grant_questline_energy(uuid, uuid, integer)
  to service_role;

commit;
