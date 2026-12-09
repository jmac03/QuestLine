-- The trigger function does nothing until it is attached to the score table.
drop trigger if exists number_roll_players_award_reward_track_points
  on public.number_roll_players;

create trigger number_roll_players_award_reward_track_points
after update of total_score on public.number_roll_players
for each row
when (new.total_score > old.total_score)
execute function public.award_selected_reward_track_points();
