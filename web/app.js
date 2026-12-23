import { resolveGameRules, summarizeRules, openRules, gamePiece } from './rules-ui.js';
import { applyPrefs, loadPrefs, savePrefs, openSettings, confirmChoice, element, tableMenu, bindDialogBackdrop, blurPointerFocus, focusIfKeyboard, openModalDialog } from './settings.js';
import { attachPlayerNameInput, playerNameSpan, sanitizePlayerName } from './player-name.js';
import { linkQR } from './qr.js';
import { VideoHangout } from './video.js';
import { roadBack } from './games/pitch-deck.js';
import { renderSeatPod, openPaperPadOverlay, clearTableToast } from './games/common.js';
import { mountWhileWeVisit, cleanupBetweenHands } from './games/between.js';
import { renderDealMedallionContent, cleanupMedallion } from './games/medallion.js';
import { renderPitch } from './games/pitch.js';
import { renderTiles } from './games/tiles.js';
import { renderNerts } from './games/nerts.js';
import { renderRollingGreen } from './games/rolling_green.js';
import { renderCribbage } from './games/cribbage.js';
import { renderBridge } from './games/bridge.js';

const renderers = {
  pitch: renderPitch, tiles: renderTiles, nerts: renderNerts,
  rolling_green: renderRollingGreen, cribbage: renderCribbage, bridge: renderBridge,
};
const housePath = location.pathname.match(/^\/v1\/managed\/[A-Za-z0-9_-]{16,64}(?=\/|$)/)?.[0] || '';
const tokenKey = 'fch_seat_token_v1' + housePath;
const el = id => document.getElementById(id);
const show = (id, visible) => el(id).classList.toggle('hidden', !visible);
const invoke = window.__TAURI__?.core?.invoke;
const menu = el('table-menu-dialog');
const tools = tableMenu(menu, { gamePiece, summarizeRules });
const houseDialog = el('host-dialog');
const reconnecting = 'Reconnecting…';
const AUTO_ADVANCE_ACTIONS = new Set(['next_hand', 'next_round', 'next_wash']);
let lobbyVisitCtrl = null;

const state = {
  token: null, house: null, selectedGame: null, activeView: null,
  viewingLobby: false, ws: null, reconnectTimer: null, prefs: loadPrefs(), joining: new Map(),
  lastAutoAdvanceAt: 0,
};
const inGame = () => state.activeView && !state.viewingLobby;
const selected = () => state.house.catalog.find(g => g.kind === state.selectedGame);
const myself = () => state.house.seats.find(s => s.id === state.house.your_seat_id);

async function request(path, method = 'GET', body, headers = {}) {
  if (state.token) headers.Authorization = 'Bearer ' + state.token;
  if (body != null) headers['Content-Type'] = 'application/json';
  const response = await fetch(housePath + path, {
    method, headers, body: body == null ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
  }).catch(() => null);
  if (!response) throw new Error('Connection lost. Try again in a moment.');
  if (!response.ok) {
    const error = await response.json().catch(() => null);
    throw Object.assign(new Error(error?.message || error?.error || 'That didn’t work. Try again.'), { status: response.status });
  }
  return response;
}

async function json(...args) {
  const response = await request(...args);
  return response.json();
}

async function attempt(button, status, work) {
  if (button.disabled) return;
  button.disabled = true;
  el(status).textContent = '';
  try {
    await work();
  } catch (err) {
    el(status).textContent = err.message || String(err);
  } finally {
    if (el(status).textContent) el(status).scrollIntoView({ block: 'nearest' });
    button.disabled = false;
    if (button.id === 'btn-start-game') updateDealAvailability();
  }
}

const video = new VideoHangout({
  gridEl: el('video-grid'), dockEl: el('video-dock'), outputSelectEl: el('vc-output'),
  sendSignal: (toSeat, payload) => sendWs({ type: 'signal', to_seat: toSeat, payload }),
  sendMediaState: ms => sendWs({ type: 'update_media_state', ...ms }),
  onStateChange: () => {
    syncMediaUI();
    if (inGame()) showTableVideo();
    else renderSeats();
  },
});

function leaveLabel() {
  return video.joined && !video.inExternalCall ? 'Leave table and call' : 'Leave table';
}

function syncMediaUI() {
  const joined = video.joined && !video.inExternalCall;
  show('btn-video-toggle', !joined);
  show('vc-mic', joined);
  show('vc-cam', joined);
  show('menu-media', joined);
  show('video-dock', joined);
  show('vc-pip', Boolean(document.pictureInPictureEnabled));
  el('btn-video-toggle').textContent = video.inExternalCall ? 'On another call' : 'Join video';
  el('vc-mic').setAttribute('aria-pressed', String(video.audioEnabled));
  el('vc-cam').setAttribute('aria-pressed', String(video.videoEnabled));
  el('vc-audio-only').setAttribute('aria-pressed', String(!video.videoEnabled));
  el('vc-external-call').setAttribute('aria-pressed', String(video.inExternalCall));
  el('vc-mic').textContent = video.audioEnabled ? 'Mic' : 'Muted';
  el('vc-cam').textContent = video.videoEnabled ? 'Camera' : 'Camera off';
  el('menu-mic-toggle').checked = joined && video.audioEnabled;
  el('menu-cam-toggle').checked = joined && video.videoEnabled;
  el('menu-video-join').textContent = joined ? 'Leave call' : 'Join video';
  el('btn-leave').textContent = leaveLabel();
  if (state.activeView && !state.activeView.finished && !state.house.is_admin) {
    tools.setExitLabel(leaveLabel());
  }
}

function syncLobbyVisit(visible) {
  const slot = el('lobby-visit');
  if (!slot) return;
  if (visible) {
    if (!lobbyVisitCtrl || !lobbyVisitCtrl.el.isConnected || !slot.contains(lobbyVisitCtrl.el)) {
      lobbyVisitCtrl?.destroy();
      slot.replaceChildren();
      lobbyVisitCtrl = mountWhileWeVisit(slot, { compact: true, headline: 'While we visit.', showToggle: true });
    }
  } else if (lobbyVisitCtrl || slot.childNodes.length) {
    lobbyVisitCtrl?.destroy();
    lobbyVisitCtrl = null;
    slot.replaceChildren();
  }
}

function syncModeChrome() {
  const playing = Boolean(inGame());
  document.body.classList.toggle('in-game', playing);
  show('btn-table-menu', playing);
  show('lobby-brand', !playing);
  show('lobby-view', !playing);
  show('table-view', playing);
  show('return-to-hand', !playing && state.activeView);
  show('btn-previous-games', !playing && Boolean(state.house?.history?.length) &&
    (!state.activeView?.finished || state.house.history.length > 1));
  syncLobbyVisit(!playing);

  if (!playing) {
    const view = state.activeView;
    const game = state.house.catalog.find(g => g.kind === view?.kind);
    el('return-label').textContent = game && !view.finished ? game.name + ' in progress' : '';
    el('btn-return-table').textContent = game && view.finished ? 'Last ' + game.name + ' scores' : 'Return to table';
    el('btn-return-table').classList.toggle('primary', !view?.finished);
    el('active-game-summary').textContent = '';
    el('active-game-name').textContent = '';
  }
}

function sendWs(message) {
  if (state.ws?.readyState !== WebSocket.OPEN) return false;
  state.ws.send(JSON.stringify(message));
  return true;
}

async function sendAction(view, game_id, action) {
  if (!game_id || state.house.game_id !== game_id || state.activeView !== view) return;
  const isAutoAdvance = AUTO_ADVANCE_ACTIONS.has(action?.action);
  state.lastAutoAdvanceAt = isAutoAdvance ? Date.now() : 0;
  const payload = {
    game_id, action, action_id: Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 8),
    expected_version: ['nerts', 'rolling_green'].includes(view.kind) ? null : view.version,
  };
  el('table-feedback').textContent = '';
  if (sendWs({ type: 'game_action', ...payload })) return;
  try {
    const data = await json('/api/game/action', 'POST', payload);
    if (data.view && state.activeView === view) renderGameView(data.view);
  } catch (err) {
    if (isAutoAdvance && err.status === 409) return;
    el('table-feedback').textContent = err.message;
  }
}

function rememberSeat(token) {
  state.token = token;
  try {
    if (token) localStorage.setItem(tokenKey, token);
    else localStorage.removeItem(tokenKey);
  } catch {}
}

function handleDesktopDeepLink(raw) {
  if (!raw || typeof raw !== 'string') return false;
  let parsed;
  try { parsed = new URL(raw.trim()); } catch { return false; }
  if (parsed.protocol !== 'familycardhouse:') return false;

  const isSafeExternal = (u) => {
    try {
      const target = new URL(u);
      return target.protocol === 'https:'
        || (target.protocol === 'http:' && (target.hostname === '127.0.0.1' || target.hostname === 'localhost'));
    } catch { return false; }
  };

  const openLocally = (code, seatToken) => {
    if (!code && !seatToken) return false;
    document.querySelectorAll('dialog[open]').forEach(d => d.close());
    showDoorway(code, '', seatToken);
    return true;
  };

  const urlParam = parsed.searchParams.get('url');
  if (urlParam && isSafeExternal(urlParam)) {
    const target = new URL(urlParam);
    if (target.origin === location.origin) {
      const tHash = new URLSearchParams(target.hash.slice(1));
      const code = target.searchParams.get('invite') ?? target.searchParams.get('code') ?? tHash.get('invite')
        ?? target.pathname.slice(housePath.length).match(/^\/join\/([^/]*)/)?.[1] ?? null;
      const seatToken = tHash.get('seat') || tHash.get('token') || target.searchParams.get('token') || null;
      return openLocally(code, seatToken);
    }
    if (invoke) invoke('open_external_url', { url: target.href }).catch(() => {});
    return false;
  }

  const hostParam = parsed.searchParams.get('host');
  const pathRest = parsed.pathname.replace(/^\/+/, '');
  const code = parsed.searchParams.get('code') || parsed.searchParams.get('invite')
    || (parsed.hostname === 'join' ? pathRest.split('/')[0] : pathRest.match(/^join\/([^/]+)/)?.[1]) || null;
  const hParams = new URLSearchParams(parsed.hash.slice(1));
  const seatToken = hParams.get('seat') || hParams.get('token')
    || parsed.searchParams.get('seat') || parsed.searchParams.get('token') || null;

  if (hostParam && isSafeExternal(hostParam)) {
    const targetOrigin = new URL(hostParam);
    if (targetOrigin.origin !== location.origin) {
      const dest = new URL(code ? `/join/${encodeURIComponent(code)}` : '/', targetOrigin.origin);
      if (seatToken) dest.hash = new URLSearchParams({ seat: seatToken }).toString();
      if (invoke) invoke('open_external_url', { url: dest.href }).catch(() => {});
      return false;
    }
  }
  return openLocally(code, seatToken);
}

function bindDesktopTauriHygiene() {
  if (!window.__TAURI__) return;
  const isEditable = (target) => Boolean(
    target?.closest?.('input, textarea, select, [contenteditable="true"], [contenteditable=""], .copyable'),
  );
  document.addEventListener('contextmenu', (e) => {
    if (isEditable(e.target)) return;
    e.preventDefault();
  });
  document.addEventListener('dragstart', (e) => {
    if (isEditable(e.target)) return;
    e.preventDefault();
  });
  document.addEventListener('click', (e) => {
    const link = e.target?.closest?.('a[href]');
    if (!link || !invoke) return;
    const href = link.getAttribute('href') || '';
    const external = link.target === '_blank'
      || (/^https?:\/\//i.test(href) && !link.href.startsWith(location.origin))
      || /^mailto:/i.test(href);
    if (!external) return;
    e.preventDefault();
    invoke('open_external_url', { url: link.href }).catch(() => {});
  });
  window.__TAURI__?.event?.listen?.('fch://deep-link', (ev) => {
    handleDesktopDeepLink(ev?.payload);
  })?.catch?.(() => {});
}

async function boot() {
  const hash = new URLSearchParams(location.hash.slice(1));
  const query = new URLSearchParams(location.search);
  const invite = hash.has('return') ? null : query.get('invite') ?? hash.get('invite') ?? location.pathname.slice(housePath.length).match(/^\/join\/([^/]*)/)?.[1];
  const seat = hash.get('seat') || hash.get('token') || query.get('token');
  let desktop = hash.get('desktop_token');
  if (desktop || seat || hash.has('admin') || hash.has('return')) history.replaceState(null, '', housePath + '/');
  applyPrefs(state.prefs);
  bindControls();
  bindDesktopTauriHygiene();
  if (invoke) {
    if (!desktop) desktop = (await invoke('get_house_endpoint').catch(() => null))?.adminBootstrapToken;
    const stored = await invoke('read_settings').catch(() => null);
    if (stored) state.prefs = savePrefs(stored);
    const pendingDeepLink = await invoke('get_pending_deep_link').catch(() => null);
    if (pendingDeepLink && handleDesktopDeepLink(pendingDeepLink)) return;
  }
  video.configure({ prefs: state.prefs });
  const ua = navigator.userAgent || '';
  const isAndroid = /Android/i.test(ua);
  const isIOS = !isAndroid && (/iPhone|iPad|iPod/i.test(ua) || (/Macintosh/i.test(ua) && navigator.maxTouchPoints > 1));
  const mobileWeb = (isIOS || isAndroid) && !window.__FCH_NATIVE_PREFS__ && !/FamilyCardHouseAndroid/.test(ua);
  if (mobileWeb) {
    const appUrl = isIOS
      ? 'https://familycardhouse.com/ios-beta.html?from=table'
      : 'https://familycardhouse.com/android-beta.html?from=table';
    const barLink = el('app-install-link');
    if (barLink) {
      barLink.href = appUrl;
      barLink.textContent = isIOS ? 'Get the iPhone & iPad beta' : 'Get the Android beta';
    }
  }
  show('app-install-bar', mobileWeb);
  if (seat || invite != null) return showDoorway(invite, '', seat);
  if (hash.get('admin')) state.token = hash.get('admin');
  else if (!desktop) {
    try { state.token = localStorage.getItem(tokenKey); } catch {}
  }
  if (state.token) {
    try {
      await enterHouse();
      if (housePath && hash.has('admin') && state.house.is_admin) rememberSeat(state.token);
      return;
    }
    catch (error) {
      if (error.status !== 401 && error.status !== 403) throw error;
      rememberSeat(null);
    }
  }
  if (hash.get('return') && !desktop) return showDoorway(hash.get('return'));
  const credentials = await json('/api/bootstrap', 'GET', null,
    desktop ? { 'X-Desktop-Token': desktop } : {}).catch(() => null);
  if (!credentials) return showDoorway(null, 'Open the invitation from your host to sit down.');
  state.token = credentials.seat_token || credentials.admin_token;
  return enterHouse();
}

const expired = 'This invitation has ended. Ask the host for a link to the next game.';
const moved = 'That seat link has been replaced. Ask the host for a fresh one.';
const claimKey = 'fch_pending_admission_v1' + housePath;

const gameTitles = {
  pitch: 'Pitch', rolling_green: 'Rolling Green Shuffle', nerts: 'Nerts',
  bridge: 'Bridge', cribbage: 'Cribbage', tiles: 'Tiles',
};

function invitationSummary(plan) {
  if (!plan?.game) return '';
  const { game, expected_players: count, rules, in_progress: started } = plan;
  const detail = summarizeRules(game, rules, count).split(' · ')[0];
  const people = count && (started ? count + ' playing' : count + ' expected');
  const named = plan.title && !plan.title.toLowerCase().includes(gameTitles[game].toLowerCase());
  return [named && gameTitles[game], people, detail, started && 'In progress'].filter(Boolean).join(' · ');
}

function drawInvitation(house, plan) {
  el('door-house-name').textContent = house || 'Family Card House';
  const known = plan && Object.hasOwn(gameTitles, plan.game);
  el('door-game').textContent = known ? plan.title || gameTitles[plan.game] : '';
  el('door-rules').textContent = known ? invitationSummary(plan) : '';
  el('door-art').replaceChildren();
  if (known) el('door-art').append(gamePiece(plan.game, plan.rules));
}

function invitationForm() {
  const { invitation_plan: plan, invitation } = state.house;
  show('game-invite', Boolean(plan));
  if (!plan) return;
  const game = state.house.catalog.find(g => g.kind === plan.game);
  el('invite-heading').textContent = invitation?.in_progress ? game.name + ' in progress' : 'Invite to ' + game.name;
  show('invite-options', !invitation?.in_progress);
  const title = el('invite-title');
  title.placeholder = game.name;
  title.value = plan.title || '';
  show('invite-details', true);
  const count = el('invite-count');
  const selectedCount = plan.expected_players ? String(plan.expected_players) : '';
  const options = [['', 'Open']];
  for (let n = game.min_players; n <= game.max_players; ++n) options.push([String(n), String(n)]);
  count.replaceChildren(...options.map(([value, text]) => {
    const label = element('label');
    const input = element('input');
    input.type = 'radio';
    input.name = 'invite_count';
    input.value = value;
    input.checked = value === selectedCount;
    label.append(input, element('span', '', text));
    return label;
  }));
  describeInvitation();
}

function invitationDraft() {
  const checked = el('invite-count').querySelector('input:checked');
  return {
    game: state.house.invitation_plan.game, title: el('invite-title').value.trim() || null,
    expected_players: Number(checked?.value) || null,
  };
}

function setDoorScene(scene = 'valley') {
  const card = document.querySelector('#doorway .door-card');
  if (card) card.dataset.scene = scene;
}

function describeInvitation() {
  const draft = invitationDraft();
  const plan = state.house.invitation_plan;
  const game = state.house.catalog.find(g => g.kind === draft.game);
  const changed = Object.entries(draft).some(([key, value]) => value !== (plan[key] ?? null));
  const summary = invitationSummary({ ...draft, rules: state.house.saved_rules?.[draft.game] });
  el('invite-summary').textContent = summary;
  const cardHouse = el('invite-card-house');
  if (cardHouse) cardHouse.textContent = state.house.house_name || 'Family Card House';
  const cardGame = el('invite-card-game');
  if (cardGame) cardGame.textContent = draft.title || game?.name || 'Family table';
  const cardSub = el('invite-card-sub');
  if (cardSub) cardSub.textContent = summary || 'Guests play free · No account needed';
  show('invite-save', changed);
  el('host-copy-invite').disabled = el('host-share-invite').disabled = changed || !state.house.invite_url;
  el('host-qr').hidden = changed;
  el('host-invite-url').hidden = changed;
  el('host-link-status').textContent = '';
}

async function saveInvitation() {
  await json('/api/admin/invitation', 'PUT', invitationDraft());
  await fetchHouse();
  if (!state.house.invitation_plan) return;
  invitationForm();
  el('host-link-status').textContent = 'Invitation updated.';
}

function notice(message, retry) {
  show('join-form', false);
  el('door-status').textContent = message;
  show('door-retry', Boolean(retry));
  el('door-retry').textContent = 'Try again';
  el('door-retry').onclick = retry || null;
}

async function waitForHost(claim) {
  setDoorScene('front-door');
  drawInvitation(claim.house, claim.invitation);
  el('door-art').innerHTML = roadBack;
  const search = new URLSearchParams({ id: claim.id, claim: claim.token });
  notice('Waiting for the host to let you in…');
  for (;;) {
    await new Promise(resolve => setTimeout(resolve, 1500));
    let answer;
    try {
      answer = await json('/api/admission?' + search);
    } catch (error) {
      if (error.status !== 404) {
        notice('Reconnecting to the host. Your request is still here.');
        continue;
      }
    }
    if (answer?.status === 'pending') {
      notice('Waiting for the host to let you in…');
      continue;
    }
    try { sessionStorage.removeItem(claimKey); } catch {}
    if (answer?.session_token) return answer.session_token;
    setDoorScene('house-closed');
    notice(answer?.status === 'denied'
      ? 'The host declined this request. Check with them before trying again.'
      : 'This request has ended. Ask the host for a fresh invitation.');
    return null;
  }
}

async function showDoorway(code, note = '', privateSeat = null) {
  syncLobbyVisit(false);
  document.body.classList.remove('in-game');
  show('app-shell', false);
  show('doorway', true);
  setDoorScene('valley');
  drawInvitation();
  notice(note || 'Opening your invitation…');
  if (!code && !privateSeat) return notice(note || 'This link is incomplete. Open the full invitation from the host.');

  state.token = privateSeat;
  let claim;
  try { claim = JSON.parse(sessionStorage.getItem(claimKey)); } catch {}
  if (!privateSeat && claim?.code === code) {
    const token = await waitForHost(claim);
    if (!token) return;
    return takeSeat(code, token, claim.prefs, claim.audio, claim.camera);
  }

  try {
    const info = privateSeat ? null : await json('/api/invite-info?code=' + encodeURIComponent(code));
    if (info && !info.usable) {
      setDoorScene('house-closed');
      return notice(expired);
    }
    if (!state.token) {
      try { state.token = localStorage.getItem(tokenKey); } catch {}
    }
    if (state.token) {
      try {
        // An invitation reopened on the same device must never claim another chair.
        const house = await json('/api/house');
        const seat = house.seats.find(s => s.id === house.your_seat_id);
        if (info && info.invitation?.game_id !== house.game_id) {
          setDoorScene('house-closed');
          return notice(expired);
        }
        if (seat) return prepareEntry(code, house, seat, Boolean(privateSeat));
      } catch (error) {
        if (error.status !== 401 && error.status !== 403) throw error;
      }
      if (privateSeat) {
        setDoorScene('house-closed');
        return notice(moved);
      }
      rememberSeat(null);
    }
    prepareEntry(code, info);
  } catch {
    setDoorScene('house-closed');
    notice('Can’t reach the table. Check your connection and that the host has the house open.',
      () => showDoorway(code, '', privateSeat));
  }
}

async function openInvitation(code) {
  const info = await json('/api/invite-info?code=' + encodeURIComponent(code));
  if (!info.usable) {
    setDoorScene('house-closed');
    drawInvitation();
    return notice(expired);
  }
  prepareEntry(code, info);
}

function prepareEntry(code, info, seat = null, isPrivate = false) {
  setDoorScene('valley');
  const name = el('guest-name');
  const mic = el('door-auto-audio');
  const cam = el('door-auto-video');
  const button = el('btn-sit');
  const external = state.prefs.video_layout === 'external_call';
  drawInvitation(info.house_name, info.invitation);
  el('door-status').textContent = '';
  show('join-form', true);
  show('door-name', !seat);
  show('door-guest-note', !seat);
  show('door-other', Boolean(seat && code && !isPrivate));
  name.disabled = Boolean(seat);
  name.value = seat?.name || state.prefs.display_name;
  const plan = info.invitation;
  const seated = seat && info.playing_seat_ids?.includes(seat.id);
  const canJoin = plan && !plan.in_progress && !plan.full && !seated && seat?.role !== 'spectator';
  show('door-call', canJoin);
  const action = canJoin ? 'Join ' + gameTitles[plan.game] : 'Join call';
  const baseCta = info.require_host_admission
    ? 'Knock to join' + (canJoin ? ' ' + gameTitles[plan.game] : ' call')
    : action;
  const updateDoorCta = () => {
    if (seat) {
      button.textContent = (canJoin ? action : 'Return') + ' as ' + seat.name;
      return;
    }
    const typed = sanitizePlayerName(name.value);
    button.textContent = typed ? `${baseCta} as ${typed}` : baseCta;
  };
  const { sync: syncGuestName } = attachPlayerNameInput(name, { onInput: updateDoorCta });
  const chairFrame = el('door-name')?.querySelector('.door-chair-frame');
  if (chairFrame) {
    chairFrame.onclick = e => {
      if (!name.disabled && e.target !== name) name.focus();
    };
  }
  mic.checked = !external && state.prefs.auto_join_audio;
  cam.checked = !external && state.prefs.auto_join_camera && state.prefs.video_layout !== 'audio_only';
  updateDoorCta();
  if (!seated && plan?.full && !plan.in_progress) el('door-status').textContent = 'All seats are taken. You can still join the call.';
  el('door-other').onclick = e => attempt(e.currentTarget, 'door-status', async () => {
    await openInvitation(code);
    name.value = '';
    syncGuestName();
    name.focus();
  });
  el('join-form').onsubmit = e => {
    e.preventDefault();
    const guest_name = sanitizePlayerName(name.value);
    if (!guest_name) {
      el('door-status').textContent = 'Enter your name so the table knows who’s joining.';
      return name.focus();
    }
    const playing = Boolean(canJoin && e.submitter !== el('door-call'));
    attempt(button, 'door-status', async () => {
      const audio = mic.checked;
      const camera = cam.checked;
      const prefs = { display_name: guest_name };
      if (!external || audio) prefs.auto_join_audio = audio;
      if ((!external && state.prefs.video_layout !== 'audio_only') || camera) prefs.auto_join_camera = camera;
      let token = state.token;
      if (seat && code && !isPrivate) {
        const current = await json('/api/invite-info?code=' + encodeURIComponent(code));
        if (!current.usable || current.invitation?.game_id !== info.game_id) return notice(expired);
      }
      if (seat && playing) {
        await json('/api/game/join', 'POST', { game_id: info.game_id, playing: true });
      }
      if (!seat) {
        let result;
        try {
          result = await json('/api/join', 'POST', { code, guest_name, playing });
        } catch (error) {
          if (error.status === 403) return notice(expired);
          throw error;
        }
        token = result.seat?.session_token;
        if (result.outcome === 'pending') {
          const claim = {
            code, house: info.house_name, invitation: info.invitation,
            id: result.admission_id, token: result.claim_token, prefs, audio, camera,
          };
          try { sessionStorage.setItem(claimKey, JSON.stringify(claim)); } catch {}
          token = await waitForHost(claim);
          if (!token) return;
        }
      }
      if (!token) throw new Error('Try sitting down again.');
      return takeSeat(code, token, prefs, audio, camera);
    });
  };
}

async function takeSeat(code, token, prefs, audio = false, camera = false) {
  state.prefs = savePrefs({ ...state.prefs, ...prefs });
  rememberSeat(token);
  notice('Pulling up your chair…');
  try {
    await enterHouse();
  } catch (error) {
    if (error.status === 401 || error.status === 403) {
      rememberSeat(null);
      return notice(moved);
    }
    return notice('Can’t reach the table. Your seat is saved.', () => showDoorway(code, '', token));
  }
  history.replaceState(null, '', housePath + '/');
  if (audio || camera || state.prefs.video_layout !== 'external_call') {
    try { await joinCall(audio, camera); }
    catch { el(inGame() ? 'table-feedback' : 'deal-status').textContent = 'Couldn’t connect the call. You can still play.'; }
  }
}

async function enterHouse() {
  const house = await json('/api/house');
  state.selectedGame = house.invitation?.game || house.default_game || 'pitch';
  state.viewingLobby = Boolean(house.active_game?.finished);
  state.activeView = null;
  state.joining.clear();
  show('doorway', false);
  show('app-shell', true);
  renderHouse(house);
  connectWs();
}

function connectWs() {
  clearTimeout(state.reconnectTimer);
  state.ws?.close();
  const protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
  const ws = new WebSocket(protocol + '//' + location.host + housePath + '/ws?token=' + encodeURIComponent(state.token));
  state.ws = ws;
  ws.onopen = () => {
    if (state.ws !== ws) return;
    el('connection-badge').textContent = '';
    if (el('table-feedback').textContent === reconnecting) el('table-feedback').textContent = '';
    if (video.joined) video.broadcastMedia();
  };
  ws.onmessage = ev => {
    if (state.ws !== ws) return;
    let msg;
    try { msg = JSON.parse(ev.data); } catch { return; }
    switch (msg.type) {
      case 'house_state':
        renderHouse({ ...state.house, ...msg });
        break;
      case 'admin_changed':
        refreshAdmin();
        break;
      case 'game_view':
        renderGameView(msg);
        break;
      case 'action_rejected':
        if (state.lastAutoAdvanceAt && msg.code === 'illegal_move' && Date.now() - state.lastAutoAdvanceAt < 3000) {
          state.lastAutoAdvanceAt = 0;
          break;
        }
        el('table-feedback').textContent = msg.message || 'Choose a different move.';
        break;
      case 'signal':
        video.handleSignal(msg.from_seat, msg.payload).catch(() => {});
        break;
      case 'peer_presence':
        state.house.online_seat_ids = msg.online_seat_ids;
        video.syncOnlinePeers(msg.online_seat_ids);
        renderSeats();
        renderStewardship();
        if (inGame()) renderGameView(state.activeView);
        break;
    }
  };
  ws.onclose = () => {
    if (state.ws !== ws) return;
    // The other seats discard our peer when the host marks us offline. Keep
    // our local tracks but negotiate fresh connections when the socket returns.
    state.house.online_seat_ids = [];
    video.syncOnlinePeers([]);
    el('connection-badge').textContent = reconnecting;
    if (state.activeView) el('table-feedback').textContent = reconnecting;
    state.reconnectTimer = setTimeout(async () => {
      if (state.ws !== ws) return;
      try {
        const updated = await json('/api/house');
        if (state.ws !== ws) return;
        renderHouse(updated);
      } catch (error) {
        if (state.ws !== ws) return;
        if (error.status === 401 || error.status === 403) {
          video.leave();
          rememberSeat(null);
          document.querySelectorAll('dialog[open]').forEach(d => d.close());
          cleanupBetweenHands(el('game-root'));
          el('game-root').replaceChildren();
          return showDoorway(null, 'This seat is no longer on this device. Ask the host for a fresh link.');
        }
      }
      connectWs();
    }, 1500);
  };
}

let revision = 0;
async function fetchHouse() {
  const before = revision;
  const house = await json('/api/house');
  if (before === revision) renderHouse(house);
}

function renderHouse(house) {
  ++revision;
  const previous = state.house;
  const changedCatalog = previous?.catalog !== house.catalog ||
    previous?.saved_rules?.pitch?.points_mode !== house.saved_rules?.pitch?.points_mode;
  const changed = previous && previous.game_id !== house.game_id;
  if (changed) {
    state.joining.clear();
    if (!house.active_game?.finished) {
      for (const dialog of document.querySelectorAll('dialog[open]')) dialog.close();
    }
    if (previous.invite_url === house.invite_url) house.invite_url = null;
  }
  if (house.invitation?.game) state.selectedGame = house.invitation.game;
  if (!house.active_game) {
    if (state.activeView) {
      cleanupBetweenHands(el('game-root'));
      clearTableToast(el('game-root'), { resetKey: true });
      el('game-root').replaceChildren();
      el('visitors').replaceChildren();
      el('visitors').signature = null;
      el('table-feedback').textContent = '';
    }
    state.activeView = null;
    state.viewingLobby = false;
  } else if (!house.active_game.finished) {
    state.viewingLobby = false;
  }
  state.house = house;
  el('house-title').textContent = house.house_name;
  show('btn-host-drawer', house.is_admin);
  show('menu-open-host', house.is_admin);
  video.configure({
    mySeatId: house.your_seat_id, myName: myself()?.name, seats: house.seats,
    iceServers: house.ice_servers, prefs: state.prefs,
  });
  if (state.ws?.readyState === WebSocket.OPEN) video.syncOnlinePeers(house.online_seat_ids || []);
  if (changedCatalog) renderGameCatalog();
  if (house.active_game) renderGameView(house.active_game);
  else syncModeChrome();
  if (!inGame()) renderSeats();
  renderStewardship();
  if (houseDialog.open && (changed || !house.game_id || house.invitation?.in_progress)) invitationForm();
  if (changed && house.is_admin) refreshAdmin();
}

function presentSeats() {
  const online = new Set(state.house.online_seat_ids);
  online.add(state.house.your_seat_id);
  return state.house.seats.filter(s => online.has(s.id));
}

function playingSeats() {
  const ids = state.house.playing_seat_ids;
  return presentSeats().filter(s => ids.includes(s.id));
}

function showTableVideo() {
  const visitors = el('visitors');
  const players = state.activeView.state.seats || state.house.playing_seat_ids;
  const others = video.joined && video.layout === 'around_table'
    ? presentSeats().filter(s => !players.includes(s.id)) : [];
  const people = others.map(s => [s, video.getSeatMediaState(s.id)]);
  const signature = JSON.stringify(people);
  if (visitors.signature !== signature) {
    visitors.signature = signature;
    visitors.replaceChildren(...people.map(([seat, mediaState]) => renderSeatPod(seat, { mediaState })));
  }
  video.mountStreamsIntoSeats(el('table-view'));
}

function renderSeats() {
  const h = state.house;
  if (!h) return;
  const seats = presentSeats();
  const playing = playingSeats();
  const list = el('seats-list');
  const game = selected();
  for (const id of state.joining.keys()) {
    if (seats.some(s => s.id === id) || !h.seats.some(s => s.id === id)) state.joining.delete(id);
  }
  const places = h.seats.filter(s => seats.includes(s) || h.playing_seat_ids.includes(s.id));
  const me = Math.max(0, places.findIndex(s => s.id === h.your_seat_id));
  const clockwise = [...places.slice(me), ...places.slice(0, me)];
  const expected = !h.invitation?.in_progress ? h.invitation?.expected_players : null;
  const count = h.game_id && clockwise.length === 1 ? Math.max(1, expected || game.min_players) : clockwise.length;
  list.dataset.count = count;
  const existing = new Map([...list.children].map(node => [node.dataset.place, node]));
  for (let i = 0; i < count; ++i) {
    const seat = clockwise[i];
    const key = seat?.id || 'open-' + i;
    const item = existing.get(key) || element('li', 'lobby-seat-item');
    existing.delete(key);
    item.dataset.place = key;
    if (seat) {
      const self = seat.id === h.your_seat_id;
      const host = seat.role === 'host' && seat.name.toLowerCase() !== 'host';
      const role = host ? (self ? 'You · Host' : 'Host') : self ? 'You' : '';
      const online = seats.includes(seat);
      const options = {
        isSelf: self, isOnline: online, mediaState: video.getSeatMediaState(seat.id),
        statText: !online ? 'Away' : role,
      };
      const presentation = JSON.stringify([seat.name, options]);
      if (item.presentation !== presentation) {
        item.presentation = presentation;
        item.replaceChildren(renderSeatPod(seat, options));
      }
    } else item.textContent = 'Open seat';
    if (list.children[i] !== item) list.insertBefore(item, list.children[i] || null);
  }
  for (const item of existing.values()) item.remove();
  const visiting = seats.filter(s => !h.playing_seat_ids.includes(s.id)).length;
  el('lobby-seats-line').textContent = h.game_id
    ? (visiting ? (h.invitation?.in_progress ? h.playing_seat_ids.length : playing.length) + ' playing · ' + visiting + ' visiting' : seats.length + ' at the table') +
      (expected > playing.length ? ' · ' + expected + ' expected' : '')
    : seats.length > 1 ? seats.length + ' together' : '';
  show('lobby-seats-line', Boolean(el('lobby-seats-line').textContent));
  show('seats-list', Boolean(h.game_id || seats.length > 1 || video.joined));
  if (!inGame()) video.mountStreamsIntoSeats(list);
  refreshDealBar();
}

function renderGameCatalog() {
  const grid = el('game-grid');
  grid.replaceChildren();
  for (const g of state.house.catalog) {
    const btn = element('button', 'game-card');
    btn.type = 'button';
    btn.dataset.game = g.kind;
    btn.append(gamePiece(g.kind, state.house.saved_rules?.[g.kind]), element('strong', '', g.name), element('span', 'muted', playerRange(g)));
    btn.onclick = () => {
      if (state.house.game_id || !state.house.is_admin) return;
      state.selectedGame = g.kind;
      renderSeats();
      el('rules-panel').scrollIntoView({ block: 'center' });
    };
    grid.append(btn);
  }
}

function playerRange(game) {
  const count = game.min_players === game.max_players ? game.min_players : game.min_players + '–' + game.max_players;
  return count + ' players';
}

function refreshDealBar() {
  const g = selected();
  if (!g) return;
  for (const button of el('game-grid').children) {
    const picked = button.dataset.game === g.kind;
    button.setAttribute('aria-pressed', String(picked));
  }
  const h = state.house;
  const open = Boolean(h.game_id);
  const live = h.invitation?.in_progress;
  const host = h.is_admin;
  const optedIn = h.playing_seat_ids.includes(h.your_seat_id);
  const count = playingSeats().length;
  const full = h.invitation?.full;
  const title = h.invitation_plan?.title;
  const rules = live ? h.invitation.rules : h.saved_rules?.[g.kind];
  show('game-grid', host && !open);
  show('game-offer', open || host);
  show('btn-toggle-rules', open || host);
  show('btn-invite', host && open && !live);
  show('btn-leave', !host);
  show('btn-open-game', host && !open);
  show('btn-join-game', open && !live && myself()?.role !== 'spectator' && (optedIn || !full));
  show('btn-cancel-game', host && open);
  el('btn-open-game').textContent = 'Open ' + g.name;
  const join = el('btn-join-game');
  join.classList.toggle('plain', optedIn);
  join.classList.toggle('btn', !optedIn);
  join.classList.toggle('primary', !optedIn);
  el('btn-join-game').textContent = optedIn ? 'Sit out' : 'Join ' + g.name;
  el('btn-cancel-game').textContent = live ? 'End game' : 'Cancel game';
  el('rules-game-title').textContent = title || g.name;
  const art = el('lobby-pieces');
  const artKey = g.kind + ':' + (rules?.points_mode || '');
  if (art.dataset.piece !== artKey) {
    art.dataset.piece = artKey;
    art.replaceChildren(gamePiece(g.kind, rules));
  }
  const players = live ? h.invitation.expected_players : count;
  const visiting = open && presentSeats().some(s => !h.playing_seat_ids.includes(s.id));
  const names = h.seats.filter(s => h.playing_seat_ids.includes(s.id) && (live || s.id === h.your_seat_id || h.online_seat_ids.includes(s.id)))
    .map(s => s.id === h.your_seat_id ? 'You' : s.name);
  el('who-plays').textContent = visiting && names.length ? new Intl.ListFormat('en').format(names) : '';
  if (!inGame() && state.lobbyRules?.open) state.lobbyRules.updateSeatCount?.(players);
  const detail = summarizeRules(g.kind, rules, players).split(' · ')[0];
  el('rules-summary').textContent = title && !title.toLowerCase().includes(g.name.toLowerCase())
    ? g.name + ' · ' + detail : detail;
  const need = g.min_players - count;
  const verb = ['tiles', 'rolling_green'].includes(g.kind) ? 'Start' : 'Deal';
  const arrangement = { 4: 'Fixed partners', 5: 'Call a partner', 6: rules?.six_player_teams === '2v2v2' ? 'Three teams of 2' : 'Two teams of 3' };
  el('rules-partners').textContent = g.kind === 'pitch' && arrangement[players] || (live ? '' : playerRange(g));
  const canDeal = host && open && !live && need <= 0;
  show('btn-start-game', canDeal);
  const startBtn = el('btn-start-game');
  const dealLabel = verb + ' for ' + count;
  if (g.kind === 'pitch' && canDeal) {
    startBtn.classList.add('pc-lobby-deal-medallion');
    startBtn.dataset.dealLabel = dealLabel;
    renderDealMedallionContent(startBtn, {
      word: 'Deal',
      sub: `${count}-handed Pitch`,
      ariaLabel: dealLabel,
    });
  } else {
    startBtn.classList.remove('pc-lobby-deal-medallion');
    delete startBtn.dataset.medallionKey;
    delete startBtn.dataset.dealLabel;
    startBtn.removeAttribute('aria-label');
    startBtn.textContent = dealLabel;
  }
  updateDealAvailability();
  let status = '';
  if (live) status = 'In progress';
  else if (open) {
    if (state.joining.size) status = joiningNotice();
    else if (!optedIn && full) status = 'All seats taken';
    else if (need > 0) status = need + ' more to ' + verb.toLowerCase() + '.';
    else if (!host && optedIn) status = 'Waiting for the host to ' + verb.toLowerCase() + '.';
  }
  if (el('deal-status').textContent !== status) el('deal-status').textContent = status;
}

function joiningNotice() {
  const names = [...state.joining.values()];
  return names.length === 1 ? names[0] + ' is joining.' : names.join(', ') + ' are joining.';
}

function updateDealAvailability() {
  el('btn-start-game').disabled = playingSeats().length < selected().min_players || Boolean(state.dealing);
}

function editRules() {
  const { kind, name } = selected();
  state.lobbyRules = openRules({
    kind, name, seatCount: state.house.invitation?.in_progress ? state.house.invitation.expected_players : playingSeats().length,
    readOnly: !state.house.is_admin || Boolean(state.house.invitation?.in_progress),
    rules: state.house.invitation?.in_progress ? state.house.invitation.rules : state.house.saved_rules?.[kind],
    onSave: async rules => {
      await request('/api/admin/rules/' + kind, 'PUT', rules);
      state.house.saved_rules[kind] = rules;
      renderGameCatalog();
      refreshDealBar();
    },
  });
}

async function openGame() {
  if (state.house.game_id) return;
  await json('/api/admin/invitation', 'PUT', { game: selected().kind });
  await fetchHouse();
  if (state.house.game_id) focusIfKeyboard(el('btn-invite'), { preventScroll: true });
}

async function changeSeat() {
  const { game_id, playing_seat_ids, your_seat_id } = state.house;
  const playing = !playing_seat_ids.includes(your_seat_id);
  await json('/api/game/join', 'POST', { game_id, playing });
  await fetchHouse();
}

async function endGame() {
  const { game_id, invitation } = state.house;
  const name = selected().name;
  const live = invitation?.in_progress;
  if (!game_id || !await confirmChoice({
    title: live ? 'End ' + name + ' for everyone?' : 'Cancel ' + name + '?',
    message: live ? 'The current game and score will be cleared. Everyone can stay on the call.'
      : 'The invitation will close. Everyone can stay on the call.',
    action: live ? 'End game' : 'Cancel game', cancel: live ? 'Keep playing' : 'Keep open', danger: true,
  })) return;
  await json('/api/game/end', 'POST', { game_id });
  await fetchHouse();
}

async function leaveTable() {
  const h = state.house;
  const onCall = video.joined && !video.inExternalCall;
  const live = state.activeView && !state.activeView.finished;
  if (!await confirmChoice({
    title: onCall ? 'Leave the table and call?' : 'Leave the table?',
    message: live ? 'Your cards and seat will be here when you return.' : 'Everyone else can stay.',
    action: leaveLabel(), cancel: 'Stay', danger: true,
  })) return;
  if (h.game_id && !h.invitation?.in_progress && h.playing_seat_ids.includes(h.your_seat_id)) {
    await json('/api/game/join', 'POST', { game_id: h.game_id, playing: false });
  }
  clearTimeout(state.reconnectTimer);
  video.leave();
  state.ws?.close();
  state.ws = null;
  for (const dialog of document.querySelectorAll('dialog[open]')) dialog.close();
  syncLobbyVisit(false);
  cleanupBetweenHands(el('game-root'));
  cleanupMedallion(el('game-root'));
  el('game-root').replaceChildren();
  state.activeView = null;
  show('app-shell', false);
  show('doorway', true);
  setDoorScene('valley');
  document.body.classList.remove('in-game');
  drawInvitation(h.house_name);
  notice('You left the table.', () => showDoorway(null, '', state.token));
  el('door-retry').textContent = 'Return to table';
}

async function deal() {
  const { kind, name } = selected();
  const { game_id, invitation } = state.house;
  if (!game_id || invitation?.in_progress) return;
  state.dealing = true;
  try {
    const seats = playingSeats().map(s => s.id);
    if (state.joining.size) {
      if (!await confirmChoice({
        title: 'Start ' + name + ' for ' + seats.length + '?',
        action: el('btn-start-game').dataset.dealLabel || el('btn-start-game').textContent, message: joiningNotice() + ' They won’t be in this deal.',
      })) return refreshDealBar();
      const current = playingSeats();
      if (game_id !== state.house.game_id || current.length !== seats.length ||
          current.some((s, i) => s.id !== seats[i])) return refreshDealBar();
    }
    if (seats.length < selected().min_players) return refreshDealBar();
    const rules = resolveGameRules(kind, state.house.saved_rules?.[kind], seats.length);
    await json('/api/game/start', 'POST', { game_id, game: kind, rules, seat_ids: seats });
    state.joining.clear();
    if (game_id === state.house.game_id && !state.house.invitation?.in_progress) await fetchHouse();
  } finally { state.dealing = false; }
}

function afterGame() {
  if (!state.activeView?.finished) return;
  menu.close();
  state.viewingLobby = true;
  syncModeChrome();
  renderSeats();
  if (state.house.is_admin) focusIfKeyboard(el('btn-open-game'), { preventScroll: true });
}

function previousGames() {
  if (!state.house.history?.length) return null;
  const list = element('section', 'past-games');
  list.append(element('h2', '', 'Previous games'));
  const date = new Intl.DateTimeFormat(undefined, { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' });
  for (const match of [...state.house.history].reverse()) {
    const entry = element('details');
    const title = element('summary');
    const game = state.house.catalog.find(g => g.kind === match.game)?.name || gameTitles[match.game];
    title.append(element('strong', '', game), ' · ' + date.format(match.finished_at_ms));
    const winners = match.results?.filter(row => row.won).map(row => row.names.join(' & ')) || [];
    const result = winners.length > 1 ? winners.join(' and ') + ' tied'
      : winners.length ? winners[0] + ' won' : match.participants.join(' · ');
    title.append(element('span', '', result));
    const scores = element('dl');
    for (const { names, score, won } of match.results || []) {
      scores.append(element('dt', '', names.join(' & ')), element('dd', won ? 'won' : '', String(score)));
    }
    if (scores.childElementCount) {
      entry.append(title, scores);
      list.append(entry);
    } else {
      const line = element('div');
      line.append(...title.childNodes);
      list.append(line);
    }
  }
  return list;
}

function renderGameView(view) {
  const previous = state.activeView;
  if (previous?.finished && !view.finished) state.viewingLobby = false;
  const newGame = !previous || previous.kind !== view.kind || previous.seat !== view.seat || previous.version > view.version;
  if (newGame) clearTableToast(el('game-root'), { resetKey: true });
  if (newGame || previous.version !== view.version) el('table-feedback').textContent = '';
  if (newGame && !(view.finished && state.viewingLobby)) state.selectedGame = view.kind;
  if (newGame && !view.finished && view.state.seats && !view.state.seats.includes(state.house.your_seat_id)) {
    state.viewingLobby = true;
  }
  state.activeView = state.house.active_game = view;
  if (view.finished && !previous?.finished) {
    json('/api/house').then(house => {
      if (state.house.house_id !== house.house_id || house.history?.length < state.house.history?.length) return;
      state.house.history = house.history;
      syncModeChrome();
    }).catch(() => {});
  }
  syncModeChrome();
  if (!inGame()) return renderSeats();
  const gameName = state.house.catalog.find(g => g.kind === view.kind)?.name || 'Game';
  el('active-game-name').textContent = gameName;
  const summary = el('active-game-summary');
  summary.textContent = (state.house.seats || []).reduce(
    (text, seat) => text.replaceAll(seat.id, seat.name), view.summary || '',
  );
  el('menu-open-rules').onclick = () => openRules({
    kind: view.kind, name: gameName, rules: view.state.rules,
    seatCount: view.state.seats?.length, readOnly: true, trump: view.state.trump,
  });
  const count = view.state.seats?.length || view.state.players?.length;
  const gameId = state.house.game_id;
  tools.update(view, gameName, count, state.house.house_name, newGame, state.prefs, state.house.is_admin, leaveLabel());
  const root = el('game-root');
  renderers[view.kind](root, view, {
    newGame, summary, seats: state.house.seats, onlineSeatIds: state.house.online_seat_ids,
    mySeatId: view.seat || state.house.your_seat_id, isAdmin: state.house.is_admin,
    video, sendAction: action => sendAction(view, gameId, action), previousGames, prefs: state.prefs,
    playAgain: state.house.is_admin && view.finished ? afterGame : undefined,
    rerender: () => { if (state.activeView === view) renderGameView(view); },
    setScoreSheet: tools.setScoreSheet,
    setTableMenuContent: tools.setTableMenuContent,
    closeTableMenu: () => menu.close(),
  });
  showTableVideo();
}

let adminVersion = 0;
async function refreshAdmin() {
  const version = ++adminVersion;
  try {
    const updated = await json('/api/house');
    if (version !== adminVersion || updated.house_id !== state.house.house_id) return;
    if (updated.game_id !== state.house.game_id) return;
    for (const key of ['is_admin', 'pending_admissions', 'invite_url', 'require_host_admission', 'seats']) {
      state.house[key] = updated[key];
    }
    show('btn-host-drawer', updated.is_admin);
    show('menu-open-host', updated.is_admin);
    renderSeats();
    renderStewardship();
  } catch {
    el('host-status').textContent = 'Couldn’t refresh the house. Close it and try again.';
  }
}

function openHouse() {
  el('host-link-status').textContent = el('host-status').textContent = el('backup-status').textContent = '';
  invitationForm();
  openModalDialog(houseDialog, { dismissible: true, initialFocus: houseDialog.querySelector('.sheet-head button') });
  houseDialog.querySelector('.sheet-body').scrollTop = 0;
  refreshAdmin();
}

function setLink(prefix, url) {
  const field = el(prefix === 'host' ? 'host-invite-url' : 'device-link');
  if (field.value === url && url) return;
  field.value = url;
  if (prefix === 'host') el('host-link-status').textContent = '';
  field.onclick = () => field.select();
  el(prefix + '-scope').textContent = url ? linkScope(new URL(url).hostname) : '';
  const code = url && linkQR(url);
  el(prefix + '-qr').replaceChildren(...(code ? [code] : []));
  show(prefix + '-qr', Boolean(code));
}

function linkScope(host) {
  if (/^(?:127\.|0\.0\.0\.0$|\[::1?\]$)|(?:^|\.)localhost$/.test(host)) {
    return 'This link works only on this computer. A phone can’t use this code.';
  }
  if (/^(?:10\.|192\.168\.|172\.(?:1[6-9]|2\d|3[01])\.|169\.254\.|\[(?:f[cd]|fe[89ab]))|\.local$/.test(host)) {
    return 'Join from a device on the same home network.';
  }
  return '';
}

async function copyLink(prefix) {
  const field = el(prefix === 'host' ? 'host-invite-url' : 'device-link');
  const status = el(prefix === 'host' ? 'host-link-status' : 'device-status');
  try {
    if (invoke) await invoke('copy_invite_link', { url: field.value });
    else await navigator.clipboard.writeText(field.value);
    const seatName = prefix === 'device' ? el('device-seat-name')?.textContent?.trim() : '';
    status.textContent = seatName ? seatName + '’s link copied.' : 'Link copied.';
  } catch {
    const reveal = prefix === 'device' ? el('device-link-details') : null;
    if (reveal) reveal.open = true;
    field.select();
    status.textContent = 'The link is selected. Choose Copy to share it.';
  }
}

function adminButton(label, path, work, danger = false, status = 'host-status') {
  const button = element('button', 'plain' + (danger ? ' danger' : ''), label);
  button.type = 'button';
  button.onclick = () => attempt(button, status, async () => {
    const submit = () => json('/api/admin/' + path, 'POST');
    if (work) await work(submit);
    else await submit();
    await refreshAdmin();
  });
  return button;
}

function seatRow(seat, self, online) {
  const item = element('li');
  const name = seat.name;
  const status = seat.role === 'host' && name.toLowerCase() !== 'host' ? 'Host'
    : seat.role === 'co_host' ? 'Co-host' : online || seat.id === self ? 'Here' : 'Away';
  const title = element('span');
  title.append(playerNameSpan(name));
  if (seat.id === self) title.append(' (you)');
  const where = element('span', 'muted', status);
  if (seat.id === self || seat.role === 'host') {
    item.className = 'sheet-row';
    item.append(title, where);
    return item;
  }

  const details = element('details');
  details.dataset.seat = seat.id;
  const summary = element('summary');
  summary.append(title, where);
  const actions = element('div', 'sheet-stack');
  actions.append(
    adminButton('Help switch device', 'takeover/' + seat.id, async submit => {
      if (!await confirmChoice({
        title: 'Move ' + name + '’s seat?', action: 'Make a seat link',
        message: 'The old device will disconnect. Share the new link only with ' + name + '. It opens the same hand.',
      })) return;
      const link = new URL(state.house.invite_url || location.href);
      if (!link.searchParams.has('invite')) link.pathname = housePath + '/';
      link.search = '';
      const result = await submit();
      link.hash = new URLSearchParams({ seat: result.seat.session_token });
      el('device-title').textContent = name + '’s seat';
      const seatNameEl = el('device-seat-name');
      if (seatNameEl) seatNameEl.textContent = name;
      const houseNameEl = el('device-house-name');
      if (houseNameEl) houseNameEl.textContent = state.house.house_name || '';
      el('device-note').textContent = 'Scan on ' + name + '’s new device, or send this link only to ' + name + '. It opens their exact chair and cards.';
      el('device-copy').textContent = 'Copy ' + name + '’s link';
      const linkReveal = el('device-link-details');
      if (linkReveal) linkReveal.open = false;
      setLink('device', link.href);
      const dd = el('device-dialog');
      openModalDialog(dd, { dismissible: true, initialFocus: dd.querySelector('.sheet-head button') });
    }),
    adminButton('Hand down the house', 'hand-down/' + seat.id, async submit => {
      if (!await confirmChoice({
        title: 'Make ' + name + ' the host?', action: 'Hand down the house', danger: true,
        message: name + ' will be the host. The current host stays as a co-host. The house stays on this computer.',
      })) return;
      await submit();
      el('host-status').textContent = name + ' is now the host.';
    }),
    adminButton('Remove', 'kick/' + seat.id, async submit => {
      if (!await confirmChoice({
        title: 'Remove ' + name + '?', action: 'Remove seat', danger: true,
        message: name + ' will lose this seat and need an invitation to return.' +
          (state.activeView && !state.activeView.finished ? ' The current game may have to end.' : ''),
      })) return;
      await submit();
    }, true),
  );
  details.append(summary, actions);
  item.append(details);
  return item;
}

function admissionRow(person, inline) {
  const item = inline ? element('div', 'lobby-knock') : element('li', 'sheet-row');
  const status = inline ? 'deal-status' : 'host-status';
  const admit = adminButton('Let in', 'admit/' + person.id, async submit => {
    const result = await submit();
    // Admission grants a seat. The guest joins the deal only once their device connects.
    if (result.seat_id) state.joining.set(result.seat_id, person.guest_name);
  }, false, status);
  const decline = adminButton('Decline', 'deny/' + person.id, null, true, status);
  if (inline) {
    admit.textContent = 'Let ' + person.guest_name + ' in';
    admit.className = 'btn primary';
  }
  item.append(element('strong', '', person.guest_name + (inline ? ' is at the door' : '')), decline, admit);
  return item;
}

let previousSeats = '', previousPending = '';
function renderStewardship() {
  const h = state.house;
  if (!h.is_admin) {
    el('btn-table-menu').classList.remove('has-knock');
    el('btn-table-menu').setAttribute('aria-label', 'Table menu');
    if (houseDialog.open) houseDialog.close();
    show('admissions-box', false);
    return;
  }
  setLink('host', h.invite_url || '');
  if (!houseDialog.open) el('host-copy-invite').disabled = !h.invite_url;
  show('host-share-invite', Boolean(navigator.share && h.invite_url && !invoke));
  if (houseDialog.open && !el('host-invite-url').hidden) {
    el('host-copy-invite').disabled = el('host-share-invite').disabled = !h.invite_url;
  }
  el('host-invite-url').placeholder = 'Replace expired links below';
  const toggle = el('host-require-admit');
  if (!toggle.disabled) toggle.checked = Boolean(h.require_host_admission);
  show('host-update', Boolean(invoke));
  const note = h.connection_mode === 'managed_cloud'
    ? 'This house stays open even when you leave.'
    : invoke ? 'This laptop is the server. Keep it awake while everyone plays.'
      : 'Keep the host computer awake while everyone plays.';
  el('server-role-note').textContent = note;
  const pending = h.pending_admissions || [];
  show('pending-knocks', pending.length);
  show('admissions-box', pending.length);
  const waiting = pending.length === 1 ? pending[0].guest_name + ' is at the door' : pending.length + ' waiting at the door';
  el('btn-table-menu').classList.toggle('has-knock', Boolean(pending.length));
  el('btn-table-menu').setAttribute('aria-label', pending.length ? 'Table menu · ' + waiting : 'Table menu');
  el('menu-at-door').textContent = pending.length ? waiting : 'Invitations & guests';
  el('menu-at-door').classList.toggle('attention', !!pending.length);
  const nextPending = JSON.stringify(pending);
  if (previousPending !== nextPending) {
    previousPending = nextPending;
    el('admissions-box').replaceChildren(...pending.map(person => admissionRow(person, true)));
    el('admissions-list').replaceChildren(...pending.map(person => admissionRow(person, false)));
  }

  const online = new Set(h.online_seat_ids);
  const nextSeats = JSON.stringify([h.your_seat_id, h.seats, h.online_seat_ids]);
  if (previousSeats !== nextSeats) {
    previousSeats = nextSeats;
    const roster = el('regulars');
    const expanded = new Set([...roster.querySelectorAll('details[open]')].map(details => details.dataset.seat));
    roster.replaceChildren(...h.seats.map(seat => seatRow(seat, h.your_seat_id, online.has(seat.id))));
    for (const details of roster.querySelectorAll('details')) details.open = expanded.has(details.dataset.seat);
  }
}

async function exportHouse() {
  if (!await confirmChoice({
    title: 'Save a copy?', action: 'Save a copy',
    message: 'The copy includes private seat links, house rules, scores and the current hand. Keep it somewhere safe.',
  })) return;
  const bundle = await (await request('/api/admin/export')).text();
  if (invoke) {
    const saved = await invoke('export_house_dialog', { bundleJson: bundle });
    if (saved) el('backup-status').textContent = 'Copy saved.';
    return;
  }
  const link = element('a');
  link.download = 'family-card-house.fchhouse';
  link.href = URL.createObjectURL(new Blob([bundle], { type: 'application/json' }));
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 30000);
}

async function restoreHouse(contents) {
  if (!contents) return;
  let bundle;
  try { bundle = JSON.parse(contents); } catch {}
  const host = bundle?.house?.seats?.find(s => s.role === 'host');
  if (!host?.session_token) throw new Error('Choose a saved copy of a Family Card House.');
  if (!await confirmChoice({
    title: 'Restore ' + bundle.house.name + '?', action: 'Restore copy', danger: true,
    message: 'This replaces the current house, seats, rules, scores and hand. Everyone will reconnect.',
  })) return;
  await request('/api/admin/import', 'POST', contents);
  clearTimeout(state.reconnectTimer);
  state.ws?.close();
  state.ws = null;
  video.leave();
  rememberSeat(host.session_token);
  document.querySelectorAll('dialog[open]').forEach(d => d.close());
  await enterHouse();
}

async function checkForUpdates() {
  const status = el('backup-status');
  status.textContent = 'Checking for updates…';
  const version = await invoke('check_for_update');
  if (!version) {
    status.textContent = 'Family Card House is up to date.';
    return;
  }
  status.textContent = 'Version ' + version + ' is available.';
  if (await confirmChoice({
    title: 'Update Family Card House?', action: 'Update and restart',
    message: 'Installing version ' + version + ' restarts the house. Everyone will need to reconnect.',
  })) await invoke('install_update', { version });
}

function bindHouse() {
  bindDialogBackdrop(houseDialog, { dismissible: true });
  houseDialog.addEventListener('close', blurPointerFocus);
  const deviceDialog = el('device-dialog');
  bindDialogBackdrop(deviceDialog, { dismissible: true });
  deviceDialog.addEventListener('close', blurPointerFocus);
  el('btn-host-drawer').onclick = el('btn-invite').onclick = el('menu-open-host').onclick = openHouse;
  el('invite-title').oninput = el('invite-count').onchange = describeInvitation;
  el('invite-save').onclick = e => attempt(e.currentTarget, 'host-link-status', saveInvitation);
  el('host-copy-invite').onclick = () => copyLink('host');
  el('host-share-invite').onclick = e => attempt(e.currentTarget, 'host-link-status', async () => {
    const plan = state.house.invitation;
    const game = gameTitles[plan.game];
    const text = plan.in_progress ? 'Join the call at ' + state.house.house_name
      : 'Join ' + game + ' at ' + state.house.house_name;
    try { await navigator.share({ title: plan.title || game, text, url: state.house.invite_url }); }
    catch (error) { if (error.name !== 'AbortError') await copyLink('host'); }
  });
  el('device-copy').onclick = () => copyLink('device');
  el('device-dialog').onclose = () => {
    el('device-status').textContent = '';
    setLink('device', '');
  };
  const toggle = el('host-require-admit');
  toggle.onchange = () => attempt(toggle, 'host-status', async () => {
    const guarded = toggle.checked;
    try {
      await request('/api/admin/admission', 'PUT', { require_host_admission: guarded });
      state.house.require_host_admission = guarded;
    } catch (err) {
      toggle.checked = !guarded;
      throw err;
    }
  });
  const replace = el('host-reset-invites');
  replace.onclick = () => attempt(replace, 'host-status', async () => {
    if (!await confirmChoice({
      title: 'Replace invite links?', action: 'Replace links', danger: true,
      message: 'Old invitations stop working and anyone waiting at the door will need the new link. Seated players stay put.',
    })) return;
    await request('/api/admin/invites/reset', 'POST');
    await refreshAdmin();
  });
  el('host-export').onclick = e => attempt(e.currentTarget, 'backup-status', exportHouse);
  el('host-update').onclick = e => attempt(e.currentTarget, 'backup-status', checkForUpdates);
  const file = el('house-file');
  el('host-import').onclick = e => {
    if (!invoke) return file.click();
    attempt(e.currentTarget, 'backup-status', async () => restoreHouse((await invoke('import_house_dialog'))?.contents));
  };
  file.onchange = () => {
    const selected = file.files[0];
    file.value = '';
    if (selected) attempt(el('host-import'), 'backup-status', async () => restoreHouse(await selected.text()));
  };
}

function updatePrefs(prefs) {
  const previous = state.prefs;
  state.prefs = prefs;
  const status = inGame() ? el('table-feedback') : el('deal-status');
  if (invoke) invoke('save_settings', { prefs }).catch(() => {
    status.textContent = 'Couldn’t save settings on this computer.';
  });
  if (prefs.display_name && previous.display_name !== prefs.display_name) {
    json('/api/seat/name', 'POST', { name: prefs.display_name }).then(() => {
      if (myself()) myself().name = prefs.display_name;
      renderHouse(state.house);
    }).catch(() => { status.textContent = 'Couldn’t update your name at the table.'; });
  }
  video.configure({ prefs });
  if (inGame()) renderGameView(state.activeView);
}

function openSettingsDialog() {
  openSettings({
    prefs: { ...state.prefs, display_name: state.prefs.display_name || myself()?.name || '' },
    kind: inGame() ? state.activeView.kind : state.selectedGame,
    onChange: updatePrefs,
  });
}

async function joinCall(audio = state.prefs.auto_join_audio, camera = state.prefs.auto_join_camera) {
  const { video_layout } = state.prefs;
  const returningFromExternal = video.inExternalCall;
  const prior = video.savedMediaBeforeExternalCall;
  if (video_layout === 'external_call' || (camera && video_layout === 'audio_only')) {
    updatePrefs(savePrefs({ ...state.prefs, video_layout: 'around_table' }));
  }
  if (video.inExternalCall) video.setExternalCall(false);
  if (returningFromExternal && video.joined) {
    const wantAudio = prior ? prior.audio : audio;
    const wantVideo = state.prefs.video_layout === 'audio_only' ? false : (prior ? prior.video : camera);
    if (wantAudio && !video.audioEnabled) await video.setTrackEnabled('audio', true).catch(() => {});
    if (wantVideo && !video.videoEnabled) await video.setTrackEnabled('video', true).catch(() => {});
  }
  if (!video.joined && !await video.join({ audio, video: camera })) return;
  if (state.ws?.readyState === WebSocket.OPEN) video.syncOnlinePeers(state.house.online_seat_ids);
}

function bindMedia() {
  const toggleCall = async () => {
    if (video.joined && !video.inExternalCall) return video.leave();
    const prefs = state.prefs;
    await joinCall(prefs.auto_join_audio, prefs.auto_join_camera && prefs.video_layout !== 'audio_only');
  };
  el('btn-video-toggle').onclick = e => attempt(e.currentTarget, inGame() ? 'table-feedback' : 'deal-status', toggleCall);
  el('menu-video-join').onclick = e => attempt(e.currentTarget, 'menu-media-status', toggleCall);
  const track = (control, kind, enabled) => {
    const status = menu.open ? 'menu-media-status' : inGame() ? 'table-feedback' : 'deal-status';
    attempt(control, status, async () => {
      try {
        if (kind === 'video' && enabled && state.prefs.video_layout === 'audio_only') {
          updatePrefs(savePrefs({ ...state.prefs, video_layout: 'around_table' }));
        }
        await video.setTrackEnabled(kind, enabled);
      } finally { syncMediaUI(); }
    });
  };
  el('vc-mic').onclick = e => track(e.target, 'audio', !video.audioEnabled);
  el('vc-cam').onclick = e => track(e.target, 'video', !video.videoEnabled);
  el('menu-mic-toggle').onchange = e => track(e.target, 'audio', e.target.checked);
  el('menu-cam-toggle').onchange = e => track(e.target, 'video', e.target.checked);
  el('vc-audio-only').onclick = e => track(e.target, 'video', !video.videoEnabled);
  el('vc-external-call').onclick = () => video.setExternalCall(!video.inExternalCall);
  el('vc-pip').onclick = () => video.togglePictureInPicture();
}

function bindControls() {
  bindHouse();
  bindMedia();
  el('btn-prefs').onclick = el('menu-open-prefs').onclick = openSettingsDialog;
  el('btn-toggle-rules').onclick = editRules;
  el('btn-start-game').onclick = e => attempt(e.currentTarget, 'deal-status', deal);
  el('btn-table-menu').onclick = () => {
    syncMediaUI();
    tools.open();
  };
  el('btn-open-game').onclick = e => attempt(e.currentTarget, 'deal-status', openGame);
  el('btn-join-game').onclick = e => attempt(e.currentTarget, 'deal-status', changeSeat);
  el('btn-cancel-game').onclick = e => attempt(e.currentTarget, 'deal-status', endGame);
  el('btn-leave').onclick = e => attempt(e.currentTarget, 'deal-status', leaveTable);
  el('menu-exit').onclick = e => {
    if (state.activeView?.finished) return afterGame();
    return attempt(e.currentTarget, 'menu-exit-status', state.house.is_admin ? endGame : leaveTable);
  };
  el('btn-previous-games').onclick = () => openPaperPadOverlay(null, previousGames);
  el('btn-return-table').onclick = () => {
    state.viewingLobby = false;
    renderGameView(state.activeView);
    focusIfKeyboard(el('btn-table-menu'));
  };
}

boot().catch(() => showDoorway(null, 'Couldn’t open the house. Check your connection and try again.'));
