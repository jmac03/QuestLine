// Shared page chrome: the theme-aware favicon and background music controls.
const favicon = document.querySelector('#favicon');

function updateFavicon() {
  if (!favicon) return;

  const rootStyles = getComputedStyle(document.documentElement);
  const faviconSvg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
    <rect width="64" height="64" rx="14" fill="${rootStyles.getPropertyValue('--paper').trim()}"/>
    <text x="7" y="47" fill="${rootStyles.getPropertyValue('--ink').trim()}" font-family="Arial, sans-serif" font-size="39" font-weight="700">Q</text>
    <text x="34" y="38" fill="${rootStyles.getPropertyValue('--blue').trim()}" font-family="Arial, sans-serif" font-size="39" font-weight="700">L</text>
  </svg>`;

  favicon.href = `data:image/svg+xml,${encodeURIComponent(faviconSvg)}`;
}

const musicPage = document.body.dataset.musicPage || 'library';
const musicBuiltInDefault = document.body.dataset.musicDefault || 'big-waves';

function updateProfileNavigation(user) {
  const avatar = document.querySelector('#profile-avatar');
  const name = document.querySelector('#profile-name');
  if (!avatar || !name) return;
  if (!user) {
    avatar.textContent = '?';
    name.textContent = 'Profile';
    return;
  }
  const email = user.email || '';
  const initials = email.split('@')[0]
    .split(/[._-]/)
    .filter(Boolean)
    .slice(0, 2)
    .map((part) => part[0].toUpperCase())
    .join('');
  avatar.textContent = initials || '?';
  name.textContent = 'Profile';
}

function setupMusicPlayer() {
  const audio = document.querySelector('#background-music');
  const toggle = document.querySelector('#music-toggle');
  const volume = document.querySelector('#music-volume');
  const volumeValue = document.querySelector('#music-volume-value');
  if (!audio || !toggle || !volume || !volumeValue) return;

  const savedVolume = Number.parseFloat(localStorage.getItem('questline-music-volume'));
  let isPlaying = false;
  let currentUser = null;
  let availableSongs = [];
  let currentSong = null;
  let masterVolume = 1;
  let musicReady = false;
  let songLoadRequest = 0;
  let musicState = readMusicState();
  let playingBeforeGame = null;
  let gameMusicOverrideActive = false;

  function readMusicState() {
    try {
      const value = JSON.parse(localStorage.getItem('music-player') || 'null');
      return {
        song_id: typeof value?.song_id === 'string' ? value.song_id : null,
        time: Number.isFinite(Number(value?.time)) ? Math.max(0, Number(value.time)) : 0,
        playing: value?.playing !== false,
        'auto-run-in-game': value?.['auto-run-in-game'] === true,
      };
    } catch { return { song_id: null, time: 0, playing: true, 'auto-run-in-game': false }; }
  }

  function saveMusicState(includeTime = false) {
    const next = { ...musicState, song_id: currentSong?.id || musicState.song_id };
    if (includeTime) next.time = Number.isFinite(audio.currentTime) ? Math.max(0, audio.currentTime) : 0;
    musicState = next;
    try { localStorage.setItem('music-player', JSON.stringify(next)); } catch { /* Storage is optional. */ }
  }

  if (Number.isFinite(savedVolume)) volume.value = String(Math.min(1, Math.max(0, savedVolume)));

  const songSelect = document.createElement('select');
  songSelect.className = 'music-song-select';
  songSelect.setAttribute('aria-label', 'Choose music for this page');
  const songLabel = document.createElement('label');
  songLabel.className = 'music-song-control';
  songLabel.append('This page', songSelect);
  volume.parentElement.before(songLabel);

  function updateControls(playing) {
    toggle.setAttribute('aria-pressed', String(playing));
    toggle.setAttribute('aria-label', playing ? 'Pause background music' : 'Play background music');
    toggle.innerHTML = `<span aria-hidden="true">${playing ? 'Ⅱ' : '▶'}</span>`;
  }

  function renderSongs() {
    songSelect.replaceChildren(new Option('Use profile default', ''));
    for (const song of availableSongs) songSelect.append(new Option(song.title, song.id));
    songSelect.value = window.questLineSongs?.getPreferences?.().pages[musicPage] || '';
  }

  function playCurrentSong(song) {
    if (!song || currentSong?.id === song.id) return;
    const wasPlaying = !audio.paused;
    isPlaying = false;
    audio.src = song.audio_url;
    audio.load();
    currentSong = song;
    audio.addEventListener('loadedmetadata', () => {
      const savedTime = musicState.song_id === song.id ? musicState.time : 0;
      if (savedTime > 0 && (!audio.duration || savedTime < audio.duration)) audio.currentTime = savedTime;
    }, { once: true });
    musicState = { ...musicState, song_id: song.id, time: musicState.song_id === song.id ? musicState.time : 0 };
    saveMusicState();
    const title = document.querySelector('.music-title');
    if (title) title.textContent = song.title;
    if (wasPlaying) playMusic();
  }

  function resolveSong() {
    return availableSongs.find((song) => song.id === musicState.song_id)
      || window.questLineSongs?.resolveSong?.(availableSongs, musicPage, musicBuiltInDefault) || availableSongs[0];
  }

  async function loadSongs(user) {
    const request = ++songLoadRequest;
    currentUser = user;
    await window.questLineSongs?.loadPreferences?.(user);
    musicState['auto-run-in-game'] = window.questLineSongs?.getPreferences?.().autoRunInGame === true;
    saveMusicState();
    masterVolume = window.questLineSongs?.getPreferences?.().masterVolume ?? 1;
    updateVolume();
    const songs = await (window.questLineSongs?.listAvailable?.() || []);
    if (request !== songLoadRequest) return;
    availableSongs = songs;
    renderSongs();
    playCurrentSong(resolveSong());
    musicReady = true;
    window.questLineMusicReady = true;
    window.dispatchEvent(new CustomEvent('questline:music-ready', { detail: { songs: availableSongs, user, masterVolume } }));
    if (musicState.playing || gameMusicOverrideActive) {
      playMusic({ persist: !gameMusicOverrideActive });
    }
  }

  function updateVolume() {
    const value = Math.min(1, Math.max(0, Number(volume.value)));
    const totalVolume = Math.min(1, Math.max(0, value * masterVolume));
    audio.volume = Number.isFinite(totalVolume) ? totalVolume : 0;
    volumeValue.textContent = `${Math.round(value * 100)}%`;
    localStorage.setItem('questline-music-volume', String(value));
  }

  function playMusic({ persist = true } = {}) {
    if (!musicReady || isPlaying) return;

    audio.play().then(() => {
      isPlaying = true;
      if (persist) {
        musicState.playing = true;
        saveMusicState();
      }
      updateControls(true);
    }).catch(() => updateControls(false));
  }

  volume.addEventListener('input', updateVolume);
  toggle.addEventListener('click', () => {
    if (audio.paused) {
      playMusic();
      return;
    }

    audio.pause();
    isPlaying = false;
    musicState.playing = false;
    saveMusicState();
    updateControls(false);
  });

  songSelect.addEventListener('change', () => {
    const chosenSong = availableSongs.find((song) => song.id === songSelect.value);
    if (!currentUser && chosenSong && !chosenSong.is_default) {
      songSelect.value = '';
      return;
    }
    window.questLineSongs.setPageSong(musicPage, chosenSong?.id || null)
      .then(() => playCurrentSong(chosenSong || window.questLineSongs.resolveSong(availableSongs, musicPage, musicBuiltInDefault)))
      .catch((error) => console.error('Could not save page music preference.', error));
  });

  updateVolume();
  updateControls(musicState.playing);
  window.addEventListener('pagehide', () => saveMusicState(true));
  window.addEventListener('beforeunload', () => saveMusicState(true));
  window.addEventListener('questline:game-started', () => {
    if (!window.questLineSongs?.getPreferences?.()['autoRunInGame']) return;
    if (gameMusicOverrideActive) return;
    gameMusicOverrideActive = true;
    playingBeforeGame = musicState.playing;
    playMusic({ persist: false });
  });
  window.addEventListener('questline:game-finished', () => {
    if (!gameMusicOverrideActive) return;
    gameMusicOverrideActive = false;
    const shouldResume = playingBeforeGame === true;
    if (shouldResume) playMusic({ persist: false });
    else { audio.pause(); isPlaying = false; updateControls(false); }
    playingBeforeGame = null;
  });
  if (window.questLineSupabase) {
    window.questLineSupabase.auth.onAuthStateChange((_event, session) => {
      updateProfileNavigation(session?.user || null);
      loadSongs(session?.user || null).catch((error) => console.error('Could not load background music.', error));
    });
    window.questLineSupabase.auth.getSession()
      .then(({ data, error }) => {
        if (error) throw error;
        updateProfileNavigation(data.session?.user || null);
        return loadSongs(data.session?.user || null);
      })
      .catch((error) => console.error('Could not load background music preferences.', error));
  } else {
    updateProfileNavigation(null);
    loadSongs(null).catch((error) => console.error('Could not load background music.', error));
  }

  window.questLineMusic = {
    getAvailableSongs: () => [...availableSongs],
    getPreferences: () => window.questLineSongs?.getPreferences?.() || { pages: {}, masterVolume: 1, autoRunInGame: false },
    getMasterVolume: () => masterVolume,
    async resetPageSongs() {
      if (!currentUser) throw new Error('Sign in to reset your music preferences.');
      await window.questLineSongs.resetAllPreferences();
      songSelect.value = '';
      playCurrentSong(window.questLineSongs.resolveSong(availableSongs, musicPage, musicBuiltInDefault));
    },
    async setMasterVolume(value) {
      const nextVolume = Math.min(1, Math.max(0, Number(value)));
      if (!Number.isFinite(nextVolume)) throw new Error('Volume must be a number between 0 and 1.');
      await window.questLineSongs.setMasterVolume(nextVolume);
      masterVolume = nextVolume;
      updateVolume();
      return nextVolume;
    },
    getMusicState: () => ({ ...musicState }),
    setAutoRunInGame(value) {
      musicState['auto-run-in-game'] = value === true;
      saveMusicState();
    },
  };

  // profile.js is loaded after this script on the profile page. If music
  // finished loading before profile.js registered its event listener, expose
  // the ready state so the profile controls can initialize immediately.
  if (musicReady) window.questLineMusicReady = true;
}

window.questLineUI = { updateFavicon };
updateFavicon();
setupMusicPlayer();
