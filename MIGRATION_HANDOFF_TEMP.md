# QuestLine Supabase migration handoff

This is a descriptive inventory of every SQL migration currently in `supabase/migrations`, in execution order. It is intended to be pasted into another AI for review. It describes intended effects; it is not a replacement for inspecting the SQL.

## Important deployment context

- These migrations assume Supabase Auth already exists.
- Several migrations replace functions created by earlier migrations. They must run in filename/timestamp order.
- `20261109000001_consolidated.sql` intentionally preserves the existing Number Roll tables and RPC implementation rather than recreating them.
- The 25 large Wordle dictionary migrations contain literal `Warning: truncated output...` marker lines in the repository. Their intended purpose is clear—bulk inserts into `public.wordle_words`—but their exact word lists are not complete in the current source files.
- The three `20261208...` migrations are later local changes: complete Number Roll history, 4x Type Sprint scoring, and default-track backfill.

## 1. `20261102165801_remote_schema.sql`

Purpose: reconcile the existing remote schema and lock down client permissions.

Tables and triggers:

- Removes duplicate Auth signup triggers `users_auth_signup_set_username` and `create_public_user_after_auth_signup`.
- Creates/replaces `public.handle_new_auth_user()` as a `SECURITY DEFINER` Auth signup trigger function.
- On signup, derives a username from metadata (`username`, `name`) or email, links an existing unlinked `public.users` row with the same email when possible, otherwise inserts/updates `public.users` for the new Auth user.
- Creates one `create_public_user_after_auth_signup` trigger on `auth.users`.
- Revokes public/anonymous/authenticated/service-role execution on the signup helper.

Permissions:

- Revokes all privileges from clients on reward-track/account tables, including `reward_tracks`, `reward_track_milestones`, `user_reward_grants`, `user_reward_track_progress`, `user_reward_track_selection_history`, `user_reward_track_selections`, and `users`.
- Grants authenticated users read-only `SELECT` on reward catalog and account-owned reward/progress/history tables.
- Removes client access to the `User_id_seq` sequence.
- Grants authenticated and service-role execution for `get_roll_state()`, `roll_number(uuid)`, and `select_reward_track(uuid)`.
- Restricts `grant_song_reward(...)` to service role.
- Restricts server-only energy grant helpers to service role.

This migration does not create the Number Roll tables; it assumes they already exist remotely.

## 2. `20261109000001_consolidated.sql`

Purpose: consolidate reward security and add the Type Sprint database model while preserving Number Roll.

Reward helper:

- Drops the old four-argument `public.grant_song_reward` signature.
- Creates a five-argument `grant_song_reward(user_id, track_id, reward_name, song_id, milestone_id)` helper.
- Validates all required inputs and verifies that the milestone belongs to the supplied track.
- Inserts a song grant and returns its UUID.
- Revokes client execution and grants execution only to service role.

Reward tables:

- Enables row-level security on account-owned reward tables.
- Revokes anonymous/public write access and authenticated `INSERT`, `UPDATE`, and `DELETE` access.
- Grants authenticated read access to reward grants, progress, and selected-track rows.

Type Sprint table `public.typing_sprint_rounds`:

- Creates the table if absent.
- Stores the authenticated user, idempotency `request_id`, duration, prompt pack, prompt, typed text, elapsed time, typed/correct character counts, WPM, accuracy, score, applied reward track, reward points, and creation time.
- Adds validation constraints for supported durations, prompt/text lengths, nonnegative timing/counts, WPM, accuracy, and score.
- Adds a unique `(user_id, request_id)` constraint for retry idempotency.
- Adds an index on `(user_id, created_at desc)`.
- Enables RLS, blocks direct client table access, grants authenticated read access, and adds an own-row read policy.

Type Sprint RPC `public.complete_typing_round(...)`:

- Requires authentication and validates the request, duration, prompt pack, prompt, typed text, and elapsed time.
- Uses the request UUID to return the existing result on retries instead of inserting a duplicate.
- Calculates correct characters, accuracy, WPM, and the initial server score.
- Saves the round and, when a reward track is selected, applies the score to `user_reward_track_progress` and grants reached milestones.
- Returns request ID, WPM, accuracy, score, typed/correct character counts, reward-track ID, and reward points.

Number Roll:

- Explicitly does not recreate or alter Number Roll tables/functions, preserving balances, energy regeneration, `energy_regen_at`, and roll history.

## 3. `20261109000002_typing_sprint_reward_points.sql`

Table: `public.typing_sprint_rounds`.

- Backfills `reward_points = score` for existing rounds.
- Makes `reward_points` non-null.
- Adds a check constraint requiring `reward_points = score`.
- Documents that `reward_points` is the per-run contribution; cumulative track points remain in `user_reward_track_progress.points`.
- Replaces `complete_typing_round` so new results consistently persist the score as reward points and apply it to reward-track progress.

## 4. `20261109000003_typing_sprint_client_score.sql`

Table:

- Replaces the original score constraint with `score >= 0 AND score <= wpm`.

RPC:

- Replaces the older five-argument/legacy client-score function signature with the seven-argument function including `p_client_score`.
- Recomputes the submitted text's WPM and accuracy server-side.
- Accepts the client score only up to the server-calculated WPM ceiling.
- Persists the trusted bounded score and applies it to selected reward-track progress.
- Reasserts authenticated/service-role execution permissions.

## 5. `20261111000001_typing_sprint_mistakes.sql`

Table: `public.typing_sprint_rounds`.

- Adds a non-null `mistakes` integer column with default `0`.
- Backfills null mistakes to zero.
- Adds a `0..10000` mistakes check constraint.

RPC:

- Replaces `complete_typing_round` with the `p_mistakes` parameter.
- Counts correct characters, calculates raw accuracy and WPM, and calculates score as:

  `max(0, round(WPM * accuracy / 100) - mistakes * 2)`

- Stores mistakes and applies the score to the selected reward track.
- Keeps idempotent request handling and milestone grants.
- Grants execution to authenticated users and service role.
- Documents that mistakes are client-reported incorrect character entries used as a score penalty.

## 6. `20261111000002_wordle.sql`

Table `public.wordle_words`:

- Creates a word-bank table with lowercase alphabetic primary-key words, active flag, and creation timestamp.
- Inserts the initial curated, family-friendly word set.
- Enables RLS and blocks direct client access.

Table `public.wordle_games`:

- Creates per-user game state with game UUID, user, word length, target word, max guesses, guesses JSON, status, score, reward points, and timestamps.
- Adds constraints for word length, guess limits, valid status, and nonnegative scoring.
- Adds a user/created index.
- Enables RLS and restricts rows to the owning user.

RPC `get_wordle_state()`:

- Requires authentication and returns the active game for the current user, or an empty active-game state.

RPC `start_wordle_game(word_length, max_guesses)`:

- Requires authentication, validates settings, chooses a valid active word, creates/reuses the user's active game, and returns game state.

RPC `submit_wordle_guess(game_id, guess)`:

- Requires authentication and ownership of the active game.
- Validates guess length and active-game status.
- Computes per-letter feedback, win/loss state, score, and reward-track contribution.
- Updates the game and returns feedback/result data.

Client table access is revoked; authenticated execution is granted only for the RPCs.

## 7. `20261113000001_wordle_debug.sql`

- Adds/replaces `get_wordle_state(p_debug boolean)`.
- Keeps normal state behavior but, when debug is requested, exposes additional server-side game/debug information for authenticated users.
- Revokes anonymous/public execution and grants authenticated execution for the boolean-signature function.

## 8. `20261113000002_wordle_wordbank_expansion.sql`

- Inserts a larger curated set of short and common Letter Hunt words into `public.wordle_words`.
- Uses conflict-safe insertion so existing words do not fail the migration.
- Does not change table structure or scoring.

## 9–34. Wordle dictionary migrations

Files:

- `20261113000003_wordle_dictionary_01.sql`
- `20261113000004_wordle_dictionary_02.sql`
- `20261113000005_wordle_dictionary_03.sql`
- `20261113000006_wordle_dictionary_04.sql`
- `20261113000007_wordle_dictionary_05.sql`
- `20261113000008_wordle_dictionary_06.sql`
- `20261113000009_wordle_dictionary_07.sql`
- `20261113000010_wordle_dictionary_08.sql`
- `20261113000011_wordle_dictionary_09.sql`
- `20261113000012_wordle_dictionary_10.sql`
- `20261113000013_wordle_dictionary_11.sql`
- `20261113000014_wordle_dictionary_12.sql`
- `20261113000015_wordle_dictionary_13.sql`
- `20261113000016_wordle_dictionary_14.sql`
- `20261113000017_wordle_dictionary_15.sql`
- `20261113000018_wordle_dictionary_16.sql`
- `20261113000019_wordle_dictionary_17.sql`
- `20261113000020_wordle_dictionary_18.sql`
- `20261113000021_wordle_dictionary_19.sql`
- `20261113000022_wordle_dictionary_20.sql`
- `20261113000023_wordle_dictionary_21.sql`
- `20261113000024_wordle_dictionary_22.sql`
- `20261113000025_wordle_dictionary_23.sql`
- `20261113000026_wordle_dictionary_24.sql`
- `20261113000027_wordle_dictionary_25.sql`
- `20261113000028_wordle_dictionary_26.sql`

Collective purpose:

- Bulk insert the ranked English dictionary into `public.wordle_words`.
- Words are intended to be lowercase alphabetic entries of length 3–10.
- Exact matches from the configured profanity list were excluded when the source bank was prepared.
- The files divide the dictionary into chunks so migrations remain manageable.
- They do not alter schema, scoring, game state, RLS, or RPCs; they only add word rows.
- The repository versions currently contain literal truncation-marker lines in 25 of these files, so another AI should treat the word lists as incomplete until regenerated from a clean source such as `wordle_new_words.csv` or the original ranked dictionary.

## 35. `20261118000001_wordle_guest_scores.sql`

Table `public.wordle_guest_score_claims`:

- Creates a table keyed by a guest run UUID.
- Stores the claiming authenticated user, claimed score, and creation time.
- Cascades deletion when the Auth user is deleted.
- Validates scores between 0 and 1000.
- Enables RLS and blocks direct client table access.

Other changes:

- Adds a unique index on `(user_id, milestone_id)` in `user_reward_grants` for safe duplicate-free reward grants.

RPC `claim_wordle_guest_score(run_id, score)`:

- Requires authentication.
- Ensures one claim per guest run UUID.
- Records the claim and applies the score to the authenticated user's selected reward track.
- Grants any milestones reached by the resulting points.
- Revokes public/anonymous execution and grants authenticated execution.

## 36. `20261123000001_wordle_words_anon_read.sql`

Table `public.wordle_words`:

- Grants anonymous `SELECT` access.
- Adds an anonymous read policy allowing all rows through RLS.

This enables guest word selection/validation reads while keeping writes blocked.

## 37. `20261123000002_wordle_guest_word_rpc.sql`

RPC `get_wordle_guest_word(word_length)`:

- Creates/replaces an anonymous-safe guest-word RPC.
- Validates requested length between 3 and 10.
- Selects an active word matching the requested length, preferring words marked for demo/common use when available.
- Returns the selected word or raises an unavailable-word error.
- Revokes broad privileges and grants execution to anonymous users as intended for guest play.

## 38. `20261202000001_wordle_demo_common_words.sql`

Table `public.wordle_words`:

- Adds non-null `is_demo_common boolean default false`.
- Adds an index by word length for active demo-common words.
- Clears previous demo flags and marks a curated common-word set.
- Leaves the full dictionary available for authenticated games while keeping guest/demo selection predictable.

RPC:

- Replaces `get_wordle_guest_word` to select only from the demo-common subset for guest play, with validation and safe error handling.
- Reasserts anonymous execution and the required table/policy permissions.

## 39. `20261202000002_default_reward_track_on_signup.sql`

Function `public.handle_new_auth_user()`:

- Extends the Auth signup trigger so every new account receives a reward-track selection automatically.
- Prefers an active track with slug `test`, then `adventurer`, then any active track whose name contains `test`, then the first active track as fallback.
- Inserts into `user_reward_track_selections` only when the user has no existing selection.
- Preserves existing user/profile linking and username behavior.
- This means a new user can earn reward progress without first visiting the Rewards page.

## 40. `20261202000003_wordle_letter_scoring.sql`

Table `public.wordle_guest_score_claims`:

- Raises the allowed guest-claim score range from 0–1000 to 0–5000.

RPC `submit_wordle_guess(game_id, guess)`:

- Replaces guess scoring so every submitted guess can award points, including non-winning guesses.
- Correctly placed letters are worth twice as much as misplaced matching letters.
- Updates cumulative game score and applies positive score to selected reward-track progress.
- Preserves ownership, active-game validation, feedback, and reward grants.
- Reasserts authenticated execution and blocks anonymous execution for this authenticated game RPC.

## 41. `20261202000004_wordle_guess_limits.sql`

RPC `start_wordle_game(word_length, max_guesses)`:

- Replaces caller-selected guess limits with a word-length-proportional limit.
- Minimum guesses are `ceil(75% of word length)`, never below 3.
- Maximum guesses are minimum plus five.
- Keeps authentication, target selection, active-game behavior, and returned game state.

## 42. `20261208000001_number_roll_complete_history.sql`

RPC `get_roll_state()`:

- Preserves authentication, player-row creation, energy regeneration, current/max energy, totals, and best score.
- Changes roll-history retrieval from the newest five rows to every `public.number_rolls` row belonging to the authenticated user.
- Returns all history ordered newest first in `recentRolls`.
- Does not expose direct table access or alter Number Roll scoring.

## 43. `20261208000002_typing_sprint_score_multiplier.sql`

Table `public.typing_sprint_rounds`:

- Replaces the score ceiling of `score <= wpm` with `score <= wpm * 4`.

RPC `complete_typing_round(...)`:

- Preserves validation, idempotency, correct-character calculation, raw accuracy, WPM, persistence, and reward-track updates.
- Changes scoring to:

  `max(0, round(WPM * accuracy / 100) - mistakes * 2) * 4`

- Returns and stores the 4x score as both `score` and `reward_points`.
- Reasserts authenticated/service-role execution.

The browser Type Sprint calculation was updated to use the same 4x formula for the immediate result screen; the database remains authoritative.

## 44. `20261208000003_backfill_default_reward_track.sql`

Existing accounts:

- Finds the same preferred active test/adventurer track used by the signup trigger.
- Inserts that track into `user_reward_track_selections` for every Auth user who has no selection.
- Does not modify any user who already selected a track.
- Ensures old accounts also earn points toward a track without opening the Rewards page.

## Overall table map

- `public.users`: Auth signup/profile linkage and username initialization.
- `public.reward_tracks`: read by reward/game RPCs; active tracks determine selectable/default tracks.
- `public.reward_track_milestones`: read by reward/game RPCs; reached milestones generate grants.
- `public.user_reward_track_selections`: stores each user's active reward track; defaulted at signup and backfilled for missing existing selections.
- `public.user_reward_track_progress`: cumulative reward-track points, score remainder, and score marker; updated by Type Sprint, Number Roll's existing RPCs, and Letter Hunt scoring/claims.
- `public.user_reward_grants`: earned milestone rewards; protected by ownership/security rules and unique user/milestone identity.
- `public.typing_sprint_rounds`: authoritative Type Sprint run records and per-run score/reward contribution.
- `public.number_roll_players`: existing Number Roll energy/score state; preserved by the migrations except for reads through the complete-history RPC.
- `public.number_rolls`: existing private Number Roll history; complete-history RPC returns all rows for the current user.
- `public.wordle_words`: active Letter Hunt dictionary, including demo-common classification.
- `public.wordle_games`: authenticated Letter Hunt game state, feedback, status, and score.
- `public.wordle_guest_score_claims`: one-time claims that transfer guest Letter Hunt scores to authenticated users.
