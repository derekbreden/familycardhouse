// Shared playing-card & score UI helpers for all six Family Card House games.

export const SUIT_SYMBOLS = {
  clubs: '♣',
  diamonds: '♦',
  hearts: '♥',
  spades: '♠',
};

export const RANK_LABELS = {
  two: '2', three: '3', four: '4', five: '5', six: '6',
  seven: '7', eight: '8', nine: '9', ten: '10',
  jack: 'J', queen: 'Q', king: 'K', ace: 'A',
};

export function cardParts(card) {
  const face = card?.face || card;
  if (!face) return { label: '?', suit: '', red: false };
  if (face.kind === 'joker' || face.joker) {
    const hi = (face.joker || '').toLowerCase() === 'high';
    return { label: hi ? 'HI' : 'LO', suit: hi ? '★' : '☆', red: hi };
  }
  const suitKey = (face.suit || '').toLowerCase();
  const rankKey = (face.rank || '').toLowerCase();
  const suit = SUIT_SYMBOLS[suitKey] || face.suit || '';
  const label = RANK_LABELS[rankKey] || String(face.rank || '');
  const red = suitKey === 'hearts' || suitKey === 'diamonds';
  return { label, suit, red };
}

export function renderCardEl(card, { playable = false, selected = false, onClick = null, back = false } = {}) {
  const tag = playable || onClick ? 'button' : 'div';
  const node = document.createElement(tag);
  if (tag === 'button') node.type = 'button';
  if (back) {
    node.className = 'fch-card back' + (playable ? ' playable' : '');
    node.textContent = '✦';
    if (onClick) node.onclick = onClick;
    return node;
  }
  const { label, suit, red } = cardParts(card);
  node.className = 'fch-card' + (red ? ' red' : '') + (playable ? ' playable' : '') + (selected ? ' selected' : '');
  node.setAttribute('aria-label', `${label} ${suit}`);
  node.innerHTML = `<span class="tl">${label}<br>${suit}</span><span class="pip">${suit}</span>`;
  if (onClick) node.onclick = onClick;
  return node;
}

export function seatName(seats, id) {
  const found = (seats || []).find((s) => s.id === id);
  return found ? found.name : id;
}

export function renderScoreBar(scores, seats) {
  const bar = document.createElement('div');
  bar.className = 'fch-scores';
  for (const [key, val] of Object.entries(scores || {})) {
    const pill = document.createElement('span');
    pill.className = 'fch-score-pill';
    pill.textContent = `${seatName(seats, key)}: ${val}`;
    bar.append(pill);
  }
  return bar;
}

export function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
