const supabaseClient = window.questLineSupabase;
const loadingView = document.querySelector('#profile-loading');
const authView = document.querySelector('#profile-auth');
const accountView = document.querySelector('#profile-account');
const authForm = document.querySelector('#profile-auth-form');
const signInButton = document.querySelector('#profile-sign-in');
const message = document.querySelector('#profile-message');
const accountMessage = document.querySelector('#account-message');
const accountEmail = document.querySelector('#profile-account-email');
const masterVolume = document.querySelector('#master-volume');
const masterVolumeValue = document.querySelector('#master-volume-value');
const autoRunInGame = document.querySelector('#auto-run-in-game');
const resetSongsButton = document.querySelector('#reset-songs-button');
const signOutButton = document.querySelector('#sign-out-button');
const musicPlayer = document.querySelector('.music-player');
let activeUser = null;
let authBusy = false;
let musicReady = false;
let redirectingToSignIn = false;

function redirectToSignIn() {
  if (redirectingToSignIn) return;
  redirectingToSignIn = true;
  window.location.replace('index.html?auth=required&next=profile.html');
}

function setMessage(element, text, error = false) {
  element.textContent = text || '';
  element.classList.toggle('is-error', error);
}

function renderAccount(user) {
  activeUser = user || null;
  loadingView.hidden = true;
  authView.hidden = Boolean(activeUser);
  accountView.hidden = !activeUser;
  accountEmail.textContent = activeUser?.email || activeUser?.user_metadata?.email || '';
  masterVolume.disabled = !activeUser || !musicReady;
  autoRunInGame.disabled = !activeUser || !musicReady;
  resetSongsButton.disabled = !activeUser;
  signOutButton.disabled = !activeUser;
  if (musicPlayer) musicPlayer.hidden = !activeUser;
  if (activeUser) {
    setMessage(message, '');
  } else {
    redirectToSignIn();
  }
}

function renderMasterVolume(value = window.questLineMusic?.getMasterVolume?.() ?? 1) {
  const normalized = Math.min(1, Math.max(0, Number(value)));
  masterVolume.value = String(Number.isFinite(normalized) ? normalized : 1);
  masterVolumeValue.textContent = `${Math.round(Number(masterVolume.value) * 100)}%`;
  masterVolume.disabled = !activeUser || !musicReady;
}

function renderAutoRunInGame(value = window.questLineMusic?.getPreferences?.().autoRunInGame ?? false) {
  autoRunInGame.checked = value === true;
  autoRunInGame.disabled = !activeUser || !musicReady;
}

masterVolume.addEventListener('input', () => {
  masterVolumeValue.textContent = `${Math.round(Number(masterVolume.value) * 100)}%`;
});

masterVolume.addEventListener('change', async () => {
  if (!activeUser) return;
  masterVolume.disabled = true;
  try {
    await window.questLineMusic.setMasterVolume(masterVolume.value);
    setMessage(accountMessage, 'Master volume saved.');
  } catch (error) {
    setMessage(accountMessage, error.message || 'Could not save that preference.', true);
    renderMasterVolume();
  } finally { masterVolume.disabled = !activeUser || !musicReady; }
});

autoRunInGame.addEventListener('change', async () => {
  if (!activeUser) return;
  autoRunInGame.disabled = true;
  try {
    await window.questLineMusic.setAutoRunInGame(autoRunInGame.checked);
    setMessage(accountMessage, 'Game music preference saved.');
  } catch (error) {
    setMessage(accountMessage, error.message || 'Could not save that preference.', true);
    renderAutoRunInGame();
  } finally { autoRunInGame.disabled = !activeUser || !musicReady; }
});

resetSongsButton.addEventListener('click', async () => {
  if (!activeUser) return;
  resetSongsButton.disabled = true;
  try {
    await window.questLineMusic.resetPageSongs();
    setMessage(accountMessage, 'All song preferences reset to their defaults.');
  } catch (error) {
    setMessage(accountMessage, error.message || 'Could not reset song preferences.', true);
  } finally { resetSongsButton.disabled = !activeUser; }
});

authForm.addEventListener('submit', async (event) => {
  event.preventDefault();
  if (authBusy) return;
  if (!supabaseClient) return setMessage(message, 'The account service could not load.', true);
  if (!authForm.reportValidity()) return;
  authBusy = true;
  signInButton.disabled = true;
  setMessage(message, 'Signing in...');
  try {
    const { error } = await supabaseClient.auth.signInWithPassword({ email: authForm.elements.email.value.trim(), password: authForm.elements.password.value });
    if (error) setMessage(message, error.message || 'Could not sign in.', true);
    else authForm.elements.password.value = '';
  } catch (error) { setMessage(message, error.message || 'Could not sign in.', true); }
  finally { authBusy = false; signInButton.disabled = false; }
});

signOutButton.addEventListener('click', async () => {
  if (!supabaseClient || !activeUser || authBusy) return;
  authBusy = true; signOutButton.disabled = true; resetSongsButton.disabled = true; autoRunInGame.disabled = true;
  setMessage(accountMessage, 'Signing out...');
  try {
    const { error } = await supabaseClient.auth.signOut();
    if (error) setMessage(accountMessage, error.message || 'Could not sign out.', true);
  } catch (error) { setMessage(accountMessage, error.message || 'Could not sign out.', true); }
  finally { authBusy = false; signOutButton.disabled = !activeUser; resetSongsButton.disabled = !activeUser; autoRunInGame.disabled = !activeUser || !musicReady; }
});

window.addEventListener('questline:music-ready', (event) => {
  musicReady = true;
  renderMasterVolume(event.detail?.masterVolume);
  renderAutoRunInGame(window.questLineMusic?.getPreferences?.().autoRunInGame);
});

// site-ui.js can finish loading the catalog before this script is evaluated.
// Recover that state instead of leaving the preference control disabled.
if (window.questLineMusicReady) {
  musicReady = true;
  renderMasterVolume();
  renderAutoRunInGame();
}

if (supabaseClient) {
  supabaseClient.auth.onAuthStateChange((_event, session) => renderAccount(session?.user || null));
  supabaseClient.auth.getSession().then(({ data, error }) => {
    if (error) throw error;
    renderAccount(data.session?.user || null);
  }).catch((error) => {
    activeUser = null;
    redirectToSignIn();
  });
} else {
  redirectToSignIn();
}
