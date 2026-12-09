-- Award Letter Hunt points for every guess, including guesses that do not solve
-- the word. Correct placements are worth twice as much as misplaced matches.

alter table public.wordle_guest_score_claims
  drop constraint if exists wordle_guest_score_claims_score_check;

alter table public.wordle_guest_score_claims
  add constraint wordle_guest_score_claims_score_check
  check (score between 0 and 5000);

create or replace function public.submit_wordle_guess(
  p_game_id uuid,
  p_guess text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_game public.wordle_games%rowtype;
  v_guess text := lower(pg_catalog.btrim(p_guess));
  v_feedback jsonb := '[]'::jsonb;
  v_statuses text[];
  v_remaining text;
  v_index integer;
  v_target_pos integer;
  v_won boolean;
  v_lost boolean;
  v_correct_count integer := 0;
  v_present_count integer := 0;
  v_guess_score integer := 0;
  v_score integer := 0;
  v_modifier numeric;
  v_min_guesses integer;
  v_guess_difference integer;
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
    raise exception 'Authentication is required';
  end if;

  select * into v_game
    from public.wordle_games
   where id = p_game_id and user_id = v_user_id
   for update;

  if not found then raise exception 'Game not found'; end if;
  if v_game.status <> 'playing' then raise exception 'This game is already complete'; end if;
  if v_guess is null or v_guess !~ '^[a-z]+$'
     or char_length(v_guess) <> v_game.word_length then
    raise exception 'Guess must be % letters', v_game.word_length;
  end if;
  if not exists (select 1 from public.wordle_words where word = v_guess and is_active) then
    raise exception 'That word is not in the word bank';
  end if;
  if exists (
    select 1 from jsonb_array_elements(v_game.guesses) as old_guess
     where old_guess->>'word' = v_guess
  ) then
    raise exception 'You already tried that word';
  end if;

  v_statuses := pg_catalog.array_fill('absent'::text, array[v_game.word_length]);
  v_remaining := v_game.target_word;

  for v_index in 1..v_game.word_length loop
    if pg_catalog.substr(v_guess, v_index, 1) = pg_catalog.substr(v_game.target_word, v_index, 1) then
      v_statuses[v_index] := 'correct';
      v_remaining := overlay(v_remaining placing '#' from v_index for 1);
    end if;
  end loop;

  for v_index in 1..v_game.word_length loop
    if v_statuses[v_index] <> 'correct' then
      v_target_pos := pg_catalog.strpos(v_remaining, pg_catalog.substr(v_guess, v_index, 1));
      if v_target_pos > 0 then
        v_statuses[v_index] := 'present';
        v_remaining := overlay(v_remaining placing '#' from v_target_pos for 1);
      end if;
    end if;
  end loop;

  for v_index in 1..v_game.word_length loop
    v_feedback := v_feedback || pg_catalog.jsonb_build_array(
      pg_catalog.jsonb_build_object(
        'letter', pg_catalog.substr(v_guess, v_index, 1),
        'status', v_statuses[v_index]
      )
    );
  end loop;

  select count(*) filter (where status = 'correct'),
         count(*) filter (where status = 'present')
    into v_correct_count, v_present_count
    from jsonb_to_recordset(v_feedback) as feedback(letter text, status text);

  -- Correct placements are worth 20, misplaced matches 10. Matching the word
  -- length gives a 3x guess multiplier; each additional available guess steps
  -- that multiplier down to 1x at the maximum.
  v_min_guesses := greatest(6, v_game.word_length);
  v_guess_difference := greatest(0, v_game.max_guesses - v_min_guesses);
  v_modifier := (0.7 + ((v_game.word_length - 3) * 0.15))
    * greatest(
        1::numeric,
        least(
          3::numeric,
          3 - (2 * v_guess_difference::numeric / greatest(
            1,
            v_min_guesses + 5 - v_min_guesses
          ))
        )
      );
  v_guess_score := pg_catalog.round(
    (v_correct_count * 20 + v_present_count * 10) * v_modifier
  )::integer;
  v_score := v_game.score + v_guess_score;
  v_won := v_guess = v_game.target_word;
  v_lost := not v_won
    and pg_catalog.jsonb_array_length(v_game.guesses) + 1 >= v_game.max_guesses;

  update public.wordle_games
     set guesses = guesses || pg_catalog.jsonb_build_array(
           pg_catalog.jsonb_build_object('word', v_guess, 'feedback', v_feedback, 'score', v_guess_score)
         ),
         status = case when v_won then 'won' when v_lost then 'lost' else 'playing' end,
         score = v_score,
         completed_at = case when v_won or v_lost then now() else null end
   where id = v_game.id;

  if v_guess_score > 0 then
    select s.track_id, t.score_step, t.points_per_score_milestone
      into v_track_id, v_score_step, v_points_per_marker
      from public.user_reward_track_selections as s
      join public.reward_tracks as t on t.id = s.track_id and t.is_active
     where s.user_id = v_user_id
     for share of s, t;

    if v_track_id is not null then
      insert into public.user_reward_track_progress (user_id, track_id, points, last_score_marker)
      values (v_user_id, v_track_id, 0, 0)
      on conflict (user_id, track_id) do nothing;

      select points, score_remainder into v_previous_points, v_score_remainder
        from public.user_reward_track_progress
       where user_id = v_user_id and track_id = v_track_id
       for update;

      v_points_earned := pg_catalog.floor(
        (v_score_remainder + v_guess_score)::numeric / v_score_step
      )::bigint * v_points_per_marker;
      v_new_remainder := pg_catalog.mod(v_score_remainder + v_guess_score, v_score_step);
      v_new_points := v_previous_points + v_points_earned;

      update public.user_reward_track_progress
         set points = v_new_points,
             score_remainder = v_new_remainder,
             last_score_marker = last_score_marker + v_guess_score,
             updated_at = now()
       where user_id = v_user_id and track_id = v_track_id;

      insert into public.user_reward_grants (user_id, milestone_id, track_id, reward_name, reward_payload)
      select v_user_id, m.id, m.track_id, m.name, m.reward_payload
        from public.reward_track_milestones as m
       where m.track_id = v_track_id and m.points_required <= v_new_points
      on conflict (user_id, milestone_id) do nothing;
    end if;
  end if;

  update public.wordle_games
     set applied_track_id = v_track_id, reward_points = v_points_earned
   where id = v_game.id;

  return pg_catalog.jsonb_build_object(
    'guess', v_guess, 'feedback', v_feedback, 'won', v_won, 'lost', v_lost,
    'score', v_score, 'guessScore', v_guess_score,
    'answer', case when v_won or v_lost then v_game.target_word else null end,
    'guessesUsed', pg_catalog.jsonb_array_length(v_game.guesses) + 1,
    'maxGuesses', v_game.max_guesses, 'rewardPoints', v_points_earned
  );
end;
$$;

revoke all on function public.submit_wordle_guess(uuid, text) from public, anon;
grant execute on function public.submit_wordle_guess(uuid, text) to authenticated;
