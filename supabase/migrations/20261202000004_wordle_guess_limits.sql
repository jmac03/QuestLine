-- Keep guess limits proportional to word length.
-- Minimum: ceil(75% of the word length), never below 3.
-- Maximum: minimum plus five.

create or replace function public.start_wordle_game(
  p_word_length integer,
  p_max_guesses integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_game public.wordle_games%rowtype;
  v_word text;
  v_min_guesses integer;
  v_max_guesses integer;
begin
  if v_user_id is null then
    raise exception 'Authentication is required';
  end if;

  if p_word_length is null or p_word_length not between 3 and 10 then
    raise exception 'Invalid word length';
  end if;

  v_min_guesses := greatest(3, ceil(p_word_length * 0.75)::integer);
  v_max_guesses := v_min_guesses + 5;
  if p_max_guesses is null or p_max_guesses not between v_min_guesses and v_max_guesses then
    raise exception 'Guess limit for % letters must be between % and %', p_word_length, v_min_guesses, v_max_guesses;
  end if;

  select word into v_word
    from public.wordle_words
   where is_active and char_length(word) = p_word_length
   order by random() limit 1;

  if v_word is null then
    raise exception 'No words are available for that length';
  end if;

  insert into public.wordle_games (user_id, word_length, max_guesses, target_word)
  values (v_user_id, p_word_length, p_max_guesses, v_word)
  returning * into v_game;

  return jsonb_build_object(
    'id', v_game.id, 'wordLength', v_game.word_length,
    'maxGuesses', v_game.max_guesses, 'guesses', v_game.guesses
  );
end;
$$;
