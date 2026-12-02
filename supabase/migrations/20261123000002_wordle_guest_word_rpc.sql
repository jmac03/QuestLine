BEGIN;

CREATE OR REPLACE FUNCTION public.get_wordle_guest_word(
  p_word_length integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_word text;
BEGIN
  IF p_word_length IS NULL OR p_word_length NOT BETWEEN 3 AND 10 THEN
    RAISE EXCEPTION 'Invalid word length';
  END IF;

  SELECT ww.word
    INTO v_word
    FROM public.wordle_words AS ww
   WHERE ww.is_active
     AND char_length(ww.word) = p_word_length
   ORDER BY random()
   LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No words are available for that length';
  END IF;

  RETURN jsonb_build_object('word', v_word, 'wordLength', p_word_length);
END;
$$;

REVOKE ALL PRIVILEGES
  ON FUNCTION public.get_wordle_guest_word(integer)
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE
  ON FUNCTION public.get_wordle_guest_word(integer)
  TO anon, authenticated;

COMMIT;