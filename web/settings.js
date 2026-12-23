import { renderCardEl } from './games/cards.js';
import { face, back, nertsBack, pitchFan } from './games/pitch-deck.js';
import { clearActiveSelection } from './games/hand.js';
import { attachPlayerNameInput, sanitizePlayerName } from './player-name.js';

let inputModality = 'pointer';
if (typeof window !== 'undefined') {
  window.__fchInputModality = inputModality;
  window.addEventListener('pointerdown', () => {
    inputModality = 'pointer';
    window.__fchInputModality = inputModality;
  }, { capture: true, passive: true });
  window.addEventListener('keydown', (e) => {
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (
      e.key === 'Tab'
      || e.key === 'Home'
      || e.key === 'End'
      || e.key === 'PageUp'
      || e.key === 'PageDown'
      || e.key?.startsWith('Arrow')
    ) {
      inputModality = 'keyboard';
      window.__fchInputModality = inputModality;
    }
  }, { capture: true });
}

export function isKeyboardModality() {
  return inputModality === 'keyboard';
}

export function focusIfKeyboard(node, opts) {
  if (node && isKeyboardModality()) node.focus(opts);
}

export function blurPointerFocus() {
  if (isKeyboardModality() || typeof document === 'undefined') return;
  const doBlur = () => {
    if (isKeyboardModality() || typeof document === 'undefined') return;
    const ae = document.activeElement;
    if (
      ae
      && ae !== document.body
      && ae.matches?.('button, a, summary, [role="button"], [tabindex], dialog, input[type="radio"], input[type="checkbox"]')
    ) {
      ae.blur();
    }
  };
  doBlur();
  queueMicrotask(doBlur);
}

export function openModalDialog(dialog, {
  dismissible = true,
  fullViewportBackdrop = false,
  initialFocus = null,
  onClose = null,
} = {}) {
  if (!dialog) return;
  dialog.tabIndex = -1;
  bindDialogBackdrop(dialog, { dismissible, fullViewportBackdrop });
  if (!dialog.dataset.fchModalCloseBound) {
    dialog.dataset.fchModalCloseBound = '1';
    dialog.addEventListener('close', () => {
      blurPointerFocus();
      dialog._fchOnModalClose?.();
    });
  }
  if (onClose) dialog._fchOnModalClose = onClose;
  if (!dialog.open) dialog.showModal();
  if (isKeyboardModality()) {
    const target = initialFocus?.isConnected ? initialFocus
      : dialog.querySelector('button:not(:disabled), [href], input:not(:disabled), select:not(:disabled), textarea:not(:disabled)');
    (target || dialog).focus({ preventScroll: true });
  } else {
    dialog.focus({ preventScroll: true });
  }
}

export function bindDialogBackdrop(dialog, { dismissible = true, fullViewportBackdrop = false } = {}) {
  if (!dialog || !dismissible || dialog.dataset.fchBackdropBound) return;
  dialog.dataset.fchBackdropBound = '1';
  let downOnBackdrop = false;
  const isBackdropHit = (e) => {
    if (e.target !== dialog) return false;
    if (fullViewportBackdrop) return true;
    const r = dialog.getBoundingClientRect();
    return e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom;
  };
  dialog.addEventListener('pointerdown', (e) => {
    downOnBackdrop = e.isPrimary && e.button === 0 && isBackdropHit(e);
  });
  dialog.addEventListener('pointercancel', () => { downOnBackdrop = false; });
  dialog.addEventListener('click', (e) => {
    const wasBackdrop = downOnBackdrop;
    downOnBackdrop = false;
    if (!wasBackdrop || !e.detail || !isBackdropHit(e)) return;
    if (dialog.open) dialog.close();
  });
}

const key = 'fch_personal_prefs_v1';
const defaults = {
  display_name: '', index_size: 'large', handedness: 'right', high_contrast: false,
  appearance: 'system', video_layout: 'around_table', auto_join_audio: true,
  auto_join_camera: true, prefer_low_bandwidth: false,
};
const sizes = [['standard', 'Standard'], ['large', 'Large'], ['extra_large', 'Extra Large']];
const hands = [['right', 'Right'], ['left', 'Left']];
const rooms = [['light', 'Light'], ['dark', 'Dark'], ['system', 'Device']];
const layouts = [
  ['around_table', 'Around table'], ['top_strip', 'Across top'],
  ['side_dock', 'Along side'], ['floating_tiles', 'Floating'],
  ['audio_only', 'Audio only'], ['external_call', 'On another call'],
];

function preferences(raw) {
  const prefs = { ...defaults };
  for (const [name, value] of Object.entries(defaults)) {
    if (typeof value === 'boolean' && typeof raw?.[name] === 'boolean') prefs[name] = raw[name];
  }
  for (const [name, list] of Object.entries({ index_size: sizes, handedness: hands, appearance: rooms, video_layout: layouts })) {
    if (list.some(([v]) => v === raw?.[name])) prefs[name] = raw[name];
  }
  if (typeof raw?.display_name === 'string') prefs.display_name = sanitizePlayerName(raw.display_name);
  return prefs;
}

export function loadPrefs() {
  let saved;
  try { saved = JSON.parse(localStorage.getItem(key)); } catch {}
  return preferences({ ...saved, ...window.__FCH_NATIVE_PREFS__ });
}

const dark = globalThis.matchMedia?.('(prefers-color-scheme: dark)');
function applyRoom(appearance) {
  const theme = appearance === 'system' ? (dark?.matches ? 'dark' : 'light') : appearance;
  document.documentElement.dataset.theme = theme;
  const darkFeltSurface = document.body?.classList.contains('companion')
    || document.body?.classList.contains('in-game')
    || Boolean(document.getElementById('home')?.classList.contains('felt') || document.getElementById('solo')?.classList.contains('felt'));
  if (!darkFeltSurface) {
    document.querySelector('meta[name=theme-color]')?.setAttribute('content', theme === 'dark' ? '#0b251e' : '#f1ede4');
  }
}
dark?.addEventListener('change', () => {
  if (document.documentElement.dataset.appearance === 'system') applyRoom('system');
});

export function applyPrefs(prefs) {
  const data = document.documentElement.dataset;
  data.handedness = prefs.handedness;
  data.indexSize = prefs.index_size;
  data.contrast = String(prefs.high_contrast);
  data.appearance = prefs.appearance;
  applyRoom(prefs.appearance);
}

export function savePrefs(next) {
  const prefs = preferences(next);
  try { localStorage.setItem(key, JSON.stringify(prefs)); } catch {}
  if (window.__FCH_NATIVE_PREFS__) window.__FCH_NATIVE_PREFS__ = prefs;
  window.fchNative?.savePersonalPrefs?.(prefs);
  applyPrefs(prefs);
  return prefs;
}

export function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text != null) node.textContent = text;
  return node;
}

export function sheet(id, title, action = 'Done', { dismissible = true } = {}) {
  if (id) {
    const existing = document.getElementById(id);
    if (existing) {
      if (existing.open) existing.close();
      existing.remove();
    }
  }
  const dialog = element('dialog', 'sheet');
  dialog.id = id;
  dialog.setAttribute('aria-labelledby', id + '-title');
  const head = element('div', 'sheet-head');
  const heading = element('h2', '', title);
  heading.id = id + '-title';
  const done = element('button', 'plain', action);
  done.type = 'button';
  done.onclick = () => dialog.close();
  const body = element('div', 'sheet-body');
  head.append(heading, done);
  dialog.append(head, body);
  document.body.append(dialog);
  dialog.tabIndex = -1;
  bindDialogBackdrop(dialog, { dismissible });
  dialog.addEventListener('close', () => {
    dialog.remove();
    blurPointerFocus();
  }, { once: true });
  const origShowModal = dialog.showModal.bind(dialog);
  dialog.showModal = () => {
    origShowModal();
    if (isKeyboardModality()) {
      done.focus({ preventScroll: true });
    } else {
      dialog.focus({ preventScroll: true });
    }
  };
  return { dialog, head, heading, done, body };
}

export function confirmChoice({ title, message, action, danger = false, cancel = 'Cancel' }) {
  return new Promise(resolve => {
    const { dialog, done, body } = sheet('confirm-choice', title, cancel, { dismissible: !danger });
    const ok = element('button', 'btn primary' + (danger ? ' destructive' : ''), action);
    ok.type = 'button';
    ok.onclick = () => dialog.close('yes');
    body.append(element('p', '', message), ok);
    dialog.addEventListener('close', () => resolve(dialog.returnValue === 'yes'), { once: true });
    dialog.showModal();
    focusIfKeyboard(done);
  });
}

// Native radio groups handle tab, arrow keys and screen readers even on a narrow sheet.
export function choice(key, title, options, current, change, { stacked = false } = {}) {
  const row = element('div', stacked ? 'sheet-row choice-row is-stacked' : 'sheet-row choice-row');
  const group = element('div', stacked ? 'choices choices-wrap' : 'choices');
  group.setAttribute('role', 'radiogroup');
  group.setAttribute('aria-label', title);
  for (const [value, text] of options) {
    const label = element('label');
    const input = element('input');
    input.type = 'radio';
    input.name = key;
    input.value = value;
    input.checked = current === value;
    input.onchange = () => change(key, value);
    label.append(input, element('span', '', text));
    group.append(label);
  }
  row.append(element('span', 'choice-label', title), group);
  return row;
}

export function toggle(key, title, current, change) {
  const row = element('label', 'sheet-row');
  const input = element('input', 'switch');
  input.type = 'checkbox';
  input.name = key;
  input.checked = current;
  input.onchange = () => change(key, input.checked);
  row.append(element('span', '', title), input);
  return row;
}

function preview(kind) {
  const tiles = kind === 'tiles';
  const hand = element('div', tiles ? 'deck-preview tile-preview' : 'deck-preview');
  hand.setAttribute('aria-hidden', 'true');
  if (tiles) {
    for (const [letter, value] of [['Q', 10], ['U', 1], ['I', 1], ['Z', 10]]) {
      const tile = element('span', 'tile-piece', letter);
      tile.append(element('span', 'pts', value));
      hand.append(tile);
    }
  } else {
    for (const [rank, suit] of [['ace', 'spades'], ['king', 'hearts'], ['queen', 'clubs'], ['jack', 'diamonds'], ['ten', 'spades']]) {
      hand.append(renderCardEl({ rank, suit }));
    }
  }
  return hand;
}

export function openSettings({ prefs = loadPrefs(), kind, onChange, solo = false, extraSection = null } = {}) {
  const { dialog, body } = sheet('prefs-dialog', 'Settings');
  function change(name, value) {
    prefs = savePrefs(name ? { ...prefs, [name]: value } : defaults);
    onChange?.(prefs);
  }

  function draw() {
    const name = element('label', 'sheet-row');
    const plate = element('span', 'fch-name-plate is-settings');
    const input = element('input');
    input.type = 'text';
    input.name = 'display_name';
    input.value = prefs.display_name;
    input.autocomplete = 'given-name';
    input.autocapitalize = 'words';
    input.spellcheck = false;
    input.placeholder = 'Your name';
    plate.append(input);
    const { sync: syncNameInput } = attachPlayerNameInput(input);
    input.onchange = () => {
      change('display_name', input.value);
      input.value = prefs.display_name;
      syncNameInput();
    };
    name.append(element('span', '', 'Your name'), plate);
    const reset = element('button', 'plain danger', 'Reset settings');
    reset.type = 'button';
    reset.onclick = async () => {
      if (await confirmChoice({
        title: 'Reset settings?', action: 'Reset settings', danger: true,
        message: solo
          ? 'Clear your saved name and restore card and appearance settings on this device?'
          : 'Clear your saved name and restore card, appearance, and video settings on this device?',
      })) {
        change();
        draw();
        body.scrollTop = 0;
        focusIfKeyboard(dialog.querySelector('.sheet-head button'));
      }
    };
    const displayGroup = element('div', 'sheet-group');
    displayGroup.append(
      choice('index_size', 'Card & tile size', sizes, prefs.index_size, change),
      choice('high_contrast', 'Suit colors', [[false, 'Classic'], [true, '4-Color']], prefs.high_contrast, change),
      choice('handedness', 'Playing hand', hands, prefs.handedness, change),
      choice('appearance', 'Appearance', rooms, prefs.appearance, change),
    );
    body.replaceChildren(preview(kind), displayGroup);
    const seatGroup = element('div', 'sheet-group');
    if (!solo) {
      seatGroup.append(
        name,
        choice('video_layout', 'Video layout', layouts, prefs.video_layout, change, { stacked: true }),
        toggle('auto_join_audio', 'Join with microphone', prefs.auto_join_audio, change),
        toggle('auto_join_camera', 'Join with camera', prefs.auto_join_camera, change),
        toggle('prefer_low_bandwidth', 'Use less data for video', prefs.prefer_low_bandwidth, change),
      );
      body.append(element('h3', '', 'Your seat & video'), seatGroup);
    } else {
      seatGroup.append(name);
      body.append(seatGroup);
    }
    if (typeof extraSection === 'function') {
      const rendered = extraSection({ dialog, close: () => dialog.close() });
      if (rendered) {
        if (Array.isArray(rendered)) body.append(...rendered);
        else body.append(rendered);
      }
    }
    const resetGroup = element('div', 'sheet-group sheet-group-action');
    resetGroup.append(reset);
    body.append(resetGroup);
  }
  draw();
  dialog.showModal();
  return dialog;
}

function guide(kind, rules, count) {
  switch (kind) {
    case 'pitch': {
      const classic = rules.points_mode === 'three';
      let team = '';
      if (count === 5 && rules.call_partner) team = ' Call a card to find your partner, or go alone.';
      if (count === 4 || (count === 6 && rules.six_player_teams === '2v2v2')) team = ' Your partner sits opposite.';
      if (count === 6 && rules.six_player_teams !== '2v2v2') team = ' Teams alternate around the table. Your teammates sit two places to your left and right.';
      const win = count === 5 ? 'you must make your own bid to win.' : 'your team must make its bid to win.';
      const low = rules.low_to_captor ? 'The trick winner gets low.' : 'Low scores for the player who held it.';
      return [
        ['Bid or pass', 'Bid the points you think your side can take. The highest bidder names trump.' + team],
        ['Take tricks', classic ? 'Lead any suit. Follow the suit led if you can. The highest trump wins, or the highest card of the suit led if no one plays trump.'
          : 'Only trump can take a trick. ' +
            (rules.points_mode === 'thirteen' ? 'The jack and three of the other suit of the same color also count as trump. '
              : 'The jack of the other suit of the same color also counts as trump. ') +
            (rules.first_joker_high ? 'If both jokers appear in one trick, the first wins between them.' : 'The high joker beats the low joker.')],
        ['Count points', (classic ? 'Count one each for high, low and the jack of trump.' +
          (rules.award_game_point ? ' Most card points across all suits earns one more.' : '')
          : 'Count one each for the ace, two, jack, off-jack, both jokers and ten. ' +
            (rules.points_mode === 'thirteen' ? 'The three and off-three are worth three each.' : 'Only the trump three is worth three.')) + ' ' + low],
        ['Make the bid', 'Fall short and lose the amount you bid. ' +
          (rules.must_bid_to_win ? 'At ' + rules.target_score + ' or more, ' + win : 'First to ' + rules.target_score + ' wins.')],
      ];
    }
    case 'bridge':
      return [
        ['Bid for tricks', 'Count six plus the bid. One heart promises seven tricks with hearts as trump. Three no-trump promises nine without trump.'],
        ['Play the hand', 'After the opening lead, dummy lays down a hand. Declarer plays both hands. Follow suit whenever you can.'],
      ];
    case 'tiles':
      return [
        ['Lay a word', 'Cover the center star with the first word. Build each new word across or down, connecting to a letter already on the board.'],
        ['Count the bonuses', '2L and 3L multiply a letter. 2W and 3W multiply the whole word. Count a bonus only when the tile first covers it.'],
      ];
    case 'nerts':
      return [
        ['Race to empty your pile', 'Everyone plays at once. Clear your Nerts pile and call Nerts to end the round.'],
        ['Build from aces', 'Build up in suit in the center. In your own four columns, build down in alternating colors.'],
      ];
    case 'cribbage':
      return [
        ['The crib', 'Set cards aside for the dealer’s crib, then cut the starter.'],
        ['Peg to 31', 'Take turns laying cards. Score for pairs, runs, fifteens and 31. Say Go if every card would take the count over 31.'],
        ['Count the hands', 'Count each hand with the starter, then the crib. First to ' + rules.target_score + ' wins.'],
      ];
    case 'rolling_green': {
      const wilds = rules.include_jokers
        ? 'Each round’s rank and all jokers are wild.'
        : 'Each round’s rank is wild.';
      const afterKnock = rules.draw_on_knock
        ? 'Empty your hand before drawing and knock on the table, then draw one card and discard it.'
        : 'Empty your hand before drawing and knock on the table — your turn ends there and the top card stays put.';
      return [
        ['Eleven hands, threes to kings', 'Push the face-down cards around the open ring, then deal three each on Threes, four on Fours, all the way up to thirteen on Kings. ' + wilds],
        ['Lay down, then draw and discard', 'Before drawing, lay down groups of three or more of one rank or consecutive cards in one suit (aces run low only, like A♠\uFE0E 2♠\uFE0E 3♠\uFE0E). Take the top middle card or any face-down card in the ring, then discard one.'],
        ['Knock and last turns', afterKnock + ' Everyone else gets one last turn and can lay down both before and after drawing, keeping one card to discard.'],
        ['Scoring', 'Only cards left in hand count against you: aces 1, number cards face value, faces 10, and every wild 50. Queens double the hand and Kings triple it. Lowest total wins.'],
      ];
    }
  }
}

function guideVignette(kind, rules) {
  const hero = element('div', 'guide-hero');
  hero.setAttribute('aria-hidden', 'true');
  const stage = element('div', 'guide-hero-art guide-art-' + kind);
  let caption = '';
  switch (kind) {
    case 'pitch': {
      const fan = element('div', 'house-fan guide-fan');
      fan.innerHTML = pitchFan(rules || {});
      stage.append(fan);
      caption = rules?.points_mode === 'three'
        ? '4-point · High, Jack, Low & Game'
        : rules?.points_mode === 'ten'
          ? '10-point · Trump 3 counts +3'
          : '13-point · Both threes count +3';
      break;
    }
    case 'bridge': {
      const fan = element('div', 'guide-card-fan');
      for (const [rank, suit] of [['ace', 'spades'], ['king', 'clubs'], ['queen', 'hearts'], ['jack', 'diamonds']]) {
        const slot = element('span', 'guide-mini-card');
        slot.innerHTML = face({ face: { rank, suit } });
        fan.append(slot);
      }
      const badge = element('span', 'guide-hero-chip', rules?.scoring_mode === 'rubber' ? 'Rubber · 2 games' : 'Chicago · 4 deals');
      stage.append(fan, badge);
      caption = 'Contract tricks + partner dummy';
      break;
    }
    case 'tiles': {
      const rack = element('div', 'guide-tile-row');
      for (const [ch, pts] of [['C', 3], ['A', 1], ['T', 1]]) {
        const piece = element('span', 'tile-piece', ch);
        piece.append(element('span', 'pts', pts));
        rack.append(piece);
      }
      const bonus = element('span', 'guide-bonus-sq', '3W');
      stage.append(rack, bonus);
      caption = 'Cross words across the center star';
      break;
    }
    case 'nerts': {
      const group = element('div', 'guide-nerts-pair');
      const stack = element('div', 'guide-nerts-stack');
      const b0 = element('span', 'guide-mini-card is-back');
      b0.innerHTML = nertsBack(0);
      const top = element('span', 'guide-mini-card');
      top.innerHTML = face({ face: { rank: 'ace', suit: 'hearts' } });
      const countChip = element('span', 'guide-count-pill', String(rules?.nerts_pile_size ?? 13));
      stack.append(b0, top, countChip);
      const work = element('div', 'guide-card-fan is-tight');
      for (const [rank, suit] of [['seven', 'spades'], ['six', 'diamonds']]) {
        const slot = element('span', 'guide-mini-card');
        slot.innerHTML = face({ face: { rank, suit } });
        work.append(slot);
      }
      group.append(stack, work);
      stage.append(group);
      caption = 'Everyone plays at once · Build up from Aces';
      break;
    }
    case 'cribbage': {
      const pair = element('div', 'guide-crib-pair');
      const board = element('div', 'guide-crib-board');
      let holes = '';
      for (const y of [13, 25]) {
        for (let i = 0; i < 10; i++) {
          holes += `<circle cx="${12 + i * 11 + (i >= 5 ? 6 : 0)}" cy="${y}" r="2.2" fill="#60301c"/>`;
        }
      }
      board.innerHTML = `<svg viewBox="0 0 132 42" aria-hidden="true">
        <rect y="4" width="132" height="36" rx="7" fill="#8b4427"/>
        <rect width="132" height="36" rx="7" fill="#eab67e"/>
        <path d="M6 19h120" stroke="#9e5a2b" stroke-width="1"/>
        ${holes}
        <rect x="42" y="2" width="5" height="12" rx="2.5" fill="#1d4d74"/>
        <rect x="86" y="14" width="5" height="12" rx="2.5" fill="#ae313b"/>
      </svg>`;
      const hand = element('div', 'guide-card-fan is-tight');
      for (const [rank, suit] of [['five', 'hearts'], ['ten', 'spades']]) {
        const slot = element('span', 'guide-mini-card');
        slot.innerHTML = face({ face: { rank, suit } });
        hand.append(slot);
      }
      pair.append(board, hand);
      stage.append(pair);
      caption = '15-2 · Peg to 31 · First to ' + (rules?.target_score ?? 121);
      break;
    }
    case 'rolling_green': {
      const ring = element('div', 'guide-wash-ring');
      for (let i = 0; i < 9; i++) {
        const spoke = element('span', 'guide-ring-card');
        spoke.style.setProperty('--tilt', `${(i * 360) / 9}deg`);
        spoke.innerHTML = back;
        ring.append(spoke);
      }
      const center = element('span', 'guide-mini-card is-center');
      center.innerHTML = face({ face: { rank: 'three', suit: 'spades' } });
      ring.append(center);
      stage.append(ring);
      caption = 'Eleven hands · Threes to Kings · Lowest total wins';
      break;
    }
  }
  hero.append(stage);
  if (caption) hero.append(element('p', 'guide-hero-caption', caption));
  return hero;
}

// The menu is mounted once. Incoming plays may change the tools for a hand
// while someone is looking at the rules or using the call controls.
const menuMarks = {
  guide: 'M12 6C9 4 6 4 2 5v14c4-1 7-1 10 1 3-2 6-2 10-1V5c-4-1-7-1-10 1Zm0 0v14m5-15v6',
  word: 'M17 10a7 7 0 11-14 0 7 7 0 1114 0ZM15 15l6 6M8 12l2-5 2 5m-3-1h2',
  flag: 'M5 22V3c6-4 8 4 15 0v11c-7 4-9-4-15 0',
  scores: 'M6 3h12a2 2 0 012 2v16H4V5a2 2 0 012-2ZM8 2v3m8-3v3M8 10h8m-8 5h3m3 0h2m-4-5v8',
  home: 'M2 11 12 3l10 8m-17-2v12h5v-7h4v7h5V9',
  exit: 'M11 4H4v16h7m-1-8h12m-5-5 5 5-5 5',
  cards: 'M4 17 2 6l10-3M9 6l12 2-2 14-12-2Z',
  voice: 'M4 5h10q2 0 2 2v3l6-4v12l-6-4v3q0 2-2 2H4q-2 0-2-2V7q0-2 2-2Z',
  shuffle: 'M16 3h5v5M4 20 21 3M21 16v5h-5M15 15l6 6M4 4l5 5',
  swap: 'M7 16V4m0 0L3 8m4-4 4 4M17 8v12m0 0 4-4m-4 4-4-4',
  pass: 'M5 12h14m-6-6 6 6-6 6',
  hand: 'M18 11V6a2 2 0 0 0-4 0v4m0-5a2 2 0 0 0-4 0v5m0-3a2 2 0 0 0-4 0v7a6 6 0 0 0 12 0v-3a2 2 0 0 0-2-2Z',
  sort: 'M3 6h18M6 12h12M10 18h4',
  swirl: 'M21 12a9 9 0 1 1-2.64-6.36M21 3v6h-6',
};

function menuMark(key) {
  const mark = element('span', 'menu-mark');
  mark.setAttribute('aria-hidden', 'true');
  mark.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="' + menuMarks[key] + '"/></svg>';
  return mark;
}

export function tableMenu(dialog, { solo = false, gamePiece, summarizeRules }) {
  const get = id => dialog.querySelector('#' + id);
  const row = (key, id, title, hint, hintID) => {
    const control = element('button', 'sheet-link');
    control.id = id;
    control.type = 'button';
    control.setAttribute('aria-haspopup', 'dialog');
    const label = element('span');
    label.append(element('span', 'menu-row-title', title));
    if (hint || hintID) {
      const detail = element('small', 'muted', hint);
      if (hintID) detail.id = hintID;
      label.append(detail);
    }
    if (key) control.append(menuMark(key));
    control.append(label);
    return control;
  };
  const head = element('div', 'sheet-head');
  const heading = element('h2');
  heading.id = dialog.getAttribute('aria-labelledby');
  const art = element('div', 'menu-art');
  const identity = element('div', 'menu-identity');
  const sub = element('small');
  const teams = element('small', 'menu-teams');
  identity.append(heading, sub, teams);
  const resume = element('button', 'btn primary', 'Back to table');
  resume.type = 'button';
  resume.onclick = () => dialog.close();
  head.append(art, identity, resume);

  const body = element('div', 'sheet-body');
  const score = row('scores', solo ? 'score' : 'menu-score', 'Score sheet');
  const rules = row(null, solo ? 'rules' : 'menu-open-rules', 'House Rules', '', solo ? 'rule-summary' : 'menu-rules');
  const tools = element('div', 'sheet-stack hand-tools');
  tools.id = solo ? 'game-actions' : 'menu-game-actions';
  const help = row('guide', 'menu-guide', 'How to play');
  const group = (name, ...items) => {
    const wrapper = element('div', name);
    wrapper.append(...items);
    return wrapper;
  };
  const settings = row(null, solo ? 'settings-btn' : 'menu-open-prefs', 'Settings', '', 'settings-hint');
  body.append(group('menu-group', group('menu-quick', score, help), tools),
    group('menu-group menu-values', rules, settings));
  if (solo) {
    body.append(row('cards', 'replay', 'Replay this deal', 'Same cards'));
  } else {
    const call = get('menu-call');
    call.querySelector('.call-title').prepend(menuMark('voice'));
    body.append(group('menu-group', call, row('home', 'menu-open-host', 'The House', 'Invitations & guests', 'menu-at-door')));
  }
  const exit = row('exit', 'menu-exit', '');
  const exitStatus = element('p', 'status-note');
  exitStatus.id = 'menu-exit-status';
  exitStatus.setAttribute('role', 'status');
  function setExitLabel(label) {
    exit.querySelector('.menu-row-title').textContent = label;
  }
  body.append(exit, exitStatus);
  dialog.classList.add('table-menu');
  dialog.tabIndex = -1;
  dialog.replaceChildren(head, body);
  bindDialogBackdrop(dialog, { dismissible: true });
  dialog.addEventListener('close', blurPointerFocus);
  let illustration, expanded, lookup, editing;
  return {
    open() {
      exitStatus.textContent = '';
      openModalDialog(dialog, { dismissible: true, initialFocus: resume });
      body.scrollTop = 0;
    },
    setExitLabel,
    update(view, name, count, house, newGame, prefs, host = false, leaveLabel) {
      const r = view.state.rules;
      const image = view.kind + ':' + r?.points_mode;
      if (image !== illustration) {
        art.replaceChildren(gamePiece(view.kind, r));
        illustration = image;
      }
      heading.textContent = name;
      sub.textContent = solo ? 'Solo' : house || '';
      if (count) sub.append(element('span', '', count + '\u00a0players'));
      teams.hidden = view.kind !== 'pitch';
      if (!teams.hidden) {
        if (count === 6) teams.textContent = r.six_player_teams === '2v2v2' ? 'Three teams of 2' : 'Two teams of 3';
        else if (count === 4) teams.textContent = 'Fixed partners';
        else teams.textContent = r.call_partner ? 'Call a partner' : 'Play alone';
      }
      const size = prefs.index_size === 'extra_large' ? 'Extra large' : prefs.index_size === 'standard' ? 'Standard' : 'Large';
      get('settings-hint').textContent = size + (view.kind === 'tiles' ? ' tiles' : ' cards');
      help.onclick = () => {
        const panel = sheet('play-guide', name);
        panel.dialog.classList.add('play-guide-sheet');
        panel.body.append(guideVignette(view.kind, r));
        const cards = element('div', 'guide-cards');
        guide(view.kind, r, count).forEach(([title, text], index) => {
          const card = element('article', 'guide-card');
          const header = element('div', 'guide-card-head');
          header.append(element('span', 'guide-step-num', String(index + 1)), element('h3', '', title));
          card.append(header, element('p', '', text));
          cards.append(card);
        });
        panel.body.append(cards);
        panel.dialog.showModal();
      };
      const summary = summarizeRules(view.kind, r, count).split(' · ');
      if (view.kind === 'pitch') {
        const classic = r.points_mode === 'three';
        summary[1] = r.low_to_captor ? (classic ? 'Trick winner gets low' : 'Trick winner gets the two')
          : (classic ? 'Low takes itself' : 'Two takes itself');
      }
      get(solo ? 'rule-summary' : 'menu-rules').textContent = summary.slice(0, 2).join('\n');
      if (solo) get('replay').hidden = !view.finished || !['pitch', 'bridge'].includes(view.kind);
      setExitLabel(view.finished
        ? (solo ? 'Done' : host ? 'Next game' : 'Back to everyone')
        : (solo || host ? 'End game' : leaveLabel));
      exit.classList.toggle('end-game', !view.finished && (solo || host));
      if (view.finished) exit.removeAttribute('aria-haspopup');
      else exit.setAttribute('aria-haspopup', 'dialog');
      score.hidden = true;
      expanded = !newGame && !!tools.querySelector('details[open]');
      lookup = !newGame && tools.querySelector('.tiles-dict-box input');
      editing = lookup && document.activeElement === lookup;
      tools.replaceChildren();
    },
    setScoreSheet(open) {
      score.hidden = false;
      score.onclick = open;
    },
    setTableMenuContent(title, nodes) {
      for (const item of [nodes].flat().filter(Boolean)) {
        if (item.matches('button')) {
          item.classList.add('sheet-link');
          const iconKey = item.dataset.menuIcon && Object.hasOwn(menuMarks, item.dataset.menuIcon)
            ? item.dataset.menuIcon
            : (item.matches('.danger') ? 'flag' : 'cards');
          if (item.dataset.menuDetail && !item.querySelector('.menu-row-title')) {
            const label = element('span');
            label.append(element('span', 'menu-row-title', item.textContent), element('small', 'muted', item.dataset.menuDetail));
            item.replaceChildren(menuMark(iconKey), label);
          } else {
            item.prepend(menuMark(iconKey));
          }
        } else if (item.matches('.tiles-dict-box')) {
          const detail = element('details');
          const summary = element('summary', '', title);
          summary.prepend(menuMark('word'));
          detail.open = expanded;
          detail.append(summary, item);
          tools.append(detail);
          const input = item.querySelector('input');
          if (lookup) input.value = lookup.value;
          if (editing) {
            input.focus({ preventScroll: true });
            input.setSelectionRange(lookup.selectionStart, lookup.selectionEnd);
          }
          continue;
        } else if (item.matches('details')) {
          item.open = expanded;
          item.querySelector('summary').prepend(menuMark('cards'));
        }
        tools.append(item);
      }
    },
  };
}

if (typeof window !== 'undefined' && /FamilyCardHouseAndroid/.test(window.navigator.userAgent)) {
  window.fchTableBack = () => {
    const focused = document.activeElement;
    const sheet = focused?.closest('dialog[open]')
      || document.elementFromPoint(innerWidth / 2, innerHeight / 2)?.closest('dialog[open]')
      || [...document.querySelectorAll('dialog[open]')].at(-1);
    if (!sheet) {
      if (clearActiveSelection()) return true;
      const menu = document.querySelector('#menu, #btn-table-menu');
      if (!menu || menu.disabled || !menu.getClientRects().length) return false;
      menu.click();
      return true;
    }
    const target = sheet.contains(focused) ? focused : sheet;
    const escape = new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true });
    if (!target.dispatchEvent(escape) || !sheet.open) return true;
    if (sheet.requestClose) sheet.requestClose();
    else if (sheet.dispatchEvent(new Event('cancel', { cancelable: true }))) sheet.close();
    return true;
  };
}
