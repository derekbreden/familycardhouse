import { VideoHangout } from './video.js';
import { renderSeatPod } from './games/common.js';
import { renderPitch } from './games/pitch.js';
import { renderTiles } from './games/tiles.js';
import { renderNerts } from './games/nerts.js';
import { renderRollingGreen } from './games/rolling_green.js';
import { renderCribbage } from './games/cribbage.js';
import { renderBridge } from './games/bridge.js';

const RENDERERS = {
  pitch: renderPitch,
  tiles: renderTiles,
  nerts: renderNerts,
  rolling_green: renderRollingGreen,
  cribbage: renderCribbage,
  bridge: renderBridge,
};

const RULE_SCHEMAS = {
  pitch: [
    { key: 'points_mode', label: 'Pitch ruleset', type: 'select', options: [['thirteen', '13-point (54 cards)'], ['ten', '10-point'], ['three', '3-point']] },
    { key: 'target_score', label: 'Play to score', type: 'number', min: 11, max: 100 },
    { key: 'call_partner', label: 'Call your partner (5-handed)', type: 'checkbox' },
    { key: 'trump_only', label: 'Trump only (discard off-suits, no wrong trump)', type: 'checkbox' },
    { key: 'first_joker_high', label: 'First joker played is high (equal jokers)', type: 'checkbox' },
    { key: 'low_to_captor', label: 'Low goes to captor (off = two takes itself)', type: 'checkbox' },
    { key: 'must_bid_to_win', label: 'Must bid and make it to win', type: 'checkbox' },
    { key: 'auto_discard', label: 'Auto-discard when no choice to make', type: 'checkbox' },
    { key: 'enable_cut_ritual', label: 'Offer the cut before each deal', type: 'checkbox' },
  ],
  tiles: [
    { key: 'auto_challenge_all_words', label: 'Look up every submitted word for both players', type: 'checkbox' },
    { key: 'free_challenges', label: 'Free challenges (wrong word loses turn)', type: 'checkbox' },
    { key: 'extra_high_value_tiles', label: 'Extra Q, Z & X tiles in the bag', type: 'select', options: [[0, 'Standard bag'], [1, '+1 extra Q, Z, X'], [2, '+2 extra Q, Z, X']] },
  ],
  nerts: [
    { key: 'nerts_pile_size', label: 'Nerts pile size', type: 'select', options: [[13, '13 cards (classic)'], [10, '10 cards (faster)']] },
    { key: 'target_score', label: 'Match target score', type: 'number', min: 25, max: 250 },
  ],
  rolling_green: [
    { key: 'deck_count', label: 'Decks in the green circle', type: 'select', options: [[4, '4 decks (216 cards)'], [5, '5 decks'], [6, '6 decks']] },
    { key: 'hand_size', label: 'Cards per hand', type: 'number', min: 4, max: 13 },
  ],
  cribbage: [
    { key: 'target_score', label: 'Track length', type: 'select', options: [[121, '121 holes (full)'], [61, '61 holes (short)']] },
    { key: 'scoring_mode', label: 'Hand counting', type: 'select', options: [['verified_auto', 'Automatic with breakdown'], ['count_aloud', 'Count aloud (with Muggins)']] },
  ],
  bridge: [
    { key: 'scoring_mode', label: 'Scoring', type: 'select', options: [['chicago', 'Chicago (4-deal)'], ['rubber', 'Rubber Bridge']] },
  ],
};

const PREFS_KEY = 'fch_personal_prefs_v1';
const TOKEN_KEY = 'fch_seat_token_v1';
const LAYOUT_ORDER = ['around_table', 'top_strip', 'side_dock', 'floating_tiles'];
const LAYOUT_NAMES = {
  around_table: 'Around table',
  top_strip: 'Top strip',
  side_dock: 'Side dock',
  floating_tiles: 'Floating',
  audio_only: 'Audio only',
  external_call: 'Another call',
};

const el = (id) => document.getElementById(id);

const state = {
  token: null,
  adminToken: null,
  house: null,
  catalog: [],
  selectedGame: 'pitch',
  activeView: null,
  viewingLobby: false,
  ws: null,
  reconnectTimer: null,
  prefs: loadPrefs(),
};

function loadPrefs() {
  const defaults = {
    handedness: 'right',
    card_sort: 'trump_first',
    index_size: 'large',
    high_contrast: false,
    video_layout: 'around_table',
    prefer_low_bandwidth: false,
    opt_in_local_telemetry: false,
  };
  try {
    const nativePrefs = window.__FCH_NATIVE_PREFS__ || {};
    const saved = JSON.parse(localStorage.getItem(PREFS_KEY) || '{}');
    return { ...defaults, ...saved, ...nativePrefs };
  } catch {
    return defaults;
  }
}

function savePrefs(next) {
  state.prefs = { ...state.prefs, ...next };
  try { localStorage.setItem(PREFS_KEY, JSON.stringify(state.prefs)); } catch {}
  applyPrefs();
  if (state.activeView && !state.viewingLobby) {
    renderGameView(state.activeView);
  }
}

function applyPrefs() {
  document.documentElement.dataset.handedness = state.prefs.handedness;
  document.documentElement.dataset.indexSize = state.prefs.index_size;
  document.documentElement.dataset.contrast = String(Boolean(state.prefs.high_contrast));
  video.configure({ prefs: state.prefs });
  syncMediaUI();
}

const video = new VideoHangout({
  gridEl: el('video-grid'),
  dockEl: el('video-dock'),
  telemetryEl: el('vc-telemetry'),
  outputSelectEl: el('vc-output'),
  sendSignal: (toSeat, payload) => sendWs({ type: 'signal', to_seat: toSeat, payload }),
  sendMediaState: (ms) => sendWs({ type: 'update_media_state', ...ms }),
  sendTelemetry: (snap) => sendWs({ type: 'report_telemetry', ...snap }),
  onStateChange: () => {
    syncMediaUI();
    if (state.activeView && !state.viewingLobby) {
      video.mountStreamsIntoSeats(el('game-root'));
    } else {
      renderSeats();
    }
  },
});

function syncMediaUI() {
  const joinBtn = el('btn-video-toggle');
  const micBtn = el('vc-mic');
  const camBtn = el('vc-cam');
  const extBtn = el('vc-external-call');

  if (joinBtn) {
    const showJoin = !video.joined || video.inExternalCall;
    joinBtn.classList.toggle('hidden', !showJoin);
    joinBtn.textContent = video.inExternalCall ? 'On another call' : 'Join video';
    joinBtn.classList.toggle('is-live', false);
  }
  if (micBtn) {
    micBtn.classList.toggle('hidden', !video.joined || video.inExternalCall);
    const micLive = video.audioEnabled && !video.inExternalCall;
    micBtn.setAttribute('aria-pressed', String(micLive));
    micBtn.textContent = micLive ? 'Mic' : 'Muted';
  }
  if (camBtn) {
    camBtn.classList.toggle('hidden', !video.joined || video.inExternalCall);
    const camLive = video.videoEnabled && !video.inExternalCall;
    camBtn.setAttribute('aria-pressed', String(camLive));
    camBtn.textContent = camLive ? 'Cam' : 'Cam off';
  }
  if (extBtn) {
    extBtn.setAttribute('aria-pressed', String(video.inExternalCall));
  }

  // Keep calm Table Menu switches in sync
  if (el('menu-mic-toggle')) el('menu-mic-toggle').checked = video.audioEnabled && !video.inExternalCall;
  if (el('menu-cam-toggle')) el('menu-cam-toggle').checked = video.videoEnabled && !video.inExternalCall;
  if (el('menu-external-toggle')) el('menu-external-toggle').checked = video.inExternalCall;
  if (el('menu-video-join')) el('menu-video-join').textContent = video.joined ? 'Leave video call' : 'Join video call';
  if (el('menu-layout')) el('menu-layout').textContent = `Video: ${LAYOUT_NAMES[video.layout] || 'Around table'}`;
}

function syncModeChrome() {
  const inGame = Boolean(state.activeView) && !state.viewingLobby;
  document.body.classList.toggle('in-game', inGame);
  el('btn-table-menu').classList.toggle('hidden', !inGame);
  el('lobby-brand').classList.toggle('hidden', inGame);
  el('game-title-crumb').classList.toggle('hidden', !inGame);
  el('game-center-summary').classList.toggle('hidden', !inGame);
  el('lobby-view').classList.toggle('hidden', inGame);
  el('table-view').classList.toggle('hidden', !inGame);
}

function authHeaders() {
  const h = { 'Content-Type': 'application/json' };
  const tok = state.token || state.adminToken;
  if (tok) h.Authorization = `Bearer ${tok}`;
  return h;
}

function sendWs(msg) {
  if (state.ws && state.ws.readyState === WebSocket.OPEN) {
    state.ws.send(JSON.stringify(msg));
    return true;
  }
  return false;
}

async function sendAction(action) {
  el('table-feedback').textContent = '';
  const action_id = `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
  const expected_version = state.activeView && !isRealtime(state.activeView.kind)
    ? state.activeView.version
    : null;
  if (sendWs({ type: 'game_action', action_id, expected_version, action })) return;
  const res = await fetch('/api/game/action', {
    method: 'POST',
    headers: authHeaders(),
    body: JSON.stringify({ action_id, expected_version, action }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    el('table-feedback').textContent = data.message || 'Move could not be applied.';
  } else if (data.view) {
    renderGameView(data.view);
  }
}

function isRealtime(kind) {
  return kind === 'nerts' || kind === 'rolling_green';
}

function parseEntryParams() {
  const hash = new URLSearchParams(location.hash.slice(1));
  const query = new URLSearchParams(location.search);
  const pathMatch = location.pathname.match(/^\/join\/([A-Za-z0-9_-]+)$/);
  const invite = pathMatch?.[1] || query.get('invite') || hash.get('invite');
  const token = hash.get('seat') || hash.get('token') || query.get('token');
  const admin = hash.get('admin');
  return { invite, token, admin };
}

async function boot() {
  applyPrefs();
  bindControls();

  if (window.__TAURI__?.core?.invoke) {
    try {
      const info = await window.__TAURI__.core.invoke('get_house_endpoint');
      if (info?.admin_token) state.adminToken = info.admin_token;
    } catch {}
  }

  const { invite, token, admin } = parseEntryParams();
  if (admin) {
    state.adminToken = admin;
    history.replaceState(null, '', '/');
  }
  if (token) {
    state.token = token;
    try { localStorage.setItem(TOKEN_KEY, token); } catch {}
    history.replaceState(null, '', '/');
  } else if (!invite) {
    try { state.token = localStorage.getItem(TOKEN_KEY); } catch {}
  }

  const isMobileWeb = /iPhone|iPad|Android/i.test(navigator.userAgent) && !window.__FCH_NATIVE_PREFS__;
  el('app-install-bar').classList.toggle('hidden', !isMobileWeb);
  el('door-app-hint').classList.toggle('hidden', !isMobileWeb);

  if (state.token || state.adminToken) {
    const ok = await loadHouseState();
    if (ok) {
      showShell();
      connectWs();
      return;
    }
  }

  if (invite) {
    await showDoorway(invite);
    return;
  }

  const bootRes = await fetch('/api/bootstrap').catch(() => null);
  if (bootRes?.ok) {
    const bootData = await bootRes.json();
    if (bootData.seat_token) state.token = bootData.seat_token;
    if (bootData.admin_token) state.adminToken = bootData.admin_token;
    if (await loadHouseState()) {
      showShell();
      connectWs();
      return;
    }
  }

  await showDoorway('');
}

async function showDoorway(inviteCode) {
  el('doorway').classList.remove('hidden');
  el('app-shell').classList.add('hidden');
  const infoRes = await fetch(`/api/invite-info?code=${encodeURIComponent(inviteCode)}`).catch(() => null);
  if (infoRes?.ok) {
    const info = await infoRes.json();
    el('door-house-name').textContent = info.house_name || 'Family Card House';
    if (!info.usable && inviteCode) {
      el('door-status').textContent = 'That invitation link has expired or been replaced. Ask the host for a fresh link.';
    }
  }
  el('join-form').onsubmit = async (e) => {
    e.preventDefault();
    const guest_name = el('guest-name').value.trim();
    if (!guest_name) return;
    const autoAudio = Boolean(el('door-auto-audio')?.checked);
    const autoVideo = Boolean(el('door-auto-video')?.checked);

    el('door-status').textContent = 'Knocking…';
    const res = await fetch('/api/join', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ code: inviteCode, guest_name }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      el('door-status').textContent = data.error || 'Could not sit down with that link.';
      return;
    }
    if (data.outcome === 'seated' && data.seat?.session_token) {
      state.token = data.seat.session_token;
      try { localStorage.setItem(TOKEN_KEY, state.token); } catch {}
      history.replaceState(null, '', '/');
      await loadHouseState();
      showShell();
      connectWs();
      if (autoAudio || autoVideo) {
        video.join({ audio: autoAudio, video: autoVideo, silentOnNoDevice: true }).catch(() => {});
      }
    } else if (data.outcome === 'pending') {
      el('door-status').textContent = 'Waiting for the host to let you in…';
      pollAdmission(data.admission_id, data.claim_token, { autoAudio, autoVideo });
    }
  };
}

function pollAdmission(admissionId, claimToken, mediaPref) {
  const timer = setInterval(async () => {
    const res = await fetch(`/api/admission?id=${encodeURIComponent(admissionId)}&claim=${encodeURIComponent(claimToken)}`).catch(() => null);
    if (!res?.ok) return;
    const data = await res.json();
    if (data.status === 'admitted' && data.session_token) {
      clearInterval(timer);
      state.token = data.session_token;
      try { localStorage.setItem(TOKEN_KEY, state.token); } catch {}
      history.replaceState(null, '', '/');
      await loadHouseState();
      showShell();
      connectWs();
      if (mediaPref?.autoAudio || mediaPref?.autoVideo) {
        video.join({ audio: mediaPref.autoAudio, video: mediaPref.autoVideo, silentOnNoDevice: true }).catch(() => {});
      }
    } else if (data.status === 'denied') {
      clearInterval(timer);
      el('door-status').textContent = 'The host did not admit this request.';
    }
  }, 1500);
}

async function loadHouseState() {
  const res = await fetch('/api/house', { headers: authHeaders() }).catch(() => null);
  if (!res?.ok) return false;
  const data = await res.json();
  state.house = data;
  state.catalog = data.catalog || [];
  renderHouse();
  if (data.active_game) {
    state.viewingLobby = false;
    renderGameView(data.active_game);
  } else {
    state.activeView = null;
    syncModeChrome();
  }
  return true;
}

function showShell() {
  el('doorway').classList.add('hidden');
  el('app-shell').classList.remove('hidden');
  syncModeChrome();
}

function connectWs() {
  if (state.ws) try { state.ws.close(); } catch {}
  const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
  const tok = encodeURIComponent(state.token || state.adminToken || '');
  const ws = new WebSocket(`${proto}//${location.host}/ws?token=${tok}`);
  state.ws = ws;

  ws.onopen = () => {
    clearTimeout(state.reconnectTimer);
    updateBadge(state.house?.connection_mode);
  };

  ws.onmessage = (ev) => {
    let msg;
    try { msg = JSON.parse(ev.data); } catch { return; }
    if (msg.type === 'house_state') {
      state.house = { ...(state.house || {}), ...msg };
      renderHouse();
      if (msg.active_game) {
        state.viewingLobby = false;
        renderGameView(msg.active_game);
      }
    } else if (msg.type === 'game_view') {
      state.viewingLobby = false;
      renderGameView(msg);
    } else if (msg.type === 'action_rejected') {
      el('table-feedback').textContent = msg.message || 'Action rejected.';
    } else if (msg.type === 'signal') {
      video.handleSignal(msg.from_seat, msg.payload);
    } else if (msg.type === 'peer_presence') {
      if (state.house) state.house.online_seat_ids = msg.online_seat_ids;
      renderSeats();
      video.syncOnlinePeers(msg.online_seat_ids);
      if (state.activeView && !state.viewingLobby) {
        renderGameView(state.activeView);
      }
    }
  };

  ws.onclose = () => {
    el('connection-badge').textContent = 'Reconnecting…';
    state.reconnectTimer = setTimeout(connectWs, 1500);
  };
}

function updateBadge(mode) {
  const labels = {
    direct_https: 'Direct HTTPS · Your laptop is the server',
    lan_local: 'Home network · Your laptop is the server',
    assisted_relay: 'Connected via minimal relay · Your laptop is the server',
    managed_cloud: 'Hosted house · Always open',
    offline_loopback: 'Local table',
  };
  el('connection-badge').textContent = labels[mode] || 'Connected';
}

function renderHouse() {
  const h = state.house;
  if (!h) return;
  el('house-title').textContent = h.house_name || 'Family Card House';
  el('menu-house-sub').textContent = h.house_name || 'Family Card House';
  updateBadge(h.connection_mode);

  const isHost = Boolean(h.is_admin);
  el('btn-invite').classList.toggle('hidden', !isHost);
  el('btn-host-drawer').classList.toggle('hidden', !isHost);
  el('menu-open-host').classList.toggle('hidden', !isHost);
  el('btn-back-lobby').textContent = isHost ? 'Switch Game / Back to Lobby' : 'Back to Lobby';
  el('server-role-note').classList.toggle('hidden', h.connection_mode === 'managed_cloud');
  if (h.invite_url) el('host-invite-url').value = h.invite_url;
  if (h.network_detail) el('host-net-detail').textContent = h.network_detail;

  const me = (h.seats || []).find((s) => s.id === h.your_seat_id);
  el('footer-identity').textContent = `${h.house_name}${me ? ` · Sitting as ${me.name}` : ''}`;

  video.configure({
    mySeatId: h.your_seat_id,
    myName: me?.name || 'You',
    seats: h.seats || [],
    iceServers: h.ice_servers || [],
    prefs: state.prefs,
  });
  video.syncOnlinePeers(h.online_seat_ids || []);

  renderSeats();
  renderGameCatalog();
  if (!state.activeView && h.default_game) {
    selectGameCard(h.default_game);
  }
  syncModeChrome();
}

function renderSeats() {
  const h = state.house;
  if (!h) return;
  const online = new Set(h.online_seat_ids || []);
  const list = el('seats-list');
  list.replaceChildren();
  for (const seat of h.seats || []) {
    const li = document.createElement('li');
    li.className = 'lobby-seat-item';
    const isMe = seat.id === h.your_seat_id;
    const roleTag = seat.role === 'host'
      ? (isMe ? 'You · Host' : 'Host')
      : (isMe ? 'You' : (online.has(seat.id) ? 'Here' : 'Away'));
    const pod = renderSeatPod(seat, {
      isOnline: online.has(seat.id),
      mediaState: video.getSeatMediaState(seat.id),
      statText: roleTag,
    });
    li.append(pod);
    list.append(li);
  }
  el('lobby-seats-line').textContent = `${(h.seats || []).length} seated · ${online.size} at the table`;
  if (!state.activeView || state.viewingLobby) {
    video.mountStreamsIntoSeats(list);
  }

  const pending = h.pending_admissions || [];
  el('admissions-box').classList.toggle('hidden', pending.length === 0);
  const admList = el('admissions-list');
  admList.replaceChildren();
  for (const req of pending) {
    const li = document.createElement('li');
    li.className = 'row';
    li.innerHTML = `<span>${escapeHtml(req.guest_name)} wants to sit down</span>`;
    const allow = document.createElement('button');
    allow.type = 'button';
    allow.className = 'btn primary';
    allow.textContent = 'Let in';
    allow.onclick = async () => {
      await fetch(`/api/admin/admit/${req.id}`, { method: 'POST', headers: authHeaders() });
      await loadHouseState();
    };
    const deny = document.createElement('button');
    deny.type = 'button';
    deny.className = 'btn danger';
    deny.textContent = 'Decline';
    deny.onclick = async () => {
      await fetch(`/api/admin/deny/${req.id}`, { method: 'POST', headers: authHeaders() });
      await loadHouseState();
    };
    li.append(allow, deny);
    admList.append(li);
  }
}

function renderGameCatalog() {
  const grid = el('game-grid');
  grid.replaceChildren();
  for (const g of state.catalog) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'game-card' + (state.selectedGame === g.kind ? ' selected' : '');
    const countLabel = g.min_players === g.max_players
      ? `${g.min_players} players`
      : `${g.min_players}–${g.max_players} players`;
    btn.innerHTML = `
      <span class="meta">${countLabel}${g.realtime ? ' · Real-time' : ''}</span>
      <h3>${escapeHtml(g.name)}</h3>
      <span class="muted">${escapeHtml(g.tagline)}</span>
    `;
    btn.onclick = () => selectGameCard(g.kind);
    grid.append(btn);
  }
}

function selectGameCard(kind) {
  state.selectedGame = kind;
  for (const card of el('game-grid').children) card.classList.remove('selected');
  const idx = state.catalog.findIndex((g) => g.kind === kind);
  if (idx >= 0) el('game-grid').children[idx]?.classList.add('selected');

  const meta = state.catalog[idx];
  const saved = state.house?.saved_rules?.[kind] || {};
  const isHost = Boolean(state.house?.is_admin);

  el('rules-panel').classList.remove('hidden');
  el('rules-game-title').textContent = `${meta?.name || kind} · House rules`;
  el('btn-save-rules').classList.toggle('hidden', !isHost);
  el('btn-start-game').disabled = !isHost;
  el('btn-start-game').textContent = isHost ? `Deal ${meta?.name || kind}` : 'Waiting for host to deal';

  const fields = el('rules-fields');
  fields.replaceChildren();
  for (const spec of RULE_SCHEMAS[kind] || []) {
    const label = document.createElement('label');
    if (spec.type === 'checkbox') {
      label.className = 'check-field';
      const input = document.createElement('input');
      input.type = 'checkbox';
      input.dataset.ruleKey = spec.key;
      input.checked = saved[spec.key] ?? true;
      input.disabled = !isHost;
      label.append(input, document.createTextNode(spec.label));
    } else if (spec.type === 'select') {
      label.textContent = spec.label;
      const sel = document.createElement('select');
      sel.dataset.ruleKey = spec.key;
      sel.disabled = !isHost;
      for (const [val, text] of spec.options) {
        const opt = document.createElement('option');
        opt.value = String(val);
        opt.textContent = text;
        if (String(saved[spec.key]) === String(val)) opt.selected = true;
        sel.append(opt);
      }
      label.append(sel);
    } else {
      label.textContent = spec.label;
      const input = document.createElement('input');
      input.type = 'number';
      input.dataset.ruleKey = spec.key;
      input.disabled = !isHost;
      if (spec.min !== undefined) input.min = spec.min;
      if (spec.max !== undefined) input.max = spec.max;
      input.value = saved[spec.key] ?? spec.min ?? 52;
      label.append(input);
    }
    fields.append(label);
  }
}

function readRulesForm() {
  const rules = { ...(state.house?.saved_rules?.[state.selectedGame] || {}) };
  for (const input of el('rules-fields').querySelectorAll('[data-rule-key]')) {
    const key = input.dataset.ruleKey;
    if (input.type === 'checkbox') rules[key] = input.checked;
    else if (input.type === 'number') rules[key] = Number(input.value);
    else {
      const n = Number(input.value);
      rules[key] = Number.isNaN(n) || input.value === '' ? input.value : n;
    }
  }
  return rules;
}

function humanizeSummary(text) {
  let out = String(text || '');
  for (const s of state.house?.seats || []) {
    if (s.id && s.name && out.includes(s.id)) {
      out = out.split(s.id).join(s.name);
    }
  }
  return out;
}

function renderGameView(view) {
  const previous = state.activeView;
  const newGame = !previous || previous.kind !== view.kind || previous.seat !== view.seat || previous.version > view.version;
  if (newGame || previous.version !== view.version) {
    el('table-feedback').textContent = '';
  }
  state.activeView = view;
  syncModeChrome();

  const meta = state.catalog.find((g) => g.kind === view.kind);
  const gameName = meta?.name || view.kind;
  el('active-game-name').textContent = gameName;
  el('active-game-summary').textContent = humanizeSummary(view.summary || '');
  el('menu-game-title').textContent = gameName;

  const menuSec = el('menu-game-section');
  const menuTitle = el('menu-game-section-title');
  const menuActions = el('menu-game-actions');
  if (menuSec && menuActions) {
    menuActions.replaceChildren();
    menuSec.classList.add('hidden');
  }

  const setTableMenuContent = (title, nodes) => {
    if (!menuSec || !menuActions) return;
    const list = (Array.isArray(nodes) ? nodes : [nodes]).filter(Boolean);
    if (!list.length) {
      menuActions.replaceChildren();
      menuSec.classList.add('hidden');
      return;
    }
    if (menuTitle && title) menuTitle.textContent = title;
    menuActions.replaceChildren(...list);
    menuSec.classList.remove('hidden');
  };

  const closeTableMenu = () => {
    const dlg = el('table-menu-dialog');
    if (dlg?.open) dlg.close();
  };

  const renderer = RENDERERS[view.kind];
  const root = el('game-root');
  if (renderer) {
    renderer(root, view, {
      newGame,
      seats: state.house?.seats || [],
      onlineSeatIds: state.house?.online_seat_ids || [],
      mySeatId: view.seat || state.house?.your_seat_id,
      isAdmin: Boolean(state.house?.is_admin),
      video,
      sendAction,
      prefs: state.prefs,
      rerender: () => renderGameView(view),
      setTableMenuContent,
      closeTableMenu,
    });
    video.mountStreamsIntoSeats(root);
  } else {
    root.textContent = JSON.stringify(view, null, 2);
  }
}

function bindControls() {
  // Calm Pause / Table Menu
  el('btn-table-menu').onclick = () => {
    syncMediaUI();
    el('table-menu-dialog').showModal();
  };

  el('menu-open-prefs').onclick = () => {
    el('table-menu-dialog').close();
    openPrefsDialog();
  };

  el('menu-open-host').onclick = () => {
    el('table-menu-dialog').close();
    el('host-dialog').showModal();
  };

  el('btn-back-lobby').onclick = () => {
    el('table-menu-dialog').close();
    state.viewingLobby = true;
    state.activeView = null;
    syncModeChrome();
    renderSeats();
  };

  el('menu-mic-toggle').onchange = (e) => {
    video.setAudioEnabled(e.target.checked);
  };
  el('menu-cam-toggle').onchange = (e) => {
    video.setVideoEnabled(e.target.checked);
  };
  el('menu-external-toggle').onchange = (e) => {
    video.setExternalCall(e.target.checked);
  };
  el('menu-video-join').onclick = async () => {
    if (video.joined) {
      video.leave();
    } else {
      await video.join({ audioOnly: state.prefs.video_layout === 'audio_only' });
    }
  };
  el('menu-pip').onclick = () => video.togglePictureInPicture();
  el('menu-layout').onclick = () => {
    const cur = LAYOUT_ORDER.indexOf(video.layout);
    const next = LAYOUT_ORDER[(cur + 1) % LAYOUT_ORDER.length];
    savePrefs({ video_layout: next });
  };

  el('btn-save-rules').onclick = async () => {
    const rules = readRulesForm();
    await fetch(`/api/admin/rules/${state.selectedGame}`, {
      method: 'PUT',
      headers: authHeaders(),
      body: JSON.stringify(rules),
    });
    await loadHouseState();
  };

  el('btn-start-game').onclick = async () => {
    const rules = readRulesForm();
    const res = await fetch('/api/game/start', {
      method: 'POST',
      headers: authHeaders(),
      body: JSON.stringify({ game: state.selectedGame, rules }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      alert(data.error || 'Need enough seated players to start this game.');
    } else if (data.view) {
      state.viewingLobby = false;
      renderGameView(data.view);
    }
  };

  el('btn-invite').onclick = async () => {
    const url = state.house?.invite_url;
    if (!url) return;
    await navigator.clipboard?.writeText(url).catch(() => {});
    el('btn-invite').textContent = 'Invite copied';
    setTimeout(() => { el('btn-invite').textContent = 'Copy invite'; }, 1800);
  };

  el('btn-host-drawer').onclick = () => el('host-dialog').showModal();
  el('host-copy-invite').onclick = async () => {
    const url = el('host-invite-url').value;
    await navigator.clipboard?.writeText(url).catch(() => {});
    el('host-copy-invite').textContent = 'Copied';
    setTimeout(() => { el('host-copy-invite').textContent = 'Copy'; }, 1600);
  };

  el('host-new-invite').onclick = async () => {
    await fetch('/api/admin/invite', {
      method: 'POST',
      headers: authHeaders(),
      body: JSON.stringify({
        label: 'Family invite',
        require_host_admission: el('host-require-admit').checked,
      }),
    });
    await loadHouseState();
  };

  el('host-reset-invites').onclick = async () => {
    await fetch('/api/admin/invites/reset', { method: 'POST', headers: authHeaders() });
    await loadHouseState();
  };

  el('host-export').onclick = async () => {
    const res = await fetch('/api/admin/export', { headers: authHeaders() });
    if (!res.ok) return;
    const blob = await res.blob();
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `${(state.house?.house_name || 'family-card-house').toLowerCase().replace(/[^a-z0-9]+/g, '-')}.fchhouse`;
    a.click();
  };

  el('host-import').onchange = async (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const text = await file.text();
    const res = await fetch('/api/admin/import', {
      method: 'POST',
      headers: authHeaders(),
      body: text,
    });
    if (res.ok) {
      await loadHouseState();
      el('host-dialog').close();
    } else {
      alert('That backup file could not be verified.');
    }
  };

  const openPrefsDialog = () => {
    el('pref-handedness').value = state.prefs.handedness;
    el('pref-sort').value = state.prefs.card_sort;
    el('pref-index-size').value = state.prefs.index_size;
    el('pref-video-layout').value = state.prefs.video_layout;
    el('pref-contrast').checked = Boolean(state.prefs.high_contrast);
    el('pref-low-bw').checked = Boolean(state.prefs.prefer_low_bandwidth);
    el('pref-telemetry').checked = Boolean(state.prefs.opt_in_local_telemetry);
    el('prefs-dialog').showModal();
  };

  el('btn-prefs').onclick = openPrefsDialog;

  const syncPrefInputs = () => savePrefs({
    handedness: el('pref-handedness').value,
    card_sort: el('pref-sort').value,
    index_size: el('pref-index-size').value,
    video_layout: el('pref-video-layout').value,
    high_contrast: el('pref-contrast').checked,
    prefer_low_bandwidth: el('pref-low-bw').checked,
    opt_in_local_telemetry: el('pref-telemetry').checked,
  });
  for (const id of ['pref-handedness', 'pref-sort', 'pref-index-size', 'pref-video-layout', 'pref-contrast', 'pref-low-bw', 'pref-telemetry']) {
    el(id).onchange = syncPrefInputs;
  }

  // Conventional Meeting Controls (Top Bar + Dock)
  el('btn-video-toggle').onclick = async () => {
    if (video.inExternalCall) {
      video.setExternalCall(false);
    } else if (video.joined) {
      video.leave();
    } else {
      await video.join({ audioOnly: state.prefs.video_layout === 'audio_only' });
    }
  };
  el('vc-mic').onclick = () => {
    video.setAudioEnabled(!video.audioEnabled);
  };
  el('vc-cam').onclick = () => {
    video.setVideoEnabled(!video.videoEnabled);
  };
  el('vc-audio-only').onclick = () => {
    const audioOnly = el('vc-audio-only').getAttribute('aria-pressed') !== 'true';
    el('vc-audio-only').setAttribute('aria-pressed', String(audioOnly));
    video.setVideoEnabled(!audioOnly);
  };
  el('vc-external-call').onclick = () => {
    video.setExternalCall(!video.inExternalCall);
  };
  el('vc-pip').onclick = () => video.togglePictureInPicture();
  el('vc-layout').onclick = () => {
    const cur = LAYOUT_ORDER.indexOf(video.layout);
    const next = LAYOUT_ORDER[(cur + 1) % LAYOUT_ORDER.length];
    savePrefs({ video_layout: next });
  };
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

boot();
