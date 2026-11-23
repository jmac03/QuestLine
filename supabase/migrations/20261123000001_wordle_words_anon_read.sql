grant select on table public.wordle_words to anon;

create policy "wordle_words_read_anon"
on public.wordle_words
for select
to anon
using (true);
