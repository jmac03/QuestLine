// Displays milestone progress after a game completes. Detailed progress lives on Rewards.
window.questLineRewardProgress = {
  async show(user, container) {
    if (!user || !container || !window.questLineSupabase) return;
    try {
      const client = window.questLineSupabase;
      const [selection, tracks, progressRows] = await Promise.all([
        client.from('user_reward_track_selections').select('track_id').eq('user_id', user.id).maybeSingle(),
        client.from('reward_tracks').select('id, name, score_step').eq('is_active', true),
        client.from('user_reward_track_progress').select('track_id, score_remainder').eq('user_id', user.id),
      ]);
      for (const result of [selection, tracks, progressRows]) if (result.error) throw result.error;
      const track = (tracks.data || []).find((item) => item.id === selection.data?.track_id);
      if (!track) return;
      const scoreStep = Math.max(0, Number(track.score_step) || 0);
      const scoreRemainder = Math.max(0, Number((progressRows.data || []).find((item) => item.track_id === track.id)?.score_remainder) || 0);
      const pointsUntilNextMilestone = scoreStep ? Math.max(0, scoreStep - scoreRemainder) : 0;
      const percent = scoreStep ? Math.min(100, Math.max(0, (scoreRemainder / scoreStep) * 100)) : 0;
      container.hidden = false;
      const label = container.querySelector('#game-reward-progress-label');
      const bar = container.querySelector('.completion-progress-bar');
      const fill = container.querySelector('#game-reward-progress-fill');
      label.textContent = `${pointsUntilNextMilestone.toLocaleString()} points until the next milestone`;
      fill.style.width = `${percent}%`;
      bar.setAttribute('aria-valuenow', String(Math.round(percent)));
    } catch {
      container.hidden = true;
    }
  },
};
