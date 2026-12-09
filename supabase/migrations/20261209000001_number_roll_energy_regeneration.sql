-- Restore on-demand energy regeneration for the existing Number Roll player table.
-- The old game_runs/game_rolls objects are not part of the current schema.

create or replace function private.regenerate_number_roll_energy(p_user_id uuid)
returns public.number_roll_players
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_player public.number_roll_players%rowtype;
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_ticks integer;
  v_awarded integer;
  v_new_energy integer;
  v_new_regen_at timestamptz;
begin
  if p_user_id is null then
    raise exception 'user_id is required'
      using errcode = '22023';
  end if;

  -- The caller may be loading a user's state for the first time.
  insert into public.number_roll_players (user_id)
  values (p_user_id)
  on conflict (user_id) do nothing;

  -- Lock the player row so simultaneous state/roll requests cannot award
  -- the same regeneration interval twice.
  select *
    into strict v_player
    from public.number_roll_players
   where user_id = p_user_id
   for update;

  if v_player.current_energy >= v_player.max_energy then
    v_new_energy := v_player.max_energy;
    v_new_regen_at := v_now;
  else
    v_ticks := floor(
      greatest(
        extract(epoch from (v_now - v_player.energy_regen_at)),
        0
      ) / 60
    )::integer;

    v_awarded := least(
      v_ticks,
      v_player.max_energy - v_player.current_energy
    );

    v_new_energy := v_player.current_energy + v_awarded;

    if v_new_energy >= v_player.max_energy then
      v_new_regen_at := v_now;
    elsif v_awarded > 0 then
      v_new_regen_at :=
        v_player.energy_regen_at + (v_awarded * interval '60 seconds');
    else
      v_new_regen_at := v_player.energy_regen_at;
    end if;
  end if;

  update public.number_roll_players
     set current_energy = v_new_energy,
         energy_regen_at = v_new_regen_at,
         updated_at = case
           when current_energy is distinct from v_new_energy
             or energy_regen_at is distinct from v_new_regen_at
           then v_now
           else updated_at
         end
   where user_id = v_player.user_id
   returning *
    into strict v_player;

  return v_player;
end;
$function$;

revoke all on function private.regenerate_number_roll_energy(uuid)
  from public, anon, authenticated;
