/**
 * Canonical 2-tier proportional rendered-width player display-name contract.
 *
 * Every player name shares one reserved horizontal ink width (`PLAYER_NAME_INK_WIDTH = 72px`
 * at 1:1 scale) with exactly two dignified tiers:
 *   - Tier 1: `16px` (`<= 72px`, i.e., `<= 4.50em`)
 *   - Tier 2: `12px` (`<= 72px`, i.e., `<= 6.00em`, ratio `0.75`)
 *
 * Both the Tier 1 -> Tier 2 step and the hard right-wall limit are driven by actual
 * rendered glyph width (Canvas `measureText` in browsers, with an empirically calibrated
 * 600-weight em-advance fallback in headless runtimes). Every rendered occurrence of a
 * player's name is guaranteed `>=` the size seen while editing, on one unbroken line.
 */

export const PLAYER_NAME_INK_WIDTH = 72;
export const PLAYER_NAME_TIER1_SIZE = 16;
export const PLAYER_NAME_TIER2_SIZE = 12;
export const MAX_PLAYER_NAME_CODEPOINTS = 24;
/** @deprecated Backwards-compatible alias for maximum safe Unicode codepoint count. */
export const MAX_PLAYER_NAME_LENGTH = MAX_PLAYER_NAME_CODEPOINTS;

export const PLAYER_NAME_FONT_WEIGHT = 600;
export const PLAYER_NAME_FONT_FAMILY =
  'system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';

export const PLAYER_NAME_TIERS = Object.freeze([
  Object.freeze({ index: 0, tier: 1, maxEm: 4.5, size: PLAYER_NAME_TIER1_SIZE, ratio: 1 }),
  Object.freeze({
    index: 1,
    tier: 2,
    maxEm: 6.0,
    size: PLAYER_NAME_TIER2_SIZE,
    ratio: PLAYER_NAME_TIER2_SIZE / PLAYER_NAME_TIER1_SIZE,
  }),
]);

// Empirically calibrated against 600-weight SF Pro / Segoe UI / Arial (em advance per glyph).
const CHAR_EM_ADVANCE = Object.freeze({
  ' ': 0.246,
  '!': 0.322,
  "'": 0.311,
  '\u2019': 0.311,
  '-': 0.46,
  '.': 0.311,
  '&': 0.714,
  '_': 0.593,
  '0': 0.647, '1': 0.476, '2': 0.61, '3': 0.635, '4': 0.653,
  '5': 0.629, '6': 0.648, '7': 0.573, '8': 0.656, '9': 0.648,
  A: 0.693, B: 0.662, C: 0.713, D: 0.721, E: 0.594, F: 0.569, G: 0.736,
  H: 0.75, I: 0.282, J: 0.561, K: 0.673, L: 0.566, M: 0.876, N: 0.74,
  O: 0.762, P: 0.641, Q: 0.762, R: 0.661, S: 0.643, T: 0.632, U: 0.733,
  V: 0.686, W: 0.976, X: 0.693, Y: 0.671, Z: 0.651,
  a: 0.558, b: 0.62, c: 0.559, d: 0.62, e: 0.571, f: 0.373, g: 0.614,
  h: 0.598, i: 0.254, j: 0.254, k: 0.563, l: 0.261, m: 0.892, n: 0.593,
  o: 0.59, p: 0.615, q: 0.615, r: 0.397, s: 0.533, t: 0.376, u: 0.593,
  v: 0.55, w: 0.803, x: 0.542, y: 0.56, z: 0.538,
});

let cachedMeasureCtx = undefined;
const graphemeSegmenter =
  typeof Intl !== 'undefined' && Intl.Segmenter
    ? new Intl.Segmenter('en', { granularity: 'grapheme' })
    : null;

function getMeasureCtx() {
  if (cachedMeasureCtx !== undefined) return cachedMeasureCtx;
  try {
    if (typeof document !== 'undefined' && typeof document.createElement === 'function') {
      const ctx = document.createElement('canvas')?.getContext?.('2d') || null;
      cachedMeasureCtx = ctx;
      return ctx;
    }
  } catch {}
  cachedMeasureCtx = null;
  return null;
}

function splitGraphemes(str) {
  const text = String(str ?? '');
  if (graphemeSegmenter) {
    return Array.from(graphemeSegmenter.segment(text), (seg) => seg.segment);
  }
  return Array.from(text);
}

function estimateCharEm(ch) {
  if (Object.hasOwn(CHAR_EM_ADVANCE, ch)) return CHAR_EM_ADVANCE[ch];
  const cp = ch.codePointAt(0) ?? 0;
  // Combine marks take 0 advance; wide CJK / emoji take ~1.0em; extended Latin averages ~0.60em.
  if ((cp >= 0x0300 && cp <= 0x036f) || cp === 0xfe0f || cp === 0x200d) return 0;
  if (cp >= 0x1100 && (cp >= 0x1f000 || cp >= 0x2e80)) return 1.0;
  if (ch.length > 1) return 1.0;
  return ch === ch.toUpperCase() && ch !== ch.toLowerCase() ? 0.68 : 0.58;
}

/**
 * Measures rendered pixel advance of `text` at `sizePx` (using real Canvas 2D
 * `measureText` in browsers and the calibrated proportional table in Node/SSR).
 */
export function measurePlayerNameWidth(text, sizePx = PLAYER_NAME_TIER1_SIZE) {
  const s = String(text ?? '');
  if (!s) return 0;
  const ctx = getMeasureCtx();
  if (ctx) {
    ctx.font = `${PLAYER_NAME_FONT_WEIGHT} ${sizePx}px ${PLAYER_NAME_FONT_FAMILY}`;
    return ctx.measureText(s).width;
  }
  let em = 0;
  for (const ch of s) em += estimateCharEm(ch);
  return em * sizePx;
}

/**
 * Strips control characters, prevents leading spaces, and collapses consecutive spaces
 * while preserving a single trailing space during live typing (e.g. `"Uncle "`).
 */
export function normalizePlayerNameLive(raw) {
  if (typeof raw !== 'string') return '';
  let out = '';
  let prevSpace = false;
  for (const ch of raw) {
    const code = ch.codePointAt(0) ?? 0;
    if (code < 32 || code === 127) {
      if (ch === '\r' || ch === '\n' || ch === '\t') {
        if (out.length && !prevSpace) {
          out += ' ';
          prevSpace = true;
        }
      }
      continue;
    }
    if (/\s/.test(ch)) {
      if (!out.length || prevSpace) continue;
      out += ' ';
      prevSpace = true;
    } else {
      out += ch;
      prevSpace = false;
    }
  }
  return out;
}

/**
 * Evaluates a player name against the reserved `inkWidth` (default `72px`) across the
 * 2 canonical tiers (`16px` and `12px`).
 */
export function evaluatePlayerName(raw, inkWidth = PLAYER_NAME_INK_WIDTH) {
  const text = normalizePlayerNameLive(String(raw ?? ''));
  const w1 = measurePlayerNameWidth(text, PLAYER_NAME_TIER1_SIZE);
  const w2 = measurePlayerNameWidth(text, PLAYER_NAME_TIER2_SIZE);
  const cpCount = Array.from(text).length;
  if (w1 <= inkWidth + 0.05 && cpCount <= MAX_PLAYER_NAME_CODEPOINTS) {
    return {
      text,
      index: 0,
      tier: 1,
      size: PLAYER_NAME_TIER1_SIZE,
      ratio: 1,
      width: w1,
      widthT1: w1,
      widthT2: w2,
      fits: true,
      fill: Math.min(1, w1 / inkWidth),
    };
  }
  const fits = w2 <= inkWidth + 0.05 && cpCount <= MAX_PLAYER_NAME_CODEPOINTS;
  return {
    text,
    index: 1,
    tier: 2,
    size: PLAYER_NAME_TIER2_SIZE,
    ratio: PLAYER_NAME_TIER2_SIZE / PLAYER_NAME_TIER1_SIZE,
    width: w2,
    widthT1: w1,
    widthT2: w2,
    fits,
    fill: Math.min(1, w2 / inkWidth),
  };
}

/**
 * Retains the longest grapheme prefix of `raw` that physically fits within `inkWidth`
 * at Tier 2 (`12px`). Returns `{ value, clipped }`.
 */
export function fitPlayerNameToWidth(raw, inkWidth = PLAYER_NAME_INK_WIDTH) {
  const normalized = normalizePlayerNameLive(String(raw ?? ''));
  if (evaluatePlayerName(normalized, inkWidth).fits) {
    return { value: normalized, clipped: false };
  }
  const parts = splitGraphemes(normalized);
  let acc = '';
  let cp = 0;
  for (const g of parts) {
    const nextCp = cp + Array.from(g).length;
    if (nextCp > MAX_PLAYER_NAME_CODEPOINTS) break;
    const candidate = acc + g;
    if (measurePlayerNameWidth(candidate, PLAYER_NAME_TIER2_SIZE) <= inkWidth + 0.05) {
      acc = candidate;
      cp = nextCp;
    } else {
      break;
    }
  }
  return { value: acc.replace(/\s+$/, ''), clipped: true };
}

/**
 * Clamps live typing/pasted text to the rendered-width wall without stripping a valid
 * trailing space mid-word.
 */
export function clampPlayerNameInput(raw, inkWidth = PLAYER_NAME_INK_WIDTH) {
  return fitPlayerNameToWidth(raw, inkWidth).value;
}

/**
 * Normalizes a committed/stored display name (trims edges, strips control chars,
 * enforces the proportional rendered-width limit).
 */
export function sanitizePlayerName(raw, inkWidth = PLAYER_NAME_INK_WIDTH) {
  if (typeof raw !== 'string') return '';
  return fitPlayerNameToWidth(raw, inkWidth).value.trim();
}

export function playerNameLength(raw) {
  return Array.from(clampPlayerNameInput(String(raw ?? '')).trimStart()).length;
}

export function playerNameTier(raw, inkWidth = PLAYER_NAME_INK_WIDTH) {
  const ev = evaluatePlayerName(String(raw ?? '').trim(), inkWidth);
  return PLAYER_NAME_TIERS[ev.index];
}

export function playerNameFontSize(raw, inkWidth = PLAYER_NAME_INK_WIDTH) {
  return playerNameTier(raw, inkWidth).size;
}

export function applyPlayerNameSizing(el, name) {
  if (!el) return null;
  const tier = playerNameTier(name);
  const minPx = `${tier.size}px`;
  const ratio = String(tier.ratio);
  const tierId = String(tier.index);
  if (el.style.getPropertyValue('--player-name-min') !== minPx) {
    el.style.setProperty('--player-name-min', minPx);
  }
  if (el.style.getPropertyValue('--player-name-scale') !== ratio) {
    el.style.setProperty('--player-name-scale', ratio);
  }
  if (el.dataset.nameTier !== tierId) {
    el.dataset.nameTier = tierId;
  }
  return tier;
}

export function playerNameSpan(name, className = '') {
  const span = document.createElement('span');
  span.className = className ? `fch-player-name ${className}` : 'fch-player-name';
  span.textContent = name;
  applyPlayerNameSizing(span, name);
  return span;
}

export function appendPlayerNameGroup(parent, names, separator = ' · ') {
  const list = (names || []).filter((n) => n != null && String(n).length > 0);
  list.forEach((name, idx) => {
    if (idx > 0) {
      const sep = document.createElement('span');
      sep.className = 'fch-player-name-sep';
      sep.textContent = separator;
      parent.append(sep);
    }
    parent.append(playerNameSpan(String(name)));
  });
  return parent;
}

export function playerNameHtml(name, escapeHtml, className = '') {
  const text = String(name ?? '');
  const tier = playerNameTier(text);
  const cls = className ? `fch-player-name ${className}` : 'fch-player-name';
  return `<span class="${cls}" data-name-tier="${tier.index}" style="--player-name-min:${tier.size}px;--player-name-scale:${tier.ratio}">${escapeHtml(text)}</span>`;
}

export function playerNameGroupHtml(names, escapeHtml, separator = ' · ') {
  const list = (names || []).filter((n) => n != null && String(n).length > 0);
  return list
    .map((name) => playerNameHtml(name, escapeHtml))
    .join(`<span class="fch-player-name-sep">${escapeHtml(separator)}</span>`);
}

function triggerWallTock(input) {
  const host = input.closest?.('.fch-name-plate') || input;
  if (!host?.classList) return;
  host.classList.remove('is-tock');
  try { void host.offsetWidth; } catch {}
  host.classList.add('is-tock');
  clearTimeout(host._fchTockTimer);
  host._fchTockTimer = setTimeout(() => host.classList.remove('is-tock'), 220);
}

/**
 * Wires live proportional rendered-width clamping, centered zero-scroll typing,
 * IME composition safety, caret-preserving right-wall rejection, and 2-tier sizing
 * onto any player name input. Safe to call repeatedly; returns `{ sync }`.
 */
export function attachPlayerNameInput(input, { onInput, inkWidth = PLAYER_NAME_INK_WIDTH } = {}) {
  if (!input) return { sync: () => {} };
  input.removeAttribute?.('maxlength');
  input.maxLength = MAX_PLAYER_NAME_CODEPOINTS;
  input.classList.add('fch-name-input');

  const state = input._fchNameState || {
    lastValid: '',
    lastSelStart: 0,
    lastSelEnd: 0,
    composing: false,
    onInput: null,
  };
  state.onInput = onInput || state.onInput;
  input._fchNameState = state;

  const pinScrollZero = () => {
    if (typeof input.scrollLeft === 'number' && input.scrollLeft !== 0) {
      input.scrollLeft = 0;
    }
  };

  const rememberSelection = () => {
    state.lastSelStart = typeof input.selectionStart === 'number' ? input.selectionStart : input.value.length;
    state.lastSelEnd = typeof input.selectionEnd === 'number' ? input.selectionEnd : input.value.length;
    pinScrollZero();
  };

  const sync = () => {
    const fitted = fitPlayerNameToWidth(input.value, inkWidth);
    if (input.value !== fitted.value) {
      const start = input.selectionStart;
      input.value = fitted.value;
      if (typeof start === 'number') {
        const pos = Math.min(start, fitted.value.length);
        try { input.setSelectionRange(pos, pos); } catch {}
      }
    }
    state.lastValid = input.value;
    applyPlayerNameSizing(input, input.value);
    pinScrollZero();
  };

  if (input.dataset.fchNameBound !== '1') {
    input.dataset.fchNameBound = '1';

    const handleLive = (inputType = '') => {
      if (state.composing) return;
      const raw = input.value;
      const normalized = normalizePlayerNameLive(raw);
      const ev = evaluatePlayerName(normalized, inkWidth);

      if (ev.fits) {
        if (input.value !== normalized) {
          const delta = raw.length - normalized.length;
          const cur = typeof input.selectionStart === 'number' ? input.selectionStart : normalized.length;
          const pos = Math.max(0, cur - delta);
          input.value = normalized;
          try { input.setSelectionRange(pos, pos); } catch {}
        }
        state.lastValid = input.value;
        applyPlayerNameSizing(input, input.value);
        rememberSelection();
        state.onInput?.(input.value);
        return;
      }

      const isBulk =
        inputType === 'insertFromPaste' ||
        inputType === 'insertReplacementText' ||
        inputType === 'insertFromDrop' ||
        raw.length - state.lastValid.length > 1;

      if (isBulk) {
        const fitted = fitPlayerNameToWidth(normalized, inkWidth);
        input.value = fitted.value;
        const end = fitted.value.length;
        try { input.setSelectionRange(end, end); } catch {}
        state.lastValid = fitted.value;
        applyPlayerNameSizing(input, fitted.value);
        rememberSelection();
        triggerWallTock(input);
        state.onInput?.(input.value);
        return;
      }

      // Single character over the wall: revert cleanly and hold caret where the user had it.
      input.value = state.lastValid;
      const s0 = Math.min(state.lastSelStart, state.lastValid.length);
      const s1 = Math.min(state.lastSelEnd, state.lastValid.length);
      try { input.setSelectionRange(s0, s1); } catch {}
      applyPlayerNameSizing(input, state.lastValid);
      pinScrollZero();
      triggerWallTock(input);
    };

    input.addEventListener('keydown', rememberSelection);
    input.addEventListener('keyup', pinScrollZero);
    input.addEventListener('pointerup', rememberSelection);
    input.addEventListener('focus', () => {
      state.lastValid = input.value;
      rememberSelection();
    });
    input.addEventListener('compositionstart', () => { state.composing = true; });
    input.addEventListener('compositionend', () => {
      state.composing = false;
      handleLive('insertFromComposition');
    });
    input.addEventListener('input', (e) => handleLive(e?.inputType || ''));
    input.addEventListener('blur', () => {
      const trimmed = sanitizePlayerName(input.value, inkWidth);
      if (trimmed !== input.value) {
        input.value = trimmed;
        state.lastValid = trimmed;
        applyPlayerNameSizing(input, trimmed);
        state.onInput?.(input.value);
      }
      pinScrollZero();
    });
  }

  sync();
  return { sync };
}
