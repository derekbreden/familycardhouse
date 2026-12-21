import { renderCardEl } from './games/common.js';

const key = 'fch_personal_prefs_v1';
const defaults = {
  display_name: '', index_size: 'large', handedness: 'right', high_contrast: false,
  appearance: 'system', video_layout: 'around_table', auto_join_audio: true,
  auto_join_camera: true, prefer_low_bandwidth: false,
};
const sizes = [['standard', 'Standard'], ['large', 'Large'], ['extra_large', 'Extra Large']];
const hands = [['right', 'Right'], ['left', 'Left']];
const rooms = [['system', 'Match device'], ['dark', 'Dark parlor'], ['light', 'Light card room']];
const layouts = [
  ['around_table', 'Around the table'], ['top_strip', 'Across the top'],
  ['side_dock', 'Along the side'], ['floating_tiles', 'Floating'],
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
  if (typeof raw?.display_name === 'string') prefs.display_name = raw.display_name.trim().slice(0, 32);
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
  document.querySelector('meta[name=theme-color]')?.setAttribute('content', theme === 'dark' ? '#0b251e' : '#f1ede4');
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

export function sheet(id, title, action = 'Done') {
  const dialog = element('dialog', 'sheet');
  dialog.id = id;
  dialog.setAttribute('aria-labelledby', id + '-title');
  const head = element('div', 'sheet-head');
  const heading = element('h2', '', title);
  heading.id = id + '-title';
  const done = element('button', 'plain', action);
  heading.tabIndex = -1;
  heading.autofocus = true;
  done.onclick = () => dialog.close();
  const body = element('div', 'sheet-body');
  head.append(heading, done);
  dialog.append(head, body);
  document.body.append(dialog);
  dialog.addEventListener('close', () => dialog.remove(), { once: true });
  return { dialog, head, heading, done, body };
}

export function confirmChoice({ title, message, action, danger = false }) {
  return new Promise(resolve => {
    const { dialog, done, body } = sheet('confirm-choice', title, 'Cancel');
    const ok = element('button', 'btn primary' + (danger ? ' destructive' : ''), action);
    ok.onclick = () => dialog.close('yes');
    body.append(element('p', '', message), ok);
    dialog.addEventListener('close', () => resolve(dialog.returnValue === 'yes'), { once: true });
    dialog.showModal();
    done.focus();
  });
}

// Native radio groups handle tab, arrow keys and screen readers even on a narrow sheet.
export function choice(key, title, options, current, change) {
  const row = element('div', 'sheet-row choice-row');
  const group = element('div', 'choices');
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
  row.append(element('span', '', title), group);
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

function picker(key, title, options, current, change) {
  const label = element('label', 'sheet-row');
  const select = element('select');
  select.name = key;
  for (const [value, text] of options) select.add(new Option(text, value, false, current === value));
  select.onchange = () => change(key, select.value);
  label.append(element('span', '', title), select);
  return label;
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

export function openDeck({ prefs = loadPrefs(), kind, onChange, solo = false } = {}) {
  const { dialog, body } = sheet('prefs-dialog', 'Settings');
  function change(name, value) {
    prefs = savePrefs(name ? { ...prefs, [name]: value } : defaults);
    onChange?.(prefs);
  }

  function draw() {
    const name = element('label', 'sheet-row');
    const input = element('input');
    input.type = 'text';
    input.name = 'display_name';
    input.maxLength = 32;
    input.value = prefs.display_name;
    input.autocomplete = 'given-name';
    input.onchange = () => {
      change('display_name', input.value);
      input.value = prefs.display_name;
    };
    name.append(element('span', '', 'Your name'), input);
    const reset = element('button', 'plain danger', 'Reset settings');
    reset.onclick = async () => {
      if (await confirmChoice({
        title: 'Reset settings?', action: 'Reset settings', danger: true,
        message: 'Clear your saved name and restore card, appearance, and video settings on this device?',
      })) {
        change();
        draw();
        body.scrollTop = 0;
        dialog.querySelector('.sheet-head button').focus();
      }
    };
    body.replaceChildren(
      preview(kind),
      choice('index_size', 'Card & tile size', sizes, prefs.index_size, change),
      choice('high_contrast', 'Suit colors', [[false, 'Classic'], [true, '4-Color']], prefs.high_contrast, change),
      choice('handedness', 'Playing hand', hands, prefs.handedness, change),
      picker('appearance', 'Appearance', rooms, prefs.appearance, change),
    );
    if (!solo) {
      body.append(
        element('h3', '', 'Your seat & video'),
        name,
        picker('video_layout', 'Video layout', layouts, prefs.video_layout, change),
        toggle('auto_join_audio', 'Join with microphone', prefs.auto_join_audio, change),
        toggle('auto_join_camera', 'Join with camera', prefs.auto_join_camera, change),
        toggle('prefer_low_bandwidth', 'Use less data for video', prefs.prefer_low_bandwidth, change),
      );
    } else {
      body.append(name);
    }
    body.append(reset);
  }
  draw();
  dialog.showModal();
  return dialog;
}
