/**
 * Canonical player display-name hard limit and tiered typography sizing.
 *
 * Anywhere a player types their name, the input clamps strictly to
 * MAX_PLAYER_NAME_LENGTH characters and renders live at the tier size
 * matching its length. Every display surface renders each player's name
 * at least this tier size.
 */

export const MAX_PLAYER_NAME_LENGTH = 16;

export const PLAYER_NAME_TIERS = Object.freeze([
  Object.freeze({ index: 0, max: 5, size: 16, ratio: 16 / 16 }),
  Object.freeze({ index: 1, max: 8, size: 14, ratio: 14 / 16 }),
  Object.freeze({ index: 2, max: 12, size: 12, ratio: 12 / 16 }),
  Object.freeze({ index: 3, max: 16, size: 10, ratio: 10 / 16 }),
]);

/**
 * Clamps live typing/pasted text to the hard character limit without stripping
 * trailing spaces while the player is mid-word.
 */
export function clampPlayerNameInput(raw) {
  if (typeof raw !== 'string') return '';
  const cleaned = raw
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/[\x00-\x1f\x7f]/g, '');
  return Array.from(cleaned).slice(0, MAX_PLAYER_NAME_LENGTH).join('');
}

/**
 * Normalizes a committed/stored display name (trims edges, strips control chars,
 * enforces the hard character limit).
 */
export function sanitizePlayerName(raw) {
  if (typeof raw !== 'string') return '';
  const cleaned = raw
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/[\x00-\x1f\x7f]/g, '')
    .trim();
  return Array.from(cleaned).slice(0, MAX_PLAYER_NAME_LENGTH).join('').trim();
}

export function playerNameLength(raw) {
  return Array.from(clampPlayerNameInput(String(raw ?? '')).trimStart()).length;
}

export function playerNameTier(raw) {
  const len = playerNameLength(raw);
  for (const tier of PLAYER_NAME_TIERS) {
    if (len <= tier.max) return tier;
  }
  return PLAYER_NAME_TIERS[PLAYER_NAME_TIERS.length - 1];
}

export function playerNameFontSize(raw) {
  return playerNameTier(raw).size;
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

/**
 * Wires live hard-limit clamping and tiered size shrinking onto any player name input.
 * Safe to call repeatedly on the same element; returns a sync() helper for programmatic updates.
 */
export function attachPlayerNameInput(input, { onInput } = {}) {
  if (!input) return { sync: () => {} };
  input.maxLength = MAX_PLAYER_NAME_LENGTH;
  input.classList.add('fch-name-input');

  const sync = () => {
    const raw = input.value;
    const clamped = clampPlayerNameInput(raw);
    if (raw !== clamped) {
      const start = input.selectionStart;
      input.value = clamped;
      if (typeof start === 'number') {
        const pos = Math.min(start, clamped.length);
        try { input.setSelectionRange(pos, pos); } catch {}
      }
    }
    applyPlayerNameSizing(input, input.value);
  };

  if (input.dataset.fchNameBound !== '1') {
    input.dataset.fchNameBound = '1';
    input.addEventListener('input', () => {
      sync();
      onInput?.(input.value);
    });
  }

  sync();
  return { sync };
}
