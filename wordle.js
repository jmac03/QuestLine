(() => {
  const supabase = window.questLineSupabase;
  const game = document.querySelector('#wordle-game');
  if (!game) return;
  const $ = (selector) => document.querySelector(selector);
  const lengthSelect = $('#word-length'); const guessesSelect = $('#max-guesses');
  const setup = $('#setup-panel'); const play = $('#play-panel'); const result = $('#result-panel');
  const loginRequired = $('#login-required');
  const debugMode = new URLSearchParams(window.location.search).get('debug') === '1'; const debugPanel = $('#wordle-debug');
  const guestRunKey = 'questline-wordle-latest-run'; const localScoreKey = 'questline-wordle-local-score';
  let authenticated = false; let activeUser = null; let gameId = null; let wordLength = 5; let maxGuesses = 5; let currentGuesses = [];
  let guestTarget = null; let guestRunId = null; let guestCompleted = false;
  const modifier = (length) => 0.7 + ((Number(length) - 3) * .15);
  const guessRange = (length) => {
    const minimum = Math.max(6, Number(length));
    return { minimum, maximum: minimum + 5 };
  };
  const guessModifier = (guesses, length = wordLength) => {
    const { minimum, maximum } = guessRange(length);
    const extraGuesses = Math.max(0, Number(guesses) - minimum);
    const availableExtraGuesses = Math.max(1, maximum - minimum);
    return Math.max(1, Math.min(3, 3 - (2 * extraGuesses / availableExtraGuesses))).toFixed(2);
  };
  const updateSettingLabels = () => {
    $('#word-length-value').textContent = `${lengthSelect.value} letters`;
    $('#max-guesses-value').textContent = `${guessesSelect.value} guesses`;
  };
  const updateGuessOptions = (length, preferred = null) => {
    const { minimum, maximum } = guessRange(length);
    const current = Number(preferred ?? guessesSelect.value);
    guessesSelect.min = String(minimum);
    guessesSelect.max = String(maximum);
    const selected = Math.min(maximum, Math.max(minimum, current));
    guessesSelect.value = String(selected);
    updateSettingLabels();
  };
  updateGuessOptions(lengthSelect.value, 5);
  const setStatus = (message, error = false) => { $('#wordle-status').textContent = message; $('#wordle-status').classList.toggle('is-error', error); if (error && debugMode) setDebug('Validation', JSON.stringify({ message, guess: $('#guess-input')?.value?.trim().toLowerCase() || '', wordLength })); };
  const setDebug = (label, value) => { if (!debugMode) return; debugPanel.hidden = false; let field = debugPanel.querySelector(`[data-debug-label="${label}"]`); if (!field) { field = document.createElement('span'); field.dataset.debugLabel = label; field.innerHTML = `${label}: <code></code>`; debugPanel.append(field); } field.querySelector('code').textContent = String(value); };
  const recordServerResponse = (name, response, dataCount = null) => { if (!debugMode) return; const error = response?.error ? response.error.message || response.error : null; setDebug('Server response', JSON.stringify({ name, status: response?.status ?? null, statusText: response?.statusText ?? null, dataCount, error })); };
  const updateDebug = (data, status = 'playing', guessesUsed = currentGuesses.length) => { if (!debugMode) return; debugPanel.hidden = false; $('#debug-target').textContent = data.debugTarget || guestTarget || $('#debug-target').textContent || 'unavailable'; $('#debug-game-id').textContent = data.id || gameId || '—'; $('#debug-status').textContent = data.debugStatus || status; $('#debug-guesses-used').textContent = data.debugGuessesUsed ?? guessesUsed; };
  const updateModifier = () => { const combined = Number(modifier(lengthSelect.value)) * Number(guessModifier(guessesSelect.value, lengthSelect.value)); $('#modifier-value').textContent = `${(Math.round((combined + Number.EPSILON) * 100) / 100).toFixed(2)}×`; };
  const renderBoard = (guesses = []) => { const board = $('#board'); board.style.setProperty('--word-length', wordLength); board.replaceChildren(); for (let row = 0; row < maxGuesses; row += 1) { const item = guesses[row]; const rowEl = document.createElement('div'); rowEl.className = 'board-row'; for (let i = 0; i < wordLength; i += 1) { const tile = document.createElement('div'); tile.className = 'tile'; tile.textContent = item?.word?.[i] || ''; if (item?.feedback?.[i]) tile.classList.add(item.feedback[i].status); rowEl.append(tile); } board.append(rowEl); } $('#guess-count').textContent = `${guesses.length} / ${maxGuesses}`; };
  const enterGame = (data) => { gameId = data.id; wordLength = data.wordLength; maxGuesses = data.maxGuesses; currentGuesses = data.guesses || []; lengthSelect.value = wordLength; updateGuessOptions(wordLength, maxGuesses); setup.hidden = true; result.hidden = true; play.hidden = false; $('#guess-input').maxLength = wordLength; updateDebug(data); renderBoard(currentGuesses); window.dispatchEvent(new CustomEvent('questline:game-started')); $('#guess-input').focus(); };
  const rpc = async (name, args) => { if (!supabase) throw new Error('The game service is unavailable.'); const response = await supabase.rpc(name, args); recordServerResponse(name, response, response.data ? 1 : 0); if (response.error) throw new Error(response.error.message); return response.data; };
  const makeId = () => crypto.randomUUID ? crypto.randomUUID() : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (character) => { const random = Math.random() * 16 | 0; const value = character === 'x' ? random : (random & 0x3 | 0x8); return value.toString(16); });
  const saveGuestRun = (run) => localStorage.setItem(guestRunKey, JSON.stringify(run));
  const readGuestRun = () => { try { const run = JSON.parse(localStorage.getItem(guestRunKey) || 'null'); return run?.version === 1 ? run : null; } catch { return null; } };
  const scoreMultiplier = () => Number(modifier(wordLength)) * Number(guessModifier(maxGuesses));
  const scoreForFeedback = (feedback) => Math.round((feedback.filter((item) => item.status === 'correct').length * 20 + feedback.filter((item) => item.status === 'present').length * 10) * scoreMultiplier());
  const feedbackFor = (guess, target) => { const statuses = Array(wordLength).fill('absent'); const remaining = target.split(''); [...guess].forEach((letter, index) => { if (letter === target[index]) { statuses[index] = 'correct'; remaining[index] = '#'; } }); [...guess].forEach((letter, index) => { if (statuses[index] !== 'correct') { const found = remaining.indexOf(letter); if (found >= 0) { statuses[index] = 'present'; remaining[found] = '#'; } } }); return [...guess].map((letter, index) => ({ letter, status: statuses[index] })); };
  const startGuest = async () => { const selectedLength = Number(lengthSelect.value); const selectedGuesses = Number(guessesSelect.value); const started = await rpc('get_wordle_guest_word', { p_word_length: selectedLength }); wordLength = started.wordLength; maxGuesses = selectedGuesses; guestRunId = makeId(); guestTarget = started.word; guestCompleted = false; enterGame({ id: guestRunId, wordLength, maxGuesses, guesses: [], debugTarget: guestTarget }); setStatus('Playing as a guest. Sign in after the game to add this score to your rewards.'); };
  const start = async () => { $('#start-button').disabled = true; try { if (!authenticated) { await startGuest(); return; } const started = await rpc('start_wordle_game', { p_word_length: Number(lengthSelect.value), p_max_guesses: Number(guessesSelect.value) }); if (debugMode) { const state = await rpc('get_wordle_state', { p_debug: true }); enterGame({ ...started, ...(state.activeGame || {}) }); } else enterGame(started); } catch (error) { setStatus(error.message, true); } finally { $('#start-button').disabled = false; } };
  const completeGuestRun = async (score) => { const run = readGuestRun(); if (!run || run.submittedUserId || !authenticated) return; try { const data = await rpc('claim_wordle_guest_score', { p_run_id: run.runId, p_score: score }); saveGuestRun({ ...run, submittedUserId: 'claimed', serverResult: data }); setStatus('Score saved to your account and reward track.'); } catch (error) { setStatus('Your local score is safe. Sign in again to sync it.', true); } };
  const finish = (data) => { play.hidden = true; result.hidden = false; $('#result-title').textContent = data.won ? 'Solved.' : 'Out of guesses.'; $('#result-summary').textContent = data.won ? 'A clean solve. Your score reflects the word and the guesses you saved.' : 'The word was still waiting for you.'; $('#result-score').textContent = data.score; $('#result-answer').textContent = data.answer; $('#result-attempts').textContent = `${data.guessesUsed} guesses`; void window.questLineRewardProgress?.show(activeUser, $('#game-reward-progress')); window.dispatchEvent(new CustomEvent('questline:game-finished')); };
  $('#start-button').addEventListener('click', start); lengthSelect.addEventListener('input', () => { updateGuessOptions(lengthSelect.value); updateModifier(); }); guessesSelect.addEventListener('input', () => { updateSettingLabels(); updateModifier(); }); updateModifier();
  $('#guess-form').addEventListener('submit', async (event) => { event.preventDefault(); const input = $('#guess-input'); const guess = input.value.trim().toLowerCase(); if (!guess) return; input.disabled = true; try { let data; if (guestTarget) { if (guess.length !== wordLength || !/^[a-z]+$/.test(guess)) throw new Error(`Enter a ${wordLength}-letter word`); if (currentGuesses.some((item) => item.word === guess)) throw new Error('You already tried that word'); const won = guess === guestTarget; const guessesUsed = currentGuesses.length + 1; const lost = !won && guessesUsed >= maxGuesses; const feedback = feedbackFor(guess, guestTarget); const guessScore = scoreForFeedback(feedback); const previousScore = currentGuesses.reduce((total, item) => total + (item.score || 0), 0); data = { guess, feedback, won, lost, score: previousScore + guessScore, guessScore, answer: won || lost ? guestTarget : null, guessesUsed }; } else data = await rpc('submit_wordle_guess', { p_game_id: gameId, p_guess: guess }); currentGuesses.push({ word: data.guess, feedback: data.feedback, score: data.guessScore }); renderBoard(currentGuesses); input.value = ''; updateDebug({ debugTarget: $('#debug-target').textContent, id: gameId }, data.won ? 'won' : (data.lost ? 'lost' : 'playing'), data.guessesUsed); if (data.won || data.lost) { if (guestTarget && !guestCompleted) { guestCompleted = true; saveGuestRun({ version: 1, runId: guestRunId, score: data.score, completed: true, submittedUserId: null }); localStorage.setItem(localScoreKey, String(Math.max(Number(localStorage.getItem(localScoreKey) || 0), data.score))); } finish(data); if (guestTarget) void completeGuestRun(data.score); } else setStatus('Good guess. Keep going.'); } catch (error) { setStatus(error.message, true); } finally { input.disabled = false; input.focus(); } });
  const reset = () => { guestTarget = null; guestCompleted = false; result.hidden = true; play.hidden = true; setup.hidden = false; setStatus('Good luck.'); }; $('#again-button').addEventListener('click', start); $('#change-settings-button').addEventListener('click', reset);
  const onAuth = (session) => {
    activeUser = session?.user || null;
    authenticated = Boolean(activeUser);
    loginRequired.hidden = authenticated;
    if (authenticated) {
      const run = readGuestRun();
      if (run?.completed && !run.submittedUserId) void completeGuestRun(run.score);
    }
  };
  (async () => { const { data: sessionData } = supabase ? await supabase.auth.getSession() : { data: { session: null } }; onAuth(sessionData.session); game.hidden = false; if (supabase) supabase.auth.onAuthStateChange((_event, session) => onAuth(session)); })();
})();
