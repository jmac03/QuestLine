export const user = { id: '11111111-1111-4111-8111-111111111111', email: 'tester@example.com' };
export const track = { id: '22222222-2222-4222-8222-222222222222', slug: 'adventurer', name: 'Adventurer', description: 'Test track' };
export const milestone = { id: '33333333-3333-4333-8333-333333333333', track_id: track.id, points_required: 10, name: 'Song reward', reward_payload: { type: 'song', song_id: 'big-waves' } };

export const mockSupabase = ({ authenticated = true, anonymous = false, energy = 3, rewardPoints = 10, rollError = null, ownedSongId = null } = {}) => `
  (() => {
    const user = ${JSON.stringify(authenticated ? (anonymous ? { ...user, is_anonymous: true } : user) : null)};
    const track = ${JSON.stringify({ ...track, score_step: 1000, points_per_score_milestone: 1 })};
    const milestone = ${JSON.stringify(milestone)};
    const state = { currentEnergy: ${energy}, maxEnergy: 10, totalScore: 120, bestScore: 80, canRoll: ${energy > 0}, recentRolls: [{ roll_value: 17, score_gain: 5, rarity: 'Common', badges: ['close_to_average'] }, ...Array.from({ length: 7 }, (_, index) => ({ roll_value: index + 10, score_gain: 5, rarity: 'Common', badges: [] }))] };
    let rewardPoints = Number(localStorage.getItem('questline-test-reward-points') || ${rewardPoints});
    const auth = {
      getSession: async () => ({ data: { session: user ? { user } : null }, error: null }),
      getUser: async () => ({ data: { user }, error: null }),
      signInWithPassword: async () => ({ data: { user }, error: null }),
      signUp: async () => ({ data: { user }, error: null }),
      signInAnonymously: async () => { window.__mockCalls.push({ type: 'anonymous-sign-in' }); return { data: { user: { id: '99999999-9999-4999-8999-999999999999', is_anonymous: true }, session: { user: { id: '99999999-9999-4999-8999-999999999999', is_anonymous: true } } }, error: null }; },
      signOut: async () => ({ error: null }),
      onAuthStateChange: (callback) => { window.__authCallback = callback; return { data: { subscription: { unsubscribe() {} } } }; },
    };
    const query = (table) => {
      const result = table === 'reward_tracks' ? [track] : table === 'reward_track_milestones' ? [milestone] : table === 'user_reward_track_progress' ? [{ track_id: track.id, points: rewardPoints, score_remainder: 420 }] : table === 'user_reward_track_selections' ? [{ track_id: track.id }] : table === 'user_reward_grants' && ${JSON.stringify(ownedSongId)} ? [{ reward_payload: { type: 'song', song_id: ${JSON.stringify(ownedSongId)} } }] : table === 'wordle_words' ? [{ word: 'abide', is_active: true }, { word: 'crane', is_active: true }, { word: 'cabin', is_active: true }] : [];
      const builder = { select: () => builder, eq: () => builder, range: () => builder, order: () => builder, maybeSingle: async () => ({ data: result[0] || null, error: null }), then: (resolve) => resolve({ data: result, error: null }) };
      return builder;
    };
    window.__mockCalls = [];
    window.supabase = { createClient: () => ({
      auth,
      from: query,
      rpc: async (name, args) => {
        window.__mockCalls.push({ type: 'rpc', name, args });
        if (name === 'get_roll_state') return { data: state, error: null };
        if (name === 'roll_number') {
          if (!args?.p_request_id || !/^[0-9a-f-]{36}$/.test(args.p_request_id)) return { data: null, error: { message: 'p_request_id is required' } };
          if (${JSON.stringify(rollError)}) return { data: null, error: { message: ${JSON.stringify(rollError)} } };
          state.currentEnergy = 2;
          state.totalScore = 135;
          state.bestScore = 95;
          state.recentRolls = [{ roll_value: 42, score_gain: 15, rarity: 'Rare', badges: ['lucky_number'] }];
          rewardPoints += 1;
          localStorage.setItem('questline-test-reward-points', String(rewardPoints));
          return { data: { roll: 42, scoreGain: 15, rarity: 'Rare', badges: ['lucky_number'], canRoll: true, currentEnergy: 2, maxEnergy: 10, totalScore: 135, bestScore: 95 }, error: null };
        }
        if (name === 'complete_typing_round') {
          return { data: {
            requestId: args.p_request_id,
            wpm: 42,
            accuracy: 100,
            score: 42,
            mistakes: args.p_mistakes,
            typedCharacters: args.p_typed_text.length,
            correctCharacters: args.p_typed_text.length,
            rewardTrackId: track.id,
            rewardPoints: rewardPoints,
          }, error: null };
        }
        if (name === 'get_wordle_state') return { data: { activeGame: null }, error: null };
        if (name === 'get_wordle_guest_word') return { data: { word: 'abide', wordLength: args.p_word_length }, error: null };
        if (name === 'start_wordle_game') return { data: { id: '55555555-5555-4555-8555-555555555555', wordLength: args.p_word_length, maxGuesses: args.p_max_guesses, guesses: [] }, error: null };
        if (name === 'submit_wordle_guess') return { data: { guess: args.p_guess, feedback: [...args.p_guess].map((letter, index) => ({ letter, status: index === 0 ? 'correct' : 'absent' })), won: true, lost: false, score: 160, answer: args.p_guess, guessesUsed: 1, maxGuesses: 6 }, error: null };
        if (name === 'claim_wordle_guest_score') return { data: { runId: args.p_run_id, score: args.p_score, alreadyClaimed: false, rewardPoints: args.p_score }, error: null };
        return { data: null, error: null };
      },
      functions: { invoke: async (name, options) => { window.__mockCalls.push({ type: 'function', name, options }); return { data: { grant_id: '44444444-4444-4444-8444-444444444444', song_id: 'big-waves' }, error: null }; } },
    }) };
  })();
`;
