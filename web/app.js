import { VideoHangout } from './video.js';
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
    { key: 'low_to_captor', label: 'Low goes to whoever captures it', type: 'checkbox' },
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
    { key: 'allow_undo_agreement', label: 'Allow agreed undo', type: 'checkbox' },
  ],
};

const PREFS_KEY = 'fch_personal_prefs_v1';
const TOKEN_KEY = 'fch_seat_token_v1';

const el = (id) => document.getElementById(id);

const state = {
  token: null,
  adminToken: null,
  house: null,
  catalog: [],
  selectedGame: 'pitch',
  activeView: null,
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
    video_layout: 'top_strip',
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
}

function applyPrefs() {
  document.documentElement.dataset.handedness = state.prefs.handedness;
  document.documentElement.dataset.indexSize = state.prefs.index_size;
  document.documentElement.dataset.contrast = String(Boolean(state.prefs.high_contrast));
  video.configure({ prefs: state.prefs });
}

const video = new VideoHangout({
  gridEl: el('video-grid'),
  dockEl: el('video-dock'),
  telemetryEl: el('vc-telemetry'),
  outputSelectEl: el('vc-output'),
  sendSignal: (toSeat, payload) => sendWs({ type: 'signal', to_seat: toSeat, payload }),
  sendMediaState: (ms) => sendWs({ type: 'update_media_state', ...ms }),
  sendTelemetry: (snap) => sendWs({ type: 'report_telemetry', ...snap }),
});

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

  // Optional native desktop bridge (Tauri)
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

  // Show subtle mobile app hint on phones when running in a browser (never inside native app)
  const isMobileWeb = /iPhone|iPad|Android/i.test(navigator.userAgent) && !window.__FCH_NATIVE_PREFS__;
  el('app-install-bar').classList.toggle('hidden', !isMobileWeb);
  el('door-app-hint').classList.toggle('hidden', !isMobileWeb);

  // Check if already seated or host
  if (state.token || state.adminToken) {
    const ok = await loadHouseState();
    if (ok) {
      showShell();
      connectWs();
      return;
    }
  }

  // Invited guest doorway (explicit POST required so link previews never consume seats!)
  if (invite) {
    await showDoorway(invite);
    return;
  }

  // Host opening localhost directly without token? Try bootstrap endpoint on loopback.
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
    } else if (data.outcome === 'pending') {
      el('door-status').textContent = 'Waiting for the host to let you in…';
      pollAdmission(data.admission_id, data.claim_token);
    }
  };
}

function pollAdmission(admissionId, claimToken) {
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
  if (data.active_game) renderGameView(data.active_game);
  return true;
}

function showShell() {
  el('doorway').classList.add('hidden');
  el('app-shell').classList.remove('hidden');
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
      if (msg.active_game) renderGameView(msg.active_game);
    } else if (msg.type === 'game_view') {
      renderGameView(msg);
    } else if (msg.type === 'action_rejected') {
      el('table-feedback').textContent = msg.message || 'Action rejected.';
    } else if (msg.type === 'signal') {
      video.handleSignal(msg.from_seat, msg.payload);
    } else if (msg.type === 'peer_presence') {
      if (state.house) state.house.online_seat_ids = msg.online_seat_ids;
      renderSeats();
      video.syncOnlinePeers(msg.online_seat_ids);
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
  updateBadge(h.connection_mode);

  const isHost = Boolean(h.is_admin);
  el('btn-invite').classList.toggle('hidden', !isHost);
  el('btn-host-drawer').classList.toggle('hidden', !isHost);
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
}

function renderSeats() {
  const h = state.house;
  if (!h) return;
  const online = new Set(h.online_seat_ids || []);
  const list = el('seats-list');
  list.replaceChildren();
  for (const seat of h.seats || []) {
    const li = document.createElement('li');
    li.className = 'seat-pill' + (online.has(seat.id) ? ' online' : '');
    li.innerHTML = `<span class="dot"></span><strong>${escapeHtml(seat.name)}</strong><span class="muted">${seat.role === 'host' ? 'Host' : ''}</span>`;
    list.append(li);
  }
  el('lobby-seats-line').textContent = `${(h.seats || []).length} seated · ${online.size} online right now`;

  const pending = h.pending_admissions || [];
  el('admissions-box').classList.toggle('hidden', pending.length === 0);
  const admList = el('admissions-list');
  admList.replaceChildren();
  for (const req of pending) {
    const li = document.createElement('li');
    li.className = 'row';
    li.innerHTML = `<span>${escapeHtml(req.guest_name)} wants to sit down</span>`;
    const allow = document.createElement('button');
    allow.className = 'btn primary';
    allow.textContent = 'Let in';
    allow.onclick = async () => {
      await fetch(`/api/admin/admit/${req.id}`, { method: 'POST', headers: authHeaders() });
      await loadHouseState();
    };
    const deny = document.createElement('button');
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
    btn.innerHTML = `
      <span class="meta">${g.min_players}–${g.max_players} players${g.realtime ? ' · Real-time' : ''}</span>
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
  el('rules-panel').classList.remove('hidden');
  el('rules-game-title').textContent = `${meta?.name || kind} · House rules`;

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
      label.append(input, document.createTextNode(spec.label));
    } else if (spec.type === 'select') {
      label.textContent = spec.label;
      const sel = document.createElement('select');
      sel.dataset.ruleKey = spec.key;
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
  state.activeView = view;
  el('lobby-view').classList.add('hidden');
  el('table-view').classList.remove('hidden');
  const meta = state.catalog.find((g) => g.kind === view.kind);
  el('active-game-name').textContent = meta?.name || view.kind;
  el('active-game-phase').textContent = ` · ${view.phase}`;
  el('active-game-summary').textContent = humanizeSummary(view.summary || '');

  const renderer = RENDERERS[view.kind];
  const root = el('game-root');
  if (renderer) {
    renderer(root, view, {
      seats: state.house?.seats || [],
      sendAction,
      prefs: state.prefs,
    });
  } else {
    root.textContent = JSON.stringify(view, null, 2);
  }
}

function bindControls() {
  el('btn-back-lobby').onclick = () => {
    state.activeView = null;
    el('table-view').classList.add('hidden');
    el('lobby-view').classList.remove('hidden');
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
      renderGameView(data.view);
    }
  };

  el('btn-invite').onclick = async () => {
    const url = state.house?.invite_url;
    if (!url) return;
    await navigator.clipboard?.writeText(url).catch(() => {});
    el('btn-invite').textContent = 'Invite copied';
    setTimeout(() => { el('btn-invite').textContent = 'Copy invite link'; }, 1800);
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

  // Personal preferences drawer
  el('btn-prefs').onclick = () => {
    el('pref-handedness').value = state.prefs.handedness;
    el('pref-sort').value = state.prefs.card_sort;
    el('pref-index-size').value = state.prefs.index_size;
    el('pref-video-layout').value = state.prefs.video_layout;
    el('pref-contrast').checked = Boolean(state.prefs.high_contrast);
    el('pref-low-bw').checked = Boolean(state.prefs.prefer_low_bandwidth);
    el('pref-telemetry').checked = Boolean(state.prefs.opt_in_local_telemetry);
    el('prefs-dialog').showModal();
  };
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

  // Video buttons
  el('btn-video-toggle').onclick = async () => {
    if (video.joined) {
      video.leave();
      el('btn-video-toggle').textContent = 'Join video';
    } else {
      await video.join({ audioOnly: state.prefs.video_layout === 'audio_only' });
      el('btn-video-toggle').textContent = 'Leave video';
    }
  };
  el('vc-mic').onclick = () => {
    const next = !video.audioEnabled;
    video.setAudioEnabled(next);
    el('vc-mic').setAttribute('aria-pressed', String(next));
    el('vc-mic').textContent = next ? 'Mic on' : 'Mic muted';
  };
  el('vc-cam').onclick = () => {
    const next = !video.videoEnabled;
    video.setVideoEnabled(next);
    el('vc-cam').setAttribute('aria-pressed', String(next));
    el('vc-cam').textContent = next ? 'Camera on' : 'Camera off';
  };
  el('vc-audio-only').onclick = () => {
    const audioOnly = el('vc-audio-only').getAttribute('aria-pressed') !== 'true';
    el('vc-audio-only').setAttribute('aria-pressed', String(audioOnly));
    video.setVideoEnabled(!audioOnly);
  };
  el('vc-external-call').onclick = () => {
    const next = !video.inExternalCall;
    video.setExternalCall(next);
    el('vc-external-call').setAttribute('aria-pressed', String(next));
  };
  el('vc-pip').onclick = () => video.togglePictureInPicture();
  el('vc-layout').onclick = () => {
    const order = ['top_strip', 'floating_tiles', 'side_dock'];
    const next = order[(order.indexOf(video.layout) + 1) % order.length];
    savePrefs({ video_layout: next });
  };
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

boot();
