import { face, nertsBack, back, pip, pitchFan } from '../../web/games/pitch-deck.js';

// ============================================================================
// CORE STATIC-WIDTH 2-TIER ENGINE (PROPORTIONAL RENDERED TEXT WIDTH)
// ============================================================================

export const STATIC_NAME_SPEC = Object.freeze({
  inkWidth: 72,       // Reserved pure horizontal text width (px) at 1:1 scale
  tier1Size: 16,      // Generous primary tier (px) — avoids iOS Safari auto-zoom
  tier2Size: 12,      // Dignified single compact tier (px) — exact 4:3 integer pair
  weight: 600,
  fontFamily: 'system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif',
  serifFamily: 'ui-serif, Georgia, "Times New Roman", serif',
  serifTracking: -0.03,
});

const measureCanvas = document.createElement('canvas');
const measureCtx = measureCanvas.getContext('2d');
const graphemeSegmenter = typeof Intl !== 'undefined' && Intl.Segmenter
  ? new Intl.Segmenter('en', { granularity: 'grapheme' })
  : null;

export function graphemes(str) {
  const s = String(str ?? '');
  if (graphemeSegmenter) {
    return Array.from(graphemeSegmenter.segment(s), (seg) => seg.segment);
  }
  return Array.from(s);
}

export function measureNameWidth(text, sizePx = STATIC_NAME_SPEC.tier1Size, family = STATIC_NAME_SPEC.fontFamily, weight = STATIC_NAME_SPEC.weight) {
  measureCtx.font = `${weight} ${sizePx}px ${family}`;
  return measureCtx.measureText(String(text ?? '')).width;
}

export function normalizeLiveInput(raw) {
  let clean = '';
  let prevSpace = false;
  for (const ch of String(raw ?? '')) {
    const code = ch.codePointAt(0);
    if (code < 32 || code === 127) continue;
    if (/\s/.test(ch)) {
      if (!clean.length || prevSpace) continue;
      clean += ' ';
      prevSpace = true;
    } else {
      clean += ch;
      prevSpace = false;
    }
  }
  return clean;
}

/**
 * Evaluate a name against the static ink width using real rendered glyph widths.
 * Returns tier (1 or 2), exact font size (16 or 12), rendered width at both tiers,
 * fill ratio of the active tier, and whether it fits within the physical wall.
 */
export function evaluateName(raw, inkWidth = STATIC_NAME_SPEC.inkWidth) {
  const text = normalizeLiveInput(raw);
  const w1 = measureNameWidth(text, STATIC_NAME_SPEC.tier1Size);
  const w2 = measureNameWidth(text, STATIC_NAME_SPEC.tier2Size);
  if (w1 <= inkWidth + 0.05) {
    return {
      text,
      tier: 1,
      size: STATIC_NAME_SPEC.tier1Size,
      width: w1,
      widthT1: w1,
      widthT2: w2,
      fits: true,
      fill: Math.min(1, w1 / inkWidth),
    };
  }
  const fits = w2 <= inkWidth + 0.05;
  return {
    text,
    tier: 2,
    size: STATIC_NAME_SPEC.tier2Size,
    width: w2,
    widthT1: w1,
    widthT2: w2,
    fits,
    fill: Math.min(1, w2 / inkWidth),
  };
}

/**
 * Clamp arbitrary/pasted text to the longest grapheme prefix that physically fits
 * inside `inkWidth` at Tier 2. Returns `{ value, clipped }`.
 */
export function fitNameToWidth(raw, inkWidth = STATIC_NAME_SPEC.inkWidth) {
  const normalized = normalizeLiveInput(raw);
  if (evaluateName(normalized, inkWidth).fits) {
    return { value: normalized, clipped: false };
  }
  const parts = graphemes(normalized);
  let acc = '';
  for (const g of parts) {
    const candidate = acc + g;
    if (measureNameWidth(candidate, STATIC_NAME_SPEC.tier2Size) <= inkWidth + 0.05) {
      acc = candidate;
    } else {
      break;
    }
  }
  return { value: acc.replace(/\s+$/, ''), clipped: true };
}

export function plateHtml(rawName, { extraClass = '', scale = 1, serif = false, tag = 'span' } = {}) {
  const clean = String(rawName ?? '').trim() || 'Guest';
  const info = evaluateName(clean);
  const size = +(info.size * scale).toFixed(2);
  const cls = `sw-plate-text ${serif ? 'is-serif' : ''} is-t${info.tier} ${extraClass}`.trim();
  return `<${tag} class="${cls}" data-tier="${info.tier}" style="--sw-fs:${size}px">${escapeHtml(clean)}</${tag}>`;
}

function escapeHtml(s) {
  return String(s ?? '').replace(/[&<>"']/g, (m) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[m]));
}

// ============================================================================
// INTERACTIVE STATE & SAMPLES
// ============================================================================

const SAMPLES = [
  { name: 'May', note: 'short' },
  { name: 'Lillian', note: '7 narrow' },
  { name: 'Wanda', note: '5 wide' },
  { name: 'Grandpa', note: 'Tier 1' },
  { name: 'Uncle Bill', note: '10 narrow · T1' },
  { name: 'Uncle Bob', note: '9 wide · T2' },
  { name: 'GRANDPA', note: '7 caps · T2' },
  { name: 'Bredenstein', note: '11 · T2 edge' },
  { name: 'Christopher', note: '11 · T2 edge' },
  { name: 'Grandma Margaret', note: 'hits wall' },
  { name: 'WWWWWW', note: '6 wide · T2' },
  { name: 'iiiiiiiiiiii', note: '12 skinny · T1' },
];

const BENCHMARK_NAMES = [
  'May',
  'Lillian',
  'Wanda',
  'Grandpa',
  'Uncle Bill',
  'Uncle Bob',
  'GRANDPA',
  'Christopher',
];

const state = {
  name: 'Grandpa',
  theme: 'dark',
  viewport: 'phone', // 'phone' | 'desktop'
  showRuler: false,
  cameraOn: false,
  activeSeatIdx: 1, // 0..4 in camera pods demo
  tilesTurnIdx: 0,  // 0..3
  cribMode: '2p',   // '2p' | '4p'
  pitchMode: '5p',  // '5p' | '6p'
  compare: {
    pods: 'after',
    crib: 'after',
    tiles: 'after',
    scorepad: 'after',
    bridge: 'after',
    nerts: 'after',
  },
};

const AVATARS = [
  { skin: '#e8c1a0', hair: '#d8d5cc', shirt: '#3a6b7c', glasses: true },  // Grandpa
  { skin: '#f0cbb0', hair: '#e5ddd0', shirt: '#8f4758', glasses: false }, // May
  { skin: '#dfa882', hair: '#524034', shirt: '#4d6b47', glasses: false }, // Uncle Bob
  { skin: '#edc7a6', hair: '#3b2b23', shirt: '#6f4c7a', glasses: false }, // Christopher
  { skin: '#e4b795', hair: '#7a5233', shirt: '#3e5d84', glasses: true },  // You
];

function silhouetteSvg(idx, warm = false) {
  const a = AVATARS[idx % AVATARS.length];
  return `<svg class="sw-cam-portrait" viewBox="0 0 120 90" aria-hidden="true">
    <defs>
      <radialGradient id="room-${idx}" cx="50%" cy="32%" r="72%">
        <stop offset="0%" stop-color="${warm ? '#35564c' : '#26433a'}"/>
        <stop offset="100%" stop-color="${warm ? '#172b25' : '#0f201b'}"/>
      </radialGradient>
    </defs>
    <rect width="120" height="90" fill="url(#room-${idx})"/>
    <ellipse cx="60" cy="94" rx="40" ry="28" fill="${a.shirt}"/>
    <circle cx="60" cy="39" r="19" fill="${a.skin}"/>
    <path d="M41 37 C41 21, 79 21, 79 37 C74 29, 46 29, 41 37 Z" fill="${a.hair}"/>
    ${a.glasses ? `<g stroke="#1b2b27" stroke-width="1.6" fill="none" opacity=".7"><circle cx="53" cy="39" r="5.5"/><circle cx="67" cy="39" r="5.5"/><path d="M58.5 39 H61.5"/></g>` : ''}
    <path d="M54 47 Q60 51.5 66 47" stroke="#7d4a3a" stroke-width="1.8" stroke-linecap="round" fill="none"/>
  </svg>`;
}

const CAM_OFF_ICON = `<svg class="sw-cam-off-icon" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10.5 6H14a2 2 0 0 1 2 2v3.34l1 1L22 8v8"/><path d="M16 16a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h2"/><path d="m2 2 20 20"/></svg>`;

// ============================================================================
// WIRE LIVE STATIC-WIDTH INPUTS (DOORWAY + SETTINGS)
// ============================================================================

const editorInputs = [];

function triggerWallTock(input) {
  const plate = input.closest('.sw-editor-plate');
  if (!plate) return;
  plate.classList.remove('is-tock');
  void plate.offsetWidth;
  plate.classList.add('is-tock');
  clearTimeout(plate._tockTimer);
  plate._tockTimer = setTimeout(() => plate.classList.remove('is-tock'), 220);
}

function syncEditorVisuals(sourceInput = null) {
  const info = evaluateName(state.name);
  for (const input of editorInputs) {
    if (input !== sourceInput && input.value !== state.name) {
      input.value = state.name;
    }
    input.dataset.tier = String(info.tier);
    input.style.fontSize = `${info.size}px`;
    const plate = input.closest('.sw-editor-plate');
    if (plate) {
      plate.dataset.tier = String(info.tier);
      plate.style.setProperty('--sw-fill', `${Math.round(info.fill * 100)}%`);
    }
  }

  // Update ruler readout if visible
  const fillPct = Math.round(info.fill * 100);
  const wStr = `${info.width.toFixed(1)} / ${STATIC_NAME_SPEC.inkWidth}px`;
  for (const el of document.querySelectorAll('[data-ruler-readout]')) {
    el.innerHTML = `<span>Tier ${info.tier} · <b>${info.size}px</b></span><span>${wStr} (${fillPct}%)</span>`;
  }
  for (const el of document.querySelectorAll('[data-ruler-bar]')) {
    el.style.width = `${Math.min(100, (info.width / STATIC_NAME_SPEC.inkWidth) * 100).toFixed(1)}%`;
    el.dataset.tier = String(info.tier);
  }

  // Sync doorway CTA text
  const joinBtn = document.getElementById('doorway-join-btn');
  if (joinBtn) {
    const trimmed = state.name.trim();
    joinBtn.textContent = trimmed ? `Join Pitch as ${trimmed}` : 'Join Pitch';
  }
}

function attachStaticWidthEditor(input) {
  editorInputs.push(input);
  let lastValid = state.name;
  let lastSelStart = state.name.length;
  let lastSelEnd = state.name.length;
  let composing = false;

  const pinScroll = () => {
    if (input.scrollLeft !== 0) input.scrollLeft = 0;
  };
  const rememberSelection = () => {
    lastSelStart = input.selectionStart ?? input.value.length;
    lastSelEnd = input.selectionEnd ?? input.value.length;
    pinScroll();
  };

  input.addEventListener('keydown', rememberSelection);
  input.addEventListener('keyup', pinScroll);
  input.addEventListener('pointerup', rememberSelection);
  input.addEventListener('focus', () => {
    lastValid = state.name;
    rememberSelection();
  });

  input.addEventListener('compositionstart', () => { composing = true; });
  input.addEventListener('compositionend', () => {
    composing = false;
    handleChange('insertFromComposition');
  });

  function handleChange(inputType) {
    if (composing) return;
    const raw = input.value;
    const normalized = normalizeLiveInput(raw);
    const evaluated = evaluateName(normalized);

    if (evaluated.fits) {
      if (input.value !== normalized) {
        const delta = raw.length - normalized.length;
        const pos = Math.max(0, (input.selectionStart ?? normalized.length) - delta);
        input.value = normalized;
        input.setSelectionRange(pos, pos);
      }
      state.name = normalized;
      lastValid = normalized;
      rememberSelection();
      syncEditorVisuals(input);
      pinScroll();
      renderAllPlaces();
      return;
    }

    // Paste or autofill: keep the longest grapheme prefix that physically fits
    const isBulk = inputType === 'insertFromPaste'
      || inputType === 'insertReplacementText'
      || inputType === 'insertFromDrop'
      || raw.length - lastValid.length > 1;

    if (isBulk) {
      const fitted = fitNameToWidth(normalized);
      input.value = fitted.value;
      const end = fitted.value.length;
      input.setSelectionRange(end, end);
      state.name = fitted.value;
      lastValid = fitted.value;
      rememberSelection();
      triggerWallTock(input);
      syncEditorVisuals(input);
      pinScroll();
      renderAllPlaces();
      return;
    }

    // Single keystroke past the physical right wall: reject cleanly & hold caret in place
    input.value = lastValid;
    const clampedStart = Math.min(lastSelStart, lastValid.length);
    const clampedEnd = Math.min(lastSelEnd, lastValid.length);
    input.setSelectionRange(clampedStart, clampedEnd);
    triggerWallTock(input);
    syncEditorVisuals(input);
    pinScroll();
  }

  input.addEventListener('input', (e) => handleChange(e.inputType || ''));
  input.addEventListener('blur', () => {
    const trimmed = state.name.trim();
    if (trimmed !== state.name) {
      state.name = trimmed;
      lastValid = trimmed;
      syncEditorVisuals();
      renderAllPlaces();
    }
    pinScroll();
  });
}

// ============================================================================
// RENDER PROPORTIONAL WIDTH PROOF BARS
// ============================================================================

function renderProofBars() {
  const host = document.getElementById('proof-bars');
  if (!host) return;
  const userTrim = state.name.trim() || 'Guest';
  const rows = [
    { name: userTrim, isUser: true },
    ...BENCHMARK_NAMES.filter((n) => n.toLowerCase() !== userTrim.toLowerCase()).map((name) => ({ name, isUser: false })),
  ];

  host.innerHTML = rows.map(({ name, isUser }) => {
    const ev = evaluateName(name);
    const pct = Math.min(100, (ev.width / STATIC_NAME_SPEC.inkWidth) * 100);
    const chars = graphemes(name).length;
    return `<button type="button" class="proof-row${isUser ? ' is-user' : ''}" data-pick="${escapeHtml(name)}">
      <span class="proof-plate" title="Rendered at 1:1 72px ink width">
        <span class="sw-plate-text is-t${ev.tier}" style="--sw-fs:${ev.size}px">${escapeHtml(name)}</span>
      </span>
      <span class="proof-meta">
        <span class="proof-track">
          <span class="proof-fill is-t${ev.tier}" style="width:${pct.toFixed(1)}%"></span>
        </span>
        <span class="proof-nums">
          <span>${chars} chars</span>
          <span class="proof-tier is-t${ev.tier}">T${ev.tier} · ${ev.size}px</span>
          <span>${ev.width.toFixed(0)}/${STATIC_NAME_SPEC.inkWidth}px</span>
        </span>
      </span>
    </button>`;
  }).join('');

  for (const btn of host.querySelectorAll('[data-pick]')) {
    btn.onclick = () => pickSampleName(btn.dataset.pick);
  }
}

// ============================================================================
// RENDER ALL 6 REDESIGNED TABLETOP PLACES
// ============================================================================

function activeDisplayName() {
  return state.name.trim() || 'Grandpa';
}

function distinctPeers(preferredList) {
  const meLower = activeDisplayName().toLowerCase();
  const pool = ['May', 'Uncle Bill', 'Uncle Bob', 'Christopher', 'Grandpa', 'Aunt Sue', 'Frank', 'Lillian'];
  const used = new Set([meLower]);
  return preferredList.map((want) => {
    if (!used.has(want.toLowerCase())) {
      used.add(want.toLowerCase());
      return want;
    }
    const alt = pool.find((p) => !used.has(p.toLowerCase())) || 'Frank';
    used.add(alt.toLowerCase());
    return alt;
  });
}

function tableScale() {
  // Phone = 1:1 (72px ink, 16px / 12px); Desktop scales up cleanly (81px ink, 18px / 13.5px) — ALWAYS >= editing size!
  return state.viewport === 'desktop' ? 1.125 : 1;
}

function renderDoorwayPreviewFrame() {
  const feed = document.getElementById('doorway-cam-feed');
  if (!feed) return;
  feed.innerHTML = state.cameraOn ? silhouetteSvg(4, true) : CAM_OFF_ICON;
  feed.classList.toggle('has-video', state.cameraOn);
}

// 1. CAMERA & VIDEO SEAT PODS (5-seat strip, clickable turn beacon, evicted badges)
function renderCameraPods() {
  const host = document.getElementById('demo-pods');
  if (!host) return;
  const me = activeDisplayName();
  const scale = tableScale();
  const mode = state.compare.pods;
  const [pMay, pBill, pBob, pChris] = distinctPeers(['May', 'Uncle Bill', 'Uncle Bob', 'Christopher']);
  const seats = [
    { name: pMay, role: 'E · 13 cards', dealer: false, nerts: 13, deck: 0, peg: '#f5efe4', idx: 1 },
    { name: me, role: 'S · You', dealer: true, nerts: 8, deck: 1, peg: '#e04f47', idx: 4, isSelf: true },
    { name: pBill, role: 'W · 13 cards', dealer: false, nerts: 3, deck: 2, peg: '#f5efe4', idx: 0 },
    { name: pBob, role: 'N · 13 cards', dealer: false, nerts: 11, deck: 3, peg: '#e04f47', idx: 2 },
    { name: pChris, role: 'NE · 13 cards', dealer: false, nerts: 12, deck: 4, peg: '#f5efe4', idx: 3 },
  ];

  if (mode === 'before') {
    host.innerHTML = `
      <div class="sw-stage-phone ${state.viewport === 'desktop' ? 'is-desktop' : ''}">
        <div class="sw-pods-before-row">
          ${seats.map((s, i) => `
            <div class="sw-pod-before${i === state.activeSeatIdx ? ' is-turn' : ''}">
              <div class="sw-pod-before-frame">
                ${i === state.activeSeatIdx ? '<span class="sw-beacon">Your turn</span>' : ''}
                ${state.cameraOn ? silhouetteSvg(s.idx) : CAM_OFF_ICON}
                <span class="sw-pod-before-pill">
                  ${s.dealer ? '<span class="sw-mini-d">D</span>' : ''}
                  <span class="sw-mini-peg" style="background:${s.peg}"></span>
                  <span class="sw-pod-before-text">${escapeHtml(s.isSelf ? `${s.name} (S)` : s.name)}</span>
                </span>
              </div>
              <span class="sw-pod-sub">${escapeHtml(s.role)}</span>
            </div>
          `).join('')}
        </div>
        <p class="sw-stage-caption is-before">Before: Dealer <b>D</b>, peg dots, and <b>(S)</b> sit inside the name pill, stealing up to 31px and forcing 2-line wraps or mid-word breaks over live faces.</p>
      </div>`;
    return;
  }

  host.innerHTML = `
    <div class="sw-stage-phone ${state.viewport === 'desktop' ? 'is-desktop' : ''}">
      <div class="sw-pods-row" style="--sw-scale:${scale}">
        ${seats.map((s, i) => {
          const active = i === state.activeSeatIdx;
          return `
            <button type="button" class="sw-pod${active ? ' is-turn' : ''}${state.cameraOn ? ' has-video' : ''}" data-pod-idx="${i}">
              <span class="sw-pod-frame">
                ${active ? '<span class="sw-beacon">Your turn</span>' : ''}
                ${s.dealer ? '<span class="sw-corner-d" title="Dealer">D</span>' : ''}
                <span class="sw-corner-peg" style="background:${s.peg}" title="Team peg"></span>
                <span class="sw-pod-media">${state.cameraOn ? silhouetteSvg(s.idx) : CAM_OFF_ICON}</span>
                <span class="sw-pod-plate">${plateHtml(s.name, { scale })}</span>
              </span>
              <span class="sw-pod-sub">${escapeHtml(s.role)}</span>
            </button>`;
        }).join('')}
      </div>
      <p class="sw-stage-caption">After: Tap any chair to move the gold beacon. Badges sit on the frame corners; every nameplate holds a pure single-line <b>${Math.round(72 * scale)}px</b> ink plate on one locked optical horizon.</p>
    </div>`;

  for (const btn of host.querySelectorAll('[data-pod-idx]')) {
    btn.onclick = () => {
      state.activeSeatIdx = Number(btn.dataset.podIdx);
      renderCameraPods();
    };
  }
}

// 2. CRIBBAGE WALNUT PEGBOARD (1-row mobile breakthrough!)
function renderCribbageBoard() {
  const host = document.getElementById('demo-cribbage');
  if (!host) return;
  const me = activeDisplayName();
  const scale = tableScale();
  const mode = state.compare.crib;
  const is4p = state.cribMode === '4p';

  const [pBob, pMay, pChris] = distinctPeers(['Uncle Bob', 'May', 'Christopher']);
  const lanes = is4p
    ? [
        { names: [me, pBob], score: 87, back: 79, color: '#e04f47' },
        { names: [pMay, pChris], score: 94, back: 88, color: '#f5efe4' },
      ]
    : [
        { names: [me], score: 87, back: 79, color: '#e04f47' },
        { names: [pChris], score: 94, back: 88, color: '#f5efe4' },
      ];

  if (mode === 'before') {
    host.innerHTML = `
      <div class="sw-stage-phone ${state.viewport === 'desktop' ? 'is-desktop' : ''}">
        <div class="sw-walnut is-before">
          <div class="sw-walnut-head-before"><span>START</span><span>30</span><span>60</span><span class="skunk">90 · S</span><span>121</span></div>
          ${lanes.map((l) => `
            <div class="sw-walnut-lane-before">
              <div class="sw-walnut-row1">
                <span class="sw-peg-dot" style="background:${l.color}"></span>
                <span class="sw-walnut-old-name">${escapeHtml(l.names.join(' & '))}</span>
                <strong class="sw-walnut-score">${l.score}</strong>
              </div>
              <div class="sw-crib-track">
                <span class="sw-crib-peg is-back" style="left:${(l.back / 121 * 100).toFixed(1)}%;background:${l.color}"></span>
                <span class="sw-crib-peg is-front" style="left:${(l.score / 121 * 100).toFixed(1)}%;background:${l.color}"></span>
              </div>
            </div>`).join('')}
        </div>
        <p class="sw-stage-caption is-before">Before: Because names had no width ceiling, mobile Web collapsed the walnut board into 2 stacked rows (eating ~85px of vertical card room) while iOS crushed 4p teams into 54pt.</p>
      </div>`;
    return;
  }

  host.innerHTML = `
    <div class="sw-stage-phone ${state.viewport === 'desktop' ? 'is-desktop' : ''}">
      <div class="sw-walnut" style="--sw-scale:${scale}">
        <div class="sw-walnut-streets">
          <span></span><span>START</span><span>30</span><span>60</span><span class="skunk">90 · S</span><span>121</span><span></span>
        </div>
        ${lanes.map((l) => `
          <div class="sw-walnut-lane${is4p ? ' is-4p' : ''}">
            <span class="sw-walnut-namecell">
              <span class="sw-peg-dot" style="background:${l.color}"></span>
              <span class="sw-walnut-rail">
                ${l.names.map((n) => `<span class="sw-walnut-line">${plateHtml(n, { scale })}</span>`).join('')}
              </span>
            </span>
            <span class="sw-crib-track">
              <span class="sw-crib-peg is-back" style="left:${(l.back / 121 * 100).toFixed(1)}%;background:${l.color}"></span>
              <span class="sw-crib-peg is-front" style="left:${(l.score / 121 * 100).toFixed(1)}%;background:${l.color}"></span>
            </span>
            <strong class="sw-walnut-score">${l.score}</strong>
          </div>`).join('')}
      </div>
      <p class="sw-stage-caption">After: A locked <b>${Math.round(72 * scale)}px</b> inlaid nameplate rail reclaims a sleek single-row walnut pegboard even on a 390px phone — and 4-player partners stack cleanly with zero ellipsis.</p>
    </div>`;
}

// 3. TILES 2x2 TURN HEADER (Restores crossed-out prior score!)
function renderTilesHeader() {
  const host = document.getElementById('demo-tiles');
  if (!host) return;
  const me = activeDisplayName();
  const scale = tableScale();
  const mode = state.compare.tiles;
  const [pMay, pBob, pChris] = distinctPeers(['May', 'Uncle Bob', 'Christopher']);
  const players = [
    { name: me, prior: 12, total: 29, idx: 4 },
    { name: pMay, prior: 18, total: 34, idx: 1 },
    { name: pBob, prior: 9, total: 21, idx: 2 },
    { name: pChris, prior: null, total: 14, idx: 3 },
  ];

  if (mode === 'before') {
    host.innerHTML = `
      <div class="sw-stage-phone is-tiles-felt ${state.viewport === 'desktop' ? 'is-desktop' : ''}">
        <div class="sw-tiles-grid is-before">
          ${players.map((p, i) => `
            <div class="sw-tiles-cell${i === state.tilesTurnIdx ? ' is-active' : ''}">
              <span class="sw-tiles-arrow">${i === state.tilesTurnIdx ? '➜' : ''}</span>
              <span class="sw-tiles-cam-before">
                ${state.cameraOn ? silhouetteSvg(p.idx) : CAM_OFF_ICON}
                <span class="sw-tiles-name-before">${escapeHtml(p.name)}</span>
              </span>
              <span class="sw-tiles-score-before"><em>${p.total}</em></span>
            </div>`).join('')}
        </div>
        <div class="sw-tiles-rim-preview"></div>
        <p class="sw-stage-caption is-before">Before: Bloated 103px camera pods squeezed the score slot down to 41px, forcing phones to hide the hand-crossed previous score.</p>
      </div>`;
    return;
  }

  host.innerHTML = `
    <div class="sw-stage-phone is-tiles-felt ${state.viewport === 'desktop' ? 'is-desktop' : ''}">
      <div class="sw-tiles-grid" style="--sw-scale:${scale}">
        ${players.map((p, i) => {
          const active = i === state.tilesTurnIdx;
          return `
            <button type="button" class="sw-tiles-cell${active ? ' is-active' : ''}" data-tiles-idx="${i}">
              <span class="sw-tiles-arrow" aria-hidden="true">${active ? '➜' : ''}</span>
              <span class="sw-tiles-cam">
                <span class="sw-pod-media">${state.cameraOn ? silhouetteSvg(p.idx) : CAM_OFF_ICON}</span>
                <span class="sw-pod-plate">${plateHtml(p.name, { scale })}</span>
              </span>
              <span class="sw-tiles-tally">
                ${p.prior != null ? `<span class="sw-tiles-prior">${p.prior}</span>` : ''}
                <span class="sw-tiles-total">${p.total}</span>
              </span>
            </button>`;
        }).join('')}
      </div>
      <div class="sw-tiles-rim-preview">
        <span class="sw-tile-sq is-tw">2W</span><span class="sw-tile-sq"></span>
        <span class="sw-tile-sq is-tile">F<sub>4</sub></span><span class="sw-tile-sq is-tile">A<sub>1</sub></span><span class="sw-tile-sq is-tile">M<sub>3</sub></span>
        <span class="sw-tile-sq"></span><span class="sw-tile-sq is-tl">2L</span>
      </div>
      <p class="sw-stage-caption">After: Tap any seat to move the gold arrow. Tightening the camera plate to exact static width hands <b>+25px</b> straight back to the tally — restoring the crossed-out prior score on phones.</p>
    </div>`;

  for (const btn of host.querySelectorAll('[data-tiles-idx]')) {
    btn.onclick = () => {
      state.tilesTurnIdx = Number(btn.dataset.tilesIdx);
      renderTilesHeader();
    };
  }
}

// 4. PITCH TRIO: 5-SEAT CHAIRS + BID SLIP + OVERLAPPING TRICK CASCADE
function renderPitchTrio() {
  const host = document.getElementById('demo-pitch');
  if (!host) return;
  const me = activeDisplayName();
  const scale = tableScale();
  const is6p = state.pitchMode === '6p';

  const [pMay, pBob, pChris, pBill] = distinctPeers(['May', 'Uncle Bob', 'Christopher', 'Uncle Bill']);
  const trickPlays = [
    { name: pMay, card: { rank: 'three', suit: 'hearts' }, led: true, won: false },
    { name: me, card: { rank: 'ace', suit: 'hearts' }, led: false, won: true },
    { name: pBob, card: { rank: 'jack', suit: 'diamonds' }, led: false, won: false },
    { name: pChris, card: { joker: 'high' }, led: false, won: false },
    { name: pBill, card: { rank: 'ten', suit: 'hearts' }, led: false, won: false },
  ];

  const partners = is6p ? [pBob, pMay] : [pBob];

  host.innerHTML = `
    <div class="sw-stage-phone is-pitch-felt ${state.viewport === 'desktop' ? 'is-desktop' : ''}" style="--sw-scale:${scale}">
      <div class="sw-pitch-top-row">
        ${[
          { name: pMay, idx: 1, cards: 5 },
          { name: pBob, idx: 2, cards: 5 },
          { name: pChris, idx: 3, cards: 4, turn: true },
          { name: pBill, idx: 0, cards: 5 },
        ].map((p) => `
          <div class="sw-pitch-chair${p.turn ? ' is-turn' : ''}">
            <div class="sw-pod-frame sw-pitch-cam">
              ${p.turn ? '<span class="sw-beacon">Plays</span>' : ''}
              <span class="sw-pod-media">${state.cameraOn ? silhouetteSvg(p.idx) : CAM_OFF_ICON}</span>
              <span class="sw-pod-plate">${plateHtml(p.name, { scale })}</span>
            </div>
            <div class="sw-mini-backs">${Array.from({ length: p.cards }, () => `<span class="sw-mini-back">${back}</span>`).join('')}</div>
          </div>
        `).join('')}
      </div>

      <div class="sw-trick-stage">
        <div class="sw-trick-cascade">
          ${trickPlays.map((tp, i) => `
            <div class="sw-trick-slot${tp.won ? ' is-won' : ''}${i % 2 === 0 ? ' is-above' : ' is-below'}" style="--idx:${i}">
              <span class="sw-trick-owner${tp.won ? ' is-won' : ''}">${plateHtml(tp.name, { scale })}</span>
              <span class="sw-trick-card">${face({ face: tp.card })}</span>
            </div>
          `).join('')}
        </div>
      </div>

      <div class="sw-pitch-foot">
        <div class="sw-bid-slip">
          <div class="sw-slip-col">
            <span class="sw-slip-lbl">Bidder</span>
            <span class="sw-slip-name">${plateHtml(me, { scale })}</span>
          </div>
          <div class="sw-slip-col sw-slip-bid">
            <span class="sw-slip-lbl">Bid</span>
            <b class="sw-slip-num">8</b>
          </div>
          <div class="sw-slip-col sw-slip-suit">
            <span class="sw-slip-lbl">Trump</span>
            <span class="sw-slip-pip">${pip('hearts')}</span>
          </div>
          <div class="sw-slip-col">
            <span class="sw-slip-lbl">With</span>
            <span class="sw-slip-partners">
              ${partners.map((p) => `<span class="sw-slip-name">${plateHtml(p, { scale })}</span>`).join('')}
            </span>
          </div>
        </div>
      </div>
      <p class="sw-stage-caption">Pure single-line chair plates, alternating above/below trick plates (zero collision across 5 cards, mint winner highlight with no <b>✓</b> prefix), and a fixed-footprint Bid Slip that stacks 3v3 partners cleanly.</p>
    </div>`;
}

// 5. PAPER SCORE PADS, BRIDGE T-PAD & AUCTION, PEEKING EDGE
function renderScorePadsAndBridge() {
  const host = document.getElementById('demo-scorepad');
  if (!host) return;
  const me = activeDisplayName();
  const scale = tableScale();
  const mode = state.compare.scorepad;

  const [pMay, pBill, pBob, pChris] = distinctPeers(['May', 'Uncle Bill', 'Uncle Bob', 'Christopher']);
  const cols = [
    { name: me, scores: [11, 24, 38], win: false },
    { name: pMay, scores: [6, 17, 29], win: false },
    { name: pBill, scores: [9, 21, 53], win: true },
    { name: pBob, scores: [4, 15, 22], win: false },
    { name: pChris, scores: [8, 19, 31], win: false },
  ];

  const slashSvg = `<svg class="sw-slash" viewBox="0 0 40 22" preserveAspectRatio="none" aria-hidden="true"><path d="M 1 18 Q 20 11 39 5" fill="none" stroke="rgba(78,68,58,0.82)" stroke-width="1.9" stroke-linecap="round"/></svg>`;

  host.innerHTML = `
    <div class="sw-scorepad-bundle ${state.viewport === 'desktop' ? 'is-desktop' : ''}" style="--sw-scale:${scale}">
      <div class="sw-paper-sheet${mode === 'before' ? ' is-before' : ''}">
        <table class="sw-paper-table">
          <thead>
            <tr>
              ${cols.map((c) => `
                <th><span class="sw-paper-hdr">${mode === 'before'
                  ? `<span class="sw-paper-before-hdr">${escapeHtml(c.name)}</span>`
                  : plateHtml(c.name, { scale, serif: true })}</span></th>
              `).join('')}
            </tr>
          </thead>
          <tbody>
            ${[0, 1, 2].map((r) => `
              <tr>
                ${cols.map((c) => {
                  const val = c.scores[r];
                  const crossed = r < 2;
                  const won = r === 2 && c.win;
                  return `<td><span class="sw-score-num${crossed ? ' is-crossed' : ''}${won ? ' is-won' : ''}">${val}${crossed ? slashSvg : ''}</span></td>`;
                }).join('')}
              </tr>`).join('')}
          </tbody>
        </table>
      </div>

      <div class="sw-bridge-pair">
        <div class="sw-bridge-auction">
          <table class="sw-auction-table">
            <thead>
              <tr>
                ${[
                  { dir: 'N', name: pBob, active: false },
                  { dir: 'E', name: pMay, active: false },
                  { dir: 'S', name: me, active: true },
                  { dir: 'W', name: pChris, active: false },
                ].map((seat) => `
                  <th class="${seat.active ? 'is-active' : ''}">
                    <span class="sw-compass">${seat.dir}</span>
                    <span class="sw-auction-name">${plateHtml(seat.name, { scale })}</span>
                  </th>`).join('')}
              </tr>
            </thead>
            <tbody>
              <tr><td>1♠</td><td>Pass</td><td class="is-call">2♥</td><td>Pass</td></tr>
              <tr><td>4♥</td><td>Pass</td><td>Pass</td><td>Pass</td></tr>
            </tbody>
          </table>
        </div>

        <div class="sw-paper-tpad">
          <div class="sw-tpad-col">
            <div class="sw-tpad-side">WE</div>
            <div class="sw-tpad-partners">
              <span>${plateHtml(me, { scale, serif: true })}</span>
              <span>${plateHtml(pBob, { scale, serif: true })}</span>
            </div>
            <div class="sw-tpad-above">30</div>
            <div class="sw-tpad-line"></div>
            <div class="sw-tpad-below">120</div>
          </div>
          <div class="sw-tpad-divider"></div>
          <div class="sw-tpad-col">
            <div class="sw-tpad-side">THEY</div>
            <div class="sw-tpad-partners">
              <span>${plateHtml(pMay, { scale, serif: true })}</span>
              <span>${plateHtml(pChris, { scale, serif: true })}</span>
            </div>
            <div class="sw-tpad-above">50</div>
            <div class="sw-tpad-line"></div>
            <div class="sw-tpad-below">60</div>
          </div>
        </div>
      </div>

      <div class="sw-peek-wrap">
        <span class="sw-peek-felt-label">Peeking score edge (constant ${Math.round(88 * scale)}px footprint — zero ellipsis)</span>
        <div class="sw-peek-card">
          <div class="sw-peek-mine">
            <span class="sw-peek-hdr">${plateHtml(me, { scale, serif: true })}</span>
            <span class="sw-peek-old">24${slashSvg}</span>
            <strong class="sw-peek-now">38</strong>
          </div>
          <div class="sw-peek-bleed" aria-hidden="true">
            <span class="sw-peek-hdr">${plateHtml(pMay, { scale, serif: true })}</span>
            <span class="sw-peek-old">17</span>
            <strong class="sw-peek-now">29</strong>
          </div>
        </div>
      </div>
    </div>`;
}

// 6. NERTS 5-PLAYER ROW & ROLLING GREEN SHUFFLE
function renderNertsAndRollingGreen() {
  const host = document.getElementById('demo-nerts-rg');
  if (!host) return;
  const me = activeDisplayName();
  const scale = tableScale();
  const mode = state.compare.nerts;

  const [pMay, pBob, pChris, pBill] = distinctPeers(['May', 'Uncle Bob', 'Christopher', 'Uncle Bill']);
  const nertsOpps = [
    { name: pMay, pile: 13, pts: 14, deck: 0, idx: 1 },
    { name: pBob, pile: 2, pts: 28, deck: 1, idx: 2, urgent: true },
    { name: pChris, pile: 9, pts: 19, deck: 2, idx: 3 },
    { name: pBill, pile: 11, pts: 16, deck: 3, idx: 0 },
  ];

  const rgSeats = [
    { name: pMay, idx: 1, status: '' },
    { name: pBob, idx: 2, status: 'Knocked', knocked: true },
    { name: pChris, idx: 3, status: '', turn: true },
    { name: pBill, idx: 0, status: 'Dealer' },
  ];

  host.innerHTML = `
    <div class="sw-duo-grid">
      <div class="sw-stage-phone ${state.viewport === 'desktop' ? 'is-desktop' : ''}" style="--sw-scale:${scale}">
        <div class="sw-sub-kicker">Nerts · 5-player phone row</div>
        ${mode === 'before' ? `
          <div class="sw-nerts-before-row">
            ${nertsOpps.map((o) => `
              <div class="sw-nerts-before-pod">
                <span class="sw-nerts-cnt${o.urgent ? ' is-urgent' : ''}">${o.pile}</span>
                ${state.cameraOn ? silhouetteSvg(o.idx) : CAM_OFF_ICON}
                <span class="sw-nerts-before-bar"><span class="sw-deck-inline">${nertsBack(o.deck)}</span><span>${escapeHtml(o.name)}</span></span>
              </div>`).join('')}
          </div>
          <p class="sw-stage-caption is-before">Before: Inline deck-back swatches stole 20px inside the name pill, wrapping <b>Uncle Bob</b> and squeezing 4 opponents off the right edge of a 390px phone.</p>
        ` : `
          <div class="sw-nerts-row">
            ${nertsOpps.map((o) => `
              <div class="sw-nerts-pod">
                <div class="sw-pod-frame sw-nerts-frame">
                  <span class="sw-deck-flank" title="Deck pattern">${nertsBack(o.deck)}</span>
                  <span class="sw-nerts-cnt${o.urgent ? ' is-urgent' : ''}">${o.pile}</span>
                  <span class="sw-pod-media">${state.cameraOn ? silhouetteSvg(o.idx) : CAM_OFF_ICON}</span>
                  <span class="sw-pod-plate">${plateHtml(o.name, { scale })}</span>
                </div>
                <span class="sw-pod-sub">${o.pts} pts</span>
              </div>`).join('')}
          </div>
          <div class="sw-nerts-self-row">
            <div class="sw-nerts-pod is-self">
              <div class="sw-pod-frame sw-nerts-frame">
                <span class="sw-deck-flank">${nertsBack(4)}</span>
                <span class="sw-pod-media">${state.cameraOn ? silhouetteSvg(4, true) : CAM_OFF_ICON}</span>
                <span class="sw-pod-plate">${plateHtml(me, { scale })}</span>
              </div>
              <span class="sw-pod-sub">22 pts</span>
            </div>
            <div class="sw-nerts-stock">${back}<span>Stock 31</span></div>
          </div>
          <p class="sw-stage-caption">After: Each player’s fabric deck back peeks cleanly on the top-left corner, leaving the full <b>${Math.round(72 * scale)}px</b> nameplate pure — all 4 opponents fit cleanly on 390px with zero scroll.</p>
        `}
      </div>

      <div class="sw-stage-phone is-rg-felt ${state.viewport === 'desktop' ? 'is-desktop' : ''}" style="--sw-scale:${scale}">
        <div class="sw-sub-kicker">Rolling Green Shuffle · Open ring chairs</div>
        <div class="sw-rg-row">
          ${rgSeats.map((s) => `
            <div class="sw-rg-seat${s.turn ? ' is-turn' : ''}">
              <div class="sw-pod-frame sw-rg-frame">
                ${s.turn ? '<span class="sw-rg-tri" aria-hidden="true"></span>' : ''}
                <span class="sw-pod-media">${state.cameraOn ? silhouetteSvg(s.idx) : CAM_OFF_ICON}</span>
                <span class="sw-pod-plate">${plateHtml(s.name, { scale })}</span>
              </div>
              <span class="sw-rg-sub${s.knocked ? ' is-knocked' : ''}">${escapeHtml(s.status || '\u00a0')}</span>
            </div>`).join('')}
        </div>
        <div class="sw-rg-ring-mini" aria-hidden="true">
          ${Array.from({ length: 18 }, (_, i) => {
            const ang = (i / 18) * Math.PI * 2;
            const x = 50 + Math.cos(ang) * 39;
            const y = 50 + Math.sin(ang) * 34;
            const rot = Math.round((ang * 180) / Math.PI + 90 + ((i % 3) - 1) * 14);
            return `<span class="sw-ring-card" style="left:${x.toFixed(1)}%;top:${y.toFixed(1)}%;--rot:${rot}deg">${nertsBack(i % 6)}</span>`;
          }).join('')}
        </div>
        <div class="sw-rg-self">
          <div class="sw-pod-frame sw-rg-frame">
            <span class="sw-pod-media">${state.cameraOn ? silhouetteSvg(4, true) : CAM_OFF_ICON}</span>
            <span class="sw-pod-plate">${plateHtml(me, { scale })}</span>
          </div>
        </div>
        <p class="sw-stage-caption">The sliding gold turn triangle parks cleanly outside the fixed-width frame (never stealing 14pt inside the caption), and deterministic pod widths keep ring cards clear of every nameplate.</p>
      </div>
    </div>`;
}

function renderAllPlaces() {
  renderProofBars();
  renderDoorwayPreviewFrame();
  renderCameraPods();
  renderCribbageBoard();
  renderTilesHeader();
  renderPitchTrio();
  renderScorePadsAndBridge();
  renderNertsAndRollingGreen();
}

function pickSampleName(raw) {
  const fitted = fitNameToWidth(raw);
  state.name = fitted.value;
  syncEditorVisuals();
  if (fitted.clipped) {
    for (const input of editorInputs) triggerWallTock(input);
  }
  renderAllPlaces();
  for (const chip of document.querySelectorAll('[data-sample-chip]')) {
    chip.setAttribute('aria-pressed', String(chip.dataset.sampleChip === raw));
  }
}

// ============================================================================
// BOOTSTRAP CONTROLS
// ============================================================================

export function initDemo() {
  // Mount Pitch 3-card fan in doorway
  const doorFan = document.getElementById('doorway-fan');
  if (doorFan) doorFan.innerHTML = pitchFan({ points_mode: 'thirteen' });

  // Mount sample chips
  const chipHost = document.getElementById('sample-chips');
  if (chipHost) {
    chipHost.innerHTML = SAMPLES.map((s) => `
      <button type="button" class="sw-chip" data-sample-chip="${escapeHtml(s.name)}" aria-pressed="${s.name === state.name}">
        <b>${escapeHtml(s.name)}</b><span>${escapeHtml(s.note)}</span>
      </button>`).join('');
    for (const btn of chipHost.querySelectorAll('[data-sample-chip]')) {
      btn.onclick = () => pickSampleName(btn.dataset.sampleChip);
    }
  }

  // Attach live static-width editors
  for (const input of document.querySelectorAll('.sw-live-input')) {
    input.value = state.name;
    attachStaticWidthEditor(input);
  }

  // Theme switch
  for (const btn of document.querySelectorAll('[data-set-theme]')) {
    btn.onclick = () => {
      state.theme = btn.dataset.setTheme;
      document.documentElement.dataset.theme = state.theme;
      for (const b of document.querySelectorAll('[data-set-theme]')) {
        b.setAttribute('aria-pressed', String(b.dataset.setTheme === state.theme));
      }
    };
  }

  // Viewport scale switch
  for (const btn of document.querySelectorAll('[data-set-viewport]')) {
    btn.onclick = () => {
      state.viewport = btn.dataset.setViewport;
      document.body.dataset.viewport = state.viewport;
      for (const b of document.querySelectorAll('[data-set-viewport]')) {
        b.setAttribute('aria-pressed', String(b.dataset.setViewport === state.viewport));
      }
      renderAllPlaces();
    };
  }

  // Ruler overlay toggle
  const rulerBtn = document.getElementById('toggle-ruler');
  if (rulerBtn) {
    rulerBtn.onclick = () => {
      state.showRuler = !state.showRuler;
      document.body.classList.toggle('show-ruler', state.showRuler);
      rulerBtn.setAttribute('aria-pressed', String(state.showRuler));
    };
  }

  // Camera preview toggle (both top bar + inside doorway)
  const syncCameraButtons = () => {
    for (const b of document.querySelectorAll('[data-toggle-camera]')) {
      b.setAttribute('aria-pressed', String(state.cameraOn));
      if (b.dataset.doorCam === 'true') {
        b.textContent = state.cameraOn ? 'Camera on' : 'Camera off';
      }
    }
  };
  for (const btn of document.querySelectorAll('[data-toggle-camera]')) {
    btn.onclick = () => {
      state.cameraOn = !state.cameraOn;
      syncCameraButtons();
      renderAllPlaces();
    };
  }
  syncCameraButtons();

  // Before / After toggles
  for (const btn of document.querySelectorAll('[data-compare]')) {
    btn.onclick = () => {
      const [section, val] = btn.dataset.compare.split(':');
      state.compare[section] = val;
      for (const b of document.querySelectorAll(`[data-compare^="${section}:"]`)) {
        b.setAttribute('aria-pressed', String(b.dataset.compare === `${section}:${val}`));
      }
      renderAllPlaces();
    };
  }

  // Cribbage 2p / 4p toggle
  for (const btn of document.querySelectorAll('[data-crib-mode]')) {
    btn.onclick = () => {
      state.cribMode = btn.dataset.cribMode;
      for (const b of document.querySelectorAll('[data-crib-mode]')) {
        b.setAttribute('aria-pressed', String(b.dataset.cribMode === state.cribMode));
      }
      renderCribbageBoard();
    };
  }

  // Pitch 5p / 6p toggle
  for (const btn of document.querySelectorAll('[data-pitch-mode]')) {
    btn.onclick = () => {
      state.pitchMode = btn.dataset.pitchMode;
      for (const b of document.querySelectorAll('[data-pitch-mode]')) {
        b.setAttribute('aria-pressed', String(b.dataset.pitchMode === state.pitchMode));
      }
      renderPitchTrio();
    };
  }

  syncEditorVisuals();
  renderAllPlaces();
}

initDemo();
