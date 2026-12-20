// Phase 2 Sunday Parlor Arc — Shared tabletop ordering, Jumbo-Index playing cards,
// curved overlapping held hand fan, symmetric 4:3 seat pods, and player dock.

export const SUIT_SYMBOLS = {
  clubs: '♣',
  diamonds: '♦',
  hearts: '♥',
  spades: '♠',
};

export const SUIT_NAMES = {
  clubs: 'Clubs',
  diamonds: 'Diamonds',
  hearts: 'Hearts',
  spades: 'Spades',
};

export const RANK_LABELS = {
  two: '2', three: '3', four: '4', five: '5', six: '6',
  seven: '7', eight: '8', nine: '9', ten: '10',
  jack: 'J', queen: 'Q', king: 'K', ace: 'A',
};

const RANK_ORDER = {
  two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8,
  nine: 9, ten: 10, jack: 11, queen: 12, king: 13, ace: 14,
};

const RANK_ORDER_ACE_LOW = {
  ace: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7,
  eight: 8, nine: 9, ten: 10, jack: 11, queen: 12, king: 13,
};

const SUIT_IS_RED = { hearts: true, diamonds: true, spades: false, clubs: false };

export const JESTER_HAT_HIGH_SVG = `<svg class="jester-hat-svg is-high" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/></svg>`;

export const JESTER_HAT_LOW_SVG = `<svg class="jester-hat-svg is-low" viewBox="0 0 24 24" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linejoin="round" stroke-linecap="round" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" d="M6.3 19.6Q12.0 18.0 17.7 19.6"/><circle cx="3.1" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="12.0" cy="3.5" r="1.55" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="20.9" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/></svg>`;

export const JOKER_STAR_HIGH_SVG = `<svg class="joker-star-svg is-high" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" stroke="none" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/></svg>`;

export const JOKER_STAR_LOW_SVG = `<svg class="joker-star-svg is-low" viewBox="0 0 24 24" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/></svg>`;

export function jesterHatSvg(isHigh) {
  return isHigh ? JESTER_HAT_HIGH_SVG : JESTER_HAT_LOW_SVG;
}

export function jokerStarSvg(isHigh) {
  return isHigh ? JOKER_STAR_HIGH_SVG : JOKER_STAR_LOW_SVG;
}

export const TRICK_TILTS = [-2.2, 1.6, -1.4, 2.0, -1.6, 1.4];

export function applyTrickCascadeSlot(slotEl, playIdx) {
  slotEl.style.setProperty('--play-idx', String(playIdx));
  slotEl.style.setProperty('--card-tilt', `${TRICK_TILTS[playIdx % TRICK_TILTS.length]}deg`);
  slotEl.classList.add(playIdx % 2 === 0 ? 'is-even' : 'is-odd');
}

export function cardParts(card) {
  const face = card?.face || card;
  if (!face) {
    return { label: '?', suit: '', suitKey: '', rankKey: '', red: false, isJoker: false, isHighJoker: false };
  }
  if (face.kind === 'joker' || face.joker) {
    const hi = String(face.joker || face.tier || '').toLowerCase() === 'high';
    return {
      label: hi ? 'High' : 'Low',
      suit: hi ? '★' : '☆',
      suitKey: hi ? 'joker-hi' : 'joker-lo',
      rankKey: hi ? 'high_joker' : 'low_joker',
      red: false,
      isJoker: true,
      isHighJoker: hi,
    };
  }
  const suitKey = String(face.suit || '').toLowerCase();
  const rankKey = String(face.rank || '').toLowerCase();
  const suit = SUIT_SYMBOLS[suitKey] || face.suit || '';
  const label = RANK_LABELS[rankKey] || String(face.rank || '');
  const red = suitKey === 'hearts' || suitKey === 'diamonds';
  return { label, suit, suitKey, rankKey, red, isJoker: false, isHighJoker: false };
}

export function sameColorSuit(suit) {
  switch (String(suit || '').toLowerCase()) {
    case 'hearts': return 'diamonds';
    case 'diamonds': return 'hearts';
    case 'spades': return 'clubs';
    case 'clubs': return 'spades';
    default: return '';
  }
}

// MARK: - Void-Aware Red/Black Alternating Suit Ordering

function alternatingRemaining(suitSet, preferRedFirst) {
  const reds = ['hearts', 'diamonds'].filter((s) => suitSet.has(s));
  const blacks = ['spades', 'clubs'].filter((s) => suitSet.has(s));
  const out = [];
  let wantRed = preferRedFirst;
  while (reds.length || blacks.length) {
    if (wantRed) {
      if (reds.length) out.push(reds.shift());
      else if (blacks.length) out.push(blacks.shift());
    } else {
      if (blacks.length) out.push(blacks.shift());
      else if (reds.length) out.push(reds.shift());
    }
    wantRed = !wantRed;
  }
  return out;
}

export function alternatingSuitOrder(presentSuits, leadingSuit = null) {
  const set = new Set([...presentSuits].filter(Boolean));
  if (leadingSuit && set.has(leadingSuit)) {
    const rest = new Set(set);
    rest.delete(leadingSuit);
    return [leadingSuit, ...alternatingRemaining(rest, !SUIT_IS_RED[leadingSuit])];
  }
  const reds = ['hearts', 'diamonds'].filter((s) => set.has(s));
  const blacks = ['spades', 'clubs'].filter((s) => set.has(s));
  const startRed = reds.length > blacks.length;
  return alternatingRemaining(set, startRed);
}

// MARK: - Pitch Ruleset-Aware 17 / 16 / 13-Card Ordering

export function pitchTrumpStrength(card, trumpSuit, pointsMode = 'thirteen', firstJokerHigh = true) {
  if (!trumpSuit) return null;
  const mode = String(pointsMode || 'thirteen').toLowerCase();
  const hasJokers = mode !== 'three';
  const hasOffJack = mode !== 'three';
  const hasOffThree = mode === 'thirteen';
  const p = cardParts(card);

  if (p.isJoker) {
    if (!hasJokers) return null;
    if (firstJokerHigh) return 11;
    return p.isHighJoker ? 12 : 11;
  }
  if (p.suitKey === trumpSuit) {
    const map = {
      ace: 17, king: 16, queen: 15, jack: 14, ten: 10, nine: 9,
      eight: 8, seven: 7, six: 6, five: 5, four: 4, three: 3, two: 1,
    };
    return map[p.rankKey] ?? null;
  }
  if (p.suitKey === sameColorSuit(trumpSuit)) {
    if (p.rankKey === 'jack' && hasOffJack) return 13;
    if (p.rankKey === 'three' && hasOffThree) return 2;
  }
  return null;
}

export function isPitchTrumpCard(card, trumpSuit, pointsMode = 'thirteen') {
  return pitchTrumpStrength(card, trumpSuit, pointsMode) !== null;
}

export function pitchPointValue(card, trumpSuit, pointsMode = 'thirteen') {
  if (!trumpSuit) return 0;
  const mode = String(pointsMode || 'thirteen').toLowerCase();
  const p = cardParts(card);
  if (p.isJoker) return mode === 'three' ? 0 : 1;
  if (p.suitKey === trumpSuit) {
    if (p.rankKey === 'three') return mode === 'three' ? 0 : 3;
    if (p.rankKey === 'ace' || p.rankKey === 'jack' || p.rankKey === 'two') return 1;
    if (p.rankKey === 'ten') return mode === 'three' ? 0 : 1;
    return 0;
  }
  if (p.suitKey === sameColorSuit(trumpSuit)) {
    if (p.rankKey === 'jack' && mode !== 'three') return 1;
    if (p.rankKey === 'three' && mode === 'thirteen') return 3;
  }
  return 0;
}

export function isPitchPointCard(card, trumpSuit, pointsMode = 'thirteen') {
  return pitchPointValue(card, trumpSuit, pointsMode) > 0;
}

export function pitchCardRole(card, trumpSuit, pointsMode = 'thirteen') {
  const mode = String(pointsMode || 'thirteen').toLowerCase();
  const p = cardParts(card);
  if (p.isJoker) {
    if (mode === 'three') return { kind: 'off', isTrump: false };
    return { kind: p.isHighJoker ? 'high_joker' : 'low_joker', isTrump: true };
  }
  if (!trumpSuit) return { kind: 'off', isTrump: false };
  if (p.suitKey === trumpSuit) {
    if (p.rankKey === 'three' && mode === 'thirteen') {
      return { kind: 'on_three', isTrump: true, effectiveTrump: trumpSuit, threePt: true };
    }
    return { kind: 'natural_trump', isTrump: true, effectiveTrump: trumpSuit };
  }
  if (p.suitKey === sameColorSuit(trumpSuit)) {
    if (p.rankKey === 'jack' && mode !== 'three') {
      return { kind: 'off_jack', isTrump: true, effectiveTrump: trumpSuit };
    }
    if (p.rankKey === 'three' && mode === 'thirteen') {
      return { kind: 'off_three', isTrump: true, effectiveTrump: trumpSuit, threePt: true };
    }
  }
  return { kind: 'off', isTrump: false };
}

export function orderPitchHand(cards, { trumpSuit = null, pointsMode = 'thirteen' } = {}) {
  const list = [...(cards || [])];
  if (!list.length) return [];

  if (trumpSuit) {
    const trumps = [];
    const offs = [];
    for (const c of list) {
      const s = pitchTrumpStrength(c, trumpSuit, pointsMode);
      if (s !== null) trumps.push({ card: c, strength: s });
      else offs.push(c);
    }
    trumps.sort((a, b) => (b.strength - a.strength) || ((a.card.id || 0) - (b.card.id || 0)));

    const offSuitSet = new Set(offs.map((c) => cardParts(c).suitKey).filter(Boolean));
    const orderedOffSuits = alternatingRemaining(offSuitSet, !SUIT_IS_RED[trumpSuit]);
    const suitIdx = Object.fromEntries(orderedOffSuits.map((s, i) => [s, i]));

    offs.sort((a, b) => {
      const pa = cardParts(a);
      const pb = cardParts(b);
      const sa = suitIdx[pa.suitKey] ?? 99;
      const sb = suitIdx[pb.suitKey] ?? 99;
      if (sa !== sb) return sa - sb;
      return (RANK_ORDER[pb.rankKey] || 0) - (RANK_ORDER[pa.rankKey] || 0);
    });

    const out = trumps.map(({ card }) => ({
      card,
      gapBefore: 'none',
      pitchRole: pitchCardRole(card, trumpSuit, pointsMode),
    }));

    let prevSuit = null;
    offs.forEach((card, idx) => {
      const sk = cardParts(card).suitKey;
      const gap = idx === 0 && trumps.length
        ? 'trump'
        : (prevSuit && prevSuit !== sk ? 'suit' : 'none');
      prevSuit = sk;
      out.push({ card, gapBefore: gap, pitchRole: { kind: 'off', isTrump: false } });
    });
    return out;
  }

  // Pre-trump auction: High & Low jokers leftmost + wide parting gap + void-aware alternating suits
  const jokers = list.filter((c) => cardParts(c).isJoker)
    .sort((a, b) => (cardParts(b).isHighJoker ? 2 : 1) - (cardParts(a).isHighJoker ? 2 : 1));
  const suited = list.filter((c) => !cardParts(c).isJoker);
  const suitOrder = alternatingSuitOrder(suited.map((c) => cardParts(c).suitKey));
  const suitIdx = Object.fromEntries(suitOrder.map((s, i) => [s, i]));

  suited.sort((a, b) => {
    const pa = cardParts(a);
    const pb = cardParts(b);
    const sa = suitIdx[pa.suitKey] ?? 99;
    const sb = suitIdx[pb.suitKey] ?? 99;
    if (sa !== sb) return sa - sb;
    return (RANK_ORDER[pb.rankKey] || 0) - (RANK_ORDER[pa.rankKey] || 0);
  });

  const out = jokers.map((card) => ({
    card,
    gapBefore: 'none',
    pitchRole: pitchCardRole(card, null, pointsMode),
  }));

  let prevSuit = null;
  suited.forEach((card, idx) => {
    const sk = cardParts(card).suitKey;
    const gap = idx === 0 && jokers.length
      ? 'trump'
      : (prevSuit && prevSuit !== sk ? 'suit' : 'none');
    prevSuit = sk;
    out.push({ card, gapBefore: gap, pitchRole: { kind: 'off', isTrump: false } });
  });
  return out;
}

export function pitchExchangePartition(cards, { trumpSuit = null, pointsMode = 'thirteen' } = {}) {
  const ordered = orderPitchHand(cards, { trumpSuit, pointsMode });
  const trumpKeepers = [];
  const offSuitPool = [];
  for (const item of ordered) {
    if (item.pitchRole?.isTrump) {
      trumpKeepers.push({ ...item, gapBefore: 'none' });
    } else {
      const prev = offSuitPool.length ? cardParts(offSuitPool[offSuitPool.length - 1].card).suitKey : null;
      const sk = cardParts(item.card).suitKey;
      offSuitPool.push({ ...item, gapBefore: prev && prev !== sk ? 'suit' : 'none' });
    }
  }
  return { trumpKeepers, offSuitPool };
}

// MARK: - Bridge Void-Aware Ordering & 4-Column Dummy

export function orderBridgeHand(cards, { trumpSuit = null } = {}) {
  const list = [...(cards || [])];
  if (!list.length) return [];
  const suitOrder = alternatingSuitOrder(list.map((c) => cardParts(c).suitKey), trumpSuit);
  const suitIdx = Object.fromEntries(suitOrder.map((s, i) => [s, i]));

  list.sort((a, b) => {
    const pa = cardParts(a);
    const pb = cardParts(b);
    const sa = suitIdx[pa.suitKey] ?? 99;
    const sb = suitIdx[pb.suitKey] ?? 99;
    if (sa !== sb) return sa - sb;
    return (RANK_ORDER[pb.rankKey] || 0) - (RANK_ORDER[pa.rankKey] || 0);
  });

  let prevSuit = null;
  return list.map((card) => {
    const sk = cardParts(card).suitKey;
    let gap = 'none';
    if (prevSuit && prevSuit !== sk) {
      gap = trumpSuit && prevSuit === trumpSuit ? 'trump' : 'suit';
    }
    prevSuit = sk;
    return { card, gapBefore: gap, pitchRole: { kind: 'off', isTrump: false } };
  });
}

export function bridgeDummyColumns(cards, { trumpSuit = null } = {}) {
  const list = [...(cards || [])];
  const suitOrder = alternatingSuitOrder(list.map((c) => cardParts(c).suitKey), trumpSuit);
  return suitOrder.map((suit) => ({
    suit,
    isTrump: suit === trumpSuit,
    cards: list
      .filter((c) => cardParts(c).suitKey === suit)
      .sort((a, b) => (RANK_ORDER[cardParts(b).rankKey] || 0) - (RANK_ORDER[cardParts(a).rankKey] || 0)),
  })).filter((col) => col.cards.length > 0);
}

// MARK: - Cribbage Ace-Low Ascending (`A=1 .. K=13`) & Rolling Green `Suit | Rank`

export function orderCribbageHand(cards) {
  const suitTie = { spades: 0, hearts: 1, clubs: 2, diamonds: 3 };
  return [...(cards || [])]
    .sort((a, b) => {
      const pa = cardParts(a);
      const pb = cardParts(b);
      const ra = RANK_ORDER_ACE_LOW[pa.rankKey] ?? 99;
      const rb = RANK_ORDER_ACE_LOW[pb.rankKey] ?? 99;
      if (ra !== rb) return ra - rb;
      return (suitTie[pa.suitKey] ?? 9) - (suitTie[pb.suitKey] ?? 9);
    })
    .map((card) => ({ card, gapBefore: 'none', pitchRole: { kind: 'off', isTrump: false } }));
}

export function orderRollingGreenHand(cards, mode = 'bySuit') {
  if (mode === 'byRank') return orderCribbageHand(cards);
  const list = [...(cards || [])];
  if (!list.length) return [];
  const suitOrder = alternatingSuitOrder(list.map((c) => cardParts(c).suitKey));
  const suitIdx = Object.fromEntries(suitOrder.map((s, i) => [s, i]));
  list.sort((a, b) => {
    const pa = cardParts(a);
    const pb = cardParts(b);
    const sa = suitIdx[pa.suitKey] ?? 99;
    const sb = suitIdx[pb.suitKey] ?? 99;
    if (sa !== sb) return sa - sb;
    return (RANK_ORDER_ACE_LOW[pa.rankKey] ?? 99) - (RANK_ORDER_ACE_LOW[pb.rankKey] ?? 99);
  });
  let prevSuit = null;
  return list.map((card) => {
    const sk = cardParts(card).suitKey;
    const gap = prevSuit && prevSuit !== sk ? 'suit' : 'none';
    prevSuit = sk;
    return { card, gapBefore: gap, pitchRole: { kind: 'off', isTrump: false } };
  });
}

// Legacy alias kept compatible if referenced anywhere
export function sortHandCards(cards, { trumpSuit = null, mode = 'trump_first', pointsMode = 'thirteen' } = {}) {
  if (mode === 'rank_then_suit') return orderCribbageHand(cards).map((x) => x.card);
  if (mode === 'suit_then_rank') return orderBridgeHand(cards, { trumpSuit }).map((x) => x.card);
  return orderPitchHand(cards, { trumpSuit, pointsMode }).map((x) => x.card);
}

// MARK: - Ground-Up Bicycle/Kem Jumbo-Index Playing Card Renderer (2 Modes!)

export function renderCardEl(
  card,
  {
    displayMode = 'fanSide', // 'fanSide' | 'cascadeTop'
    pitchRole = null,
    trumpSuitForAccent = null,
    isMandatoryKeeper = false,
    isMarkedDiscard = false,
    playable = false,
    selected = false,
    winner = false,
    dimmed = false,
    compact = false,
    back = false,
    deckBack = 'burgundy',
    equalJokers = false,
    onClick = null,
  } = {},
) {
  const tag = playable || onClick ? 'button' : 'div';
  const node = document.createElement(tag);
  if (tag === 'button') node.type = 'button';

  if (back) {
    node.className = `fch-card back back-${deckBack}` + (compact ? ' compact' : '') + (playable ? ' playable' : '');
    node.innerHTML = '<span class="back-emblem">♠</span>';
    if (onClick) node.onclick = onClick;
    return node;
  }

  const p = cardParts(card);
  const isTrump = Boolean(pitchRole?.isTrump);
  const filledJoker = equalJokers || p.isHighJoker;
  let cls = 'fch-card';
  cls += displayMode === 'cascadeTop' ? ' cascade-top' : ' fan-side';
  if (p.red) cls += ' red';
  if (p.suitKey) cls += ' ' + (p.isJoker && equalJokers ? 'joker-equal' : p.suitKey);
  if (isTrump) {
    cls += ' is-trump';
    const eff = pitchRole?.effectiveTrump || trumpSuitForAccent;
    if (eff) cls += ` trump-${eff}`;
  }
  if (compact) cls += ' compact';
  if (playable) cls += ' playable';
  if (selected) cls += ' selected';
  if (winner) cls += ' winner';
  if (dimmed) cls += ' dimmed';
  if (isMarkedDiscard) cls += ' marked-discard';
  node.className = cls;
  node.setAttribute(
    'aria-label',
    p.isJoker
      ? (equalJokers ? 'Joker' : (p.isHighJoker ? 'High Joker' : 'Low Joker'))
      : `${p.label} of ${SUIT_NAMES[p.suitKey] || p.suit}`,
  );

  const isTen = p.label === '10';
  const rankSpan = p.isJoker
    ? `<span class="rk joker-rk">${jesterHatSvg(filledJoker)}</span>`
    : `<span class="rk${isTen ? ' is-ten' : ''}">${escapeHtml(p.label)}</span>`;
  const pipSpan = p.isJoker
    ? `<span class="sp joker-sp">${jokerStarSvg(filledJoker)}</span>`
    : `<span class="sp">${escapeHtml(p.suit)}</span>`;

  if (displayMode === 'cascadeTop') {
    const cascadeCenter = p.isJoker
      ? `<span class="center-pip joker-emblem" aria-hidden="true">${jesterHatSvg(filledJoker)}</span>`
      : `<span class="center-pip" aria-hidden="true">${escapeHtml(p.suit)}</span>`;
    node.innerHTML = `
      <span class="cascade-strip">${rankSpan}${pipSpan}</span>
      ${cascadeCenter}
    `;
  } else {
    let microHtml = '';
    if (pitchRole?.kind === 'off_jack' && pitchRole.effectiveTrump) {
      const sym = SUIT_SYMBOLS[pitchRole.effectiveTrump] || '';
      const redCls = SUIT_IS_RED[pitchRole.effectiveTrump] ? ' red' : '';
      microHtml = `<span class="micro-trump${redCls}" title="Off-Jack trump">${sym}</span>`;
    } else if (pitchRole?.kind === 'off_three' && pitchRole.effectiveTrump) {
      const sym = SUIT_SYMBOLS[pitchRole.effectiveTrump] || '';
      const redCls = SUIT_IS_RED[pitchRole.effectiveTrump] ? ' red' : '';
      microHtml = `<span class="micro-trump${redCls}" title="Off-Three trump">${sym}</span>`;
    }

    const isCourt = p.rankKey === 'king' || p.rankKey === 'queen' || p.rankKey === 'jack';
    let centerContent;
    if (p.isJoker) {
      centerContent = compact
        ? `<span class="center-joker" aria-hidden="true">${jesterHatSvg(filledJoker)}</span>`
        : `<span class="center-pip joker-emblem" aria-hidden="true">${jesterHatSvg(filledJoker)}</span>`;
    } else if (isCourt) {
      const crown = p.rankKey === 'king' ? '♔' : (p.rankKey === 'queen' ? '♕' : '♗');
      centerContent = `<span class="center-court" aria-hidden="true"><b>${crown}</b><i>${escapeHtml(p.suit)}</i></span>`;
    } else {
      centerContent = `<span class="center-pip" aria-hidden="true">${escapeHtml(p.suit)}</span>`;
    }

    const discardX = isMarkedDiscard ? `<span class="discard-x" aria-hidden="true">×</span>` : '';
    node.innerHTML = `
      <span class="jumbo-strip">${rankSpan}${pipSpan}${microHtml}</span>
      ${centerContent}
      ${discardX}
    `;
  }

  if (onClick) node.onclick = onClick;
  return node;
}

export function cardName(card, equalJokers = false) {
  const p = cardParts(card);
  if (p.isJoker && equalJokers) return 'Joker';
  return p.isJoker ? (p.isHighJoker ? 'High Joker' : 'Low Joker') : p.label + p.suit;
}

// A card always toggles a local choice, even when the turn passes to this seat.
const raisedCards = new WeakMap();

export function cardChoice(root, view, ctx, cards, playableIds) {
  const st = view.state;
  const key = JSON.stringify([view.kind, view.seat, view.phase, st.hand_number ?? st.deal_number]);
  const previous = ctx.newGame ? null : raisedCards.get(root);
  const id = previous?.key === key && previous.version <= view.version ? previous.id : null;
  const selected = cards.find(c => c.id === id);
  const choice = { key, version: view.version, id: selected?.id ?? null };
  raisedCards.set(root, choice);

  let button = null;
  if (playableIds.size) {
    const ready = selected && playableIds.has(selected.id);
    button = document.createElement('button');
    button.type = 'button';
    button.className = 'btn primary fch-play-card';
    button.disabled = !ready;
    const equalJokers = view.kind === 'pitch' && (st.rules?.first_joker_high ?? true);
    button.textContent = ready ? `Play ${cardName(selected, equalJokers)}` : 'Play';
    button.onclick = () => {
      if (!ready || button.disabled || raisedCards.get(root) !== choice || !root.contains(button)) return;
      button.disabled = true;
      choice.id = null;
      ctx.sendAction({ action: 'play_card', card_id: selected.id });
    };
  }
  return {
    button,
    selectedIds: new Set(selected ? [selected.id] : []),
    onCardClick(card) {
      if (raisedCards.get(root) !== choice) return;
      choice.id = card.id === choice.id ? null : card.id;
      ctx.rerender();
    },
  };
}

// MARK: - Physical Curved Overlapping Held Hand Fan (`.fch-fan`)

export function renderHeldFan(
  orderedItems,
  {
    prefs = null,
    equalJokers = false,
    trumpSuitForAccent = null,
    playableIds = null,
    selectedIds = null,
    markedDiscardIds = null,
    mandatoryKeeperIds = null,
    dimNonPlayable = false,
    compactTier = false,
    onCardClick = null,
  } = {},
) {
  const fan = document.createElement('div');
  const count = orderedItems.length;
  const isLeft = prefs?.handedness === 'left';
  let cls = 'fch-fan';
  if (compactTier) cls += ' compact-tier';
  if (count >= 10) cls += ' count-13';
  else if (count >= 7) cls += ' count-9';
  else cls += ' count-6';
  if (isLeft) cls += ' left-handed';
  fan.className = cls;

  const maxTilt = count <= 4 ? 2.5 : 6;
  const archDrop = count <= 4 ? 1 : 8;
  fan.style.setProperty('--full-intervals', Math.max(1, count - 1));
  fan.style.setProperty('--half-intervals', Math.max(1, Math.ceil(count / 2) - 1));
  const gaps = orderedItems.reduce((n, item) => n + (item.gapBefore === 'trump' ? 2 : item.gapBefore === 'suit' ? 1 : 0), 0);
  fan.style.setProperty('--gaps', gaps);
  if (count <= 4) fan.classList.add('short-hand');

  orderedItems.forEach((item, idx) => {
    const card = item.card || item;
    const t = count > 1 ? (idx / (count - 1)) * 2 - 1 : 0;
    const isSel = selectedIds?.has?.(card.id) || false;
    const isDisc = markedDiscardIds?.has?.(card.id) || false;
    const isPlay = playableIds ? playableIds.has(card.id) : Boolean(onCardClick);
    const isDim = dimNonPlayable && (!playableIds || !isPlay);
    const angle = (isLeft ? -t : t) * maxTilt;
    const yDrop = t * t * archDrop;

    const slot = document.createElement('div');
    slot.className = 'fch-fan-slot';
    if (idx > 0) {
      const gapKey = item.gapBefore;
      if (gapKey === 'trump') slot.classList.add('gap-trump');
      else if (gapKey === 'suit') slot.classList.add('gap-suit');
    }
    if (isSel) slot.classList.add('is-selected');
    if (isDisc) slot.classList.add('is-discard');
    slot.style.setProperty('--fan-angle', `${angle.toFixed(2)}deg`);
    slot.style.setProperty('--fan-drop', `${yDrop.toFixed(1)}px`);
    slot.style.zIndex = String(idx + 1);

    const el = renderCardEl(card, {
      displayMode: 'fanSide',
      equalJokers,
      pitchRole: item.pitchRole,
      trumpSuitForAccent,
      isMandatoryKeeper: mandatoryKeeperIds?.has?.(card.id) || false,
      isMarkedDiscard: isDisc,
      playable: isPlay || Boolean(onCardClick),
      selected: isSel,
      dimmed: isDim,
      onClick: onCardClick ? () => onCardClick(card) : null,
    });
    if (onCardClick) el.setAttribute('aria-pressed', String(isSel || isDisc));
    if (isDisc) el.setAttribute('aria-label', el.getAttribute('aria-label') + ', marked for discard');
    slot.append(el);
    fan.append(slot);
  });

  return fan;
}

// MARK: - 4-Column Vertical Exposed Bridge Dummy (`.cascade-top`)

export function renderBridgeDummyColumns(
  columns,
  {
    playableIds = null,
    isDeclarerTurn = false,
    selectedIds = null,
    onCardClick = null,
  } = {},
) {
  const wrap = document.createElement('div');
  wrap.className = 'bridge-dummy-columns';

  for (const col of columns) {
    const colEl = document.createElement('div');
    colEl.className = 'bridge-dummy-col';

    const head = document.createElement('div');
    head.className = 'bridge-dummy-col-head' + (SUIT_IS_RED[col.suit] ? ' red' : '');
    head.innerHTML = `<span>${SUIT_SYMBOLS[col.suit] || col.suit}</span>${col.isTrump ? '<em class="dummy-trump-tag">TRUMP</em>' : ''}`;
    colEl.append(head);

    const stack = document.createElement('div');
    stack.className = 'bridge-dummy-stack';
    col.cards.forEach((card, idx) => {
      const canPlay = isDeclarerTurn && playableIds?.has(card.id);
      const dimmed = isDeclarerTurn && playableIds && playableIds.size > 0 && !canPlay;
      const el = renderCardEl(card, {
        displayMode: 'cascadeTop',
        playable: canPlay,
        selected: canPlay && selectedIds?.has(card.id),
        dimmed,
        onClick: canPlay && onCardClick ? () => onCardClick(card) : null,
      });
      if (canPlay) el.setAttribute('aria-pressed', String(selectedIds?.has(card.id) ?? false));
      el.style.setProperty('--stack-idx', String(idx));
      stack.append(el);
    });
    colEl.append(stack);
    wrap.append(colEl);
  }
  return wrap;
}

// MARK: - Symmetric 4:3 Seat Chairs (Opponents AND You!)

export function seatName(seats, id) {
  if (!id) return '';
  const found = (seats || []).find((s) => s.id === id);
  return found ? found.name : id;
}

export function seatMonogram(name) {
  const cleaned = String(name || '?').replace(/\([^)]*\)/g, '').trim();
  const parts = cleaned.split(/\s+/).filter(Boolean);
  if (parts.length >= 2) return `${parts[0][0]}${parts[1][0]}`.toUpperCase();
  return (parts[0] || '?').slice(0, 1).toUpperCase();
}

export function seatsClockwiseFrom(seats, orderedIds, mySeatId) {
  const list = (orderedIds && orderedIds.length ? orderedIds : (seats || []).map((s) => s.id))
    .map((id) => {
      const found = (seats || []).find((s) => s.id === id);
      return found || { id, name: id };
    });
  if (!list.length) return { meSeat: null, opponents: [] };
  const myIdx = list.findIndex((s) => s.id === mySeatId);
  if (myIdx < 0) return { meSeat: null, opponents: list };
  const rotated = [...list.slice(myIdx), ...list.slice(0, myIdx)];
  return { meSeat: rotated[0], opponents: rotated.slice(1) };
}

export function renderSeatPod(
  seat,
  {
    isSelf = false,
    isTurn = false,
    turnLabel = 'Turn',
    isDealer = false,
    isOnline = true,
    mediaState = null,
    statText = '',
    cardCount = null,
    pegDotColor = null,
    nertsCount = null,
    deckSwatchColor = null,
    calloutText = '',
    calloutKind = 'brass',
    calloutSide = 'below',
  } = {},
) {
  const pod = document.createElement('div');
  let cls = 'fch-seat-pod';
  if (isSelf) cls += ' is-self';
  if (isTurn) cls += ' is-turn';
  if (!isOnline) cls += ' is-offline';
  if (calloutSide === 'right' && calloutText) cls += ' callout-right';
  if (calloutSide === 'left' && calloutText) cls += ' callout-left';
  if (calloutSide === 'above' && calloutText) cls += ' callout-above';
  pod.className = cls;
  pod.dataset.seat = seat.id;

  const identity = document.createElement('div');
  identity.className = 'fch-seat-identity';

  const frame = document.createElement('div');
  frame.className = 'fch-seat-video-frame';

  const inner = document.createElement('div');
  inner.className = 'fch-seat-video-inner';

  const mono = document.createElement('span');
  mono.className = 'fch-seat-monogram';
  mono.textContent = seatMonogram(seat.name);
  inner.append(mono);

  const badge = document.createElement('span');
  badge.className = 'fch-seat-media-badge';
  if (!isOnline) {
    badge.classList.add('away');
    badge.title = 'Away';
    badge.textContent = 'Away';
  } else if (mediaState?.in_external_call) {
    badge.classList.add('phone');
    badge.title = 'In phone call';
    badge.textContent = 'Call';
  } else if (mediaState?.video_enabled) {
    badge.classList.add('live');
    badge.title = mediaState.audio_enabled ? 'Camera & mic live' : 'Camera live (muted)';
    badge.textContent = mediaState.audio_enabled ? 'Live' : 'Muted';
  } else if (mediaState?.audio_enabled) {
    badge.classList.add('live');
    badge.title = 'Voice live';
    badge.textContent = 'Voice';
  } else {
    badge.classList.add('cam-off');
    badge.title = 'Camera off';
    badge.setAttribute('aria-label', 'Camera off');
    badge.innerHTML = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10.66 6H14a2 2 0 0 1 2 2v2.34l1 1L22 8v8"/><path d="M16 16a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h2"/><line x1="2" y1="2" x2="22" y2="22"/></svg>';
  }
  inner.append(badge);
  frame.append(inner);

  if (isTurn) {
    const beacon = document.createElement('span');
    beacon.className = 'fch-turn-beacon';
    beacon.textContent = turnLabel || (isSelf ? 'YOUR TURN' : 'TURN');
    frame.append(beacon);
  }

  if (nertsCount != null) {
    const nb = document.createElement('span');
    nb.className = 'fch-nerts-badge' + (nertsCount <= 3 ? ' urgent' : '');
    nb.textContent = String(nertsCount);
    frame.append(nb);
  }

  const nameRow = document.createElement('span');
  nameRow.className = 'fch-seat-name';
  if (isDealer) {
    const puck = document.createElement('span');
    puck.className = 'fch-dealer-puck';
    puck.title = 'Dealer';
    puck.textContent = 'D';
    nameRow.append(puck);
  }
  if (pegDotColor) {
    const dot = document.createElement('span');
    dot.className = 'fch-peg-name-dot';
    dot.style.background = pegDotColor;
    nameRow.append(dot);
  }
  if (deckSwatchColor) {
    const sw = document.createElement('span');
    sw.className = 'fch-deck-swatch';
    sw.style.background = deckSwatchColor;
    nameRow.append(sw);
  }
  const cleanSelfName = (seat.name || '').trim().toLowerCase() === 'you' ? 'You' : seat.name;
  nameRow.append(document.createTextNode(isSelf ? cleanSelfName : seat.name));

  identity.append(frame, nameRow);

  const statParts = [];
  if (statText) statParts.push(statText);
  if (cardCount != null && cardCount > 0 && !isSelf && nertsCount == null) {
    statParts.push(cardCount === 1 ? '1 card' : `${cardCount} cards`);
  }
  if (statParts.length) {
    const statEl = document.createElement('span');
    statEl.className = 'fch-seat-stat';
    statEl.textContent = statParts.join(' · ');
    identity.append(statEl);
  }

  pod.append(identity);

  if (calloutText) {
    const chip = document.createElement('span');
    const isRedSuitChip = calloutKind === 'brass' && /[♥♦]/.test(calloutText);
    chip.className = `fch-callout ${calloutKind}${isRedSuitChip ? ' red-suit' : ''}`;
    chip.textContent = calloutText;
    pod.append(chip);
  }

  return pod;
}

export function renderParlorTable({
  seats,
  orderedSeatIds,
  mySeatId,
  onlineSeatIds,
  video,
  seatProps,
  centerEl,
  extraClass = '',
}) {
  const { opponents } = seatsClockwiseFrom(seats, orderedSeatIds, mySeatId);
  const onlineSet = new Set(onlineSeatIds || (seats || []).map((s) => s.id));

  let leftSeats = [];
  let topSeats = [];
  let rightSeats = [];

  if (opponents.length === 1) {
    topSeats = [opponents[0]];
  } else if (opponents.length === 2) {
    topSeats = [opponents[0], opponents[1]];
  } else if (opponents.length === 3) {
    leftSeats = [opponents[0]];
    topSeats = [opponents[1]];
    rightSeats = [opponents[2]];
  } else if (opponents.length === 4) {
    leftSeats = [opponents[0]];
    topSeats = [opponents[1], opponents[2]];
    rightSeats = [opponents[3]];
  } else if (opponents.length >= 5) {
    leftSeats = [opponents[0]];
    topSeats = opponents.slice(1, opponents.length - 1);
    rightSeats = [opponents[opponents.length - 1]];
  }

  const makePod = (seat, calloutSide) => {
    const props = seatProps ? seatProps(seat) : {};
    return renderSeatPod(seat, {
      isOnline: onlineSet.has(seat.id),
      mediaState: video?.getSeatMediaState?.(seat.id),
      calloutSide,
      ...props,
    });
  };

  const table = document.createElement('div');
  table.className = 'fch-parlor-table' + (extraClass ? ` ${extraClass}` : '');

  table.style.setProperty('--chairs', Math.max(1, Math.min(4, opponents.length)));

  if (topSeats.length) {
    const topRow = document.createElement('div');
    topRow.className = 'fch-perimeter-top';
    for (const s of topSeats) topRow.append(makePod(s, 'below'));
    table.append(topRow);
  }

  const hasSides = leftSeats.length > 0 || rightSeats.length > 0;
  const middle = document.createElement('div');
  middle.className = 'fch-perimeter-middle' + (hasSides ? '' : ' no-sides');

  if (hasSides) {
    const leftCol = document.createElement('div');
    leftCol.className = 'fch-side-col';
    for (const s of leftSeats) leftCol.append(makePod(s, 'below'));
    middle.append(leftCol);
  }

  const arena = document.createElement('div');
  arena.className = 'fch-arena-center';
  if (centerEl) arena.append(centerEl);
  middle.append(arena);

  if (hasSides) {
    const rightCol = document.createElement('div');
    rightCol.className = 'fch-side-col';
    for (const s of rightSeats) rightCol.append(makePod(s, 'below'));
    middle.append(rightCol);
  }

  table.append(middle);
  return table;
}

/// Phase 2 Bottom Parlor Dock: anchors YOUR identical compact 4:3 Self-Chair beside
/// your tight curved central hand fan (never a 940px full-width bottom status bar!).
export function renderPlayerDock({
  mySeatId,
  myName,
  video = null,
  isTurn = false,
  turnLabel = 'YOUR TURN',
  isDealer = false,
  statText = '',
  calloutText = '',
  calloutKind = 'brass',
  pegDotColor = null,
  nertsCount = null,
  deckSwatchColor = null,
  selfCompanionEl = null,
  fanEl = null,
  utilityEl = null,
  prefs = null,
}) {
  const dock = document.createElement('div');
  dock.className = 'fch-player-dock' + (prefs?.handedness === 'left' ? ' left-handed' : '');

  const selfPod = renderSeatPod(
    { id: mySeatId || 'me', name: myName || 'You' },
    {
      isSelf: true,
      isTurn,
      turnLabel,
      isDealer,
      isOnline: true,
      mediaState: video?.getSeatMediaState?.(mySeatId),
      statText,
      pegDotColor,
      nertsCount,
      deckSwatchColor,
      calloutText,
      calloutKind,
      calloutSide: 'above',
    },
  );
  selfPod.classList.add('fch-self-chair');

  let selfSlot = selfPod;
  if (selfCompanionEl) {
    const group = document.createElement('div');
    group.className = 'fch-self-companion-group fch-self-chair';
    selfPod.classList.remove('fch-self-chair');
    group.append(selfPod, selfCompanionEl);
    selfSlot = group;
  }

  const fanWrap = document.createElement('div');
  fanWrap.className = 'fch-dock-fan-wrap';
  if (fanEl) fanWrap.append(fanEl);

  const utilWrap = document.createElement('div');
  utilWrap.className = 'fch-dock-utility';
  if (utilityEl) utilWrap.append(utilityEl);

  dock.append(selfSlot, fanWrap, utilWrap);
  return dock;
}

// Legacy shim redirecting straight to compact Self-Chair so no full-width self bar ever renders
export function renderSelfSeatRow(opts) {
  return renderPlayerDock({
    mySeatId: opts.mySeatId,
    myName: opts.myName,
    isTurn: opts.isTurn,
    turnLabel: opts.statusText || 'YOUR TURN',
    isDealer: opts.isDealer,
    statText: opts.statText,
    utilityEl: opts.extraEl,
  });
}

export function renderScoreBar(scores, seats) {
  const bar = document.createElement('div');
  bar.className = 'fch-context-bar';
  for (const [key, val] of Object.entries(scores || {})) {
    const pill = document.createElement('span');
    pill.textContent = `${seatName(seats, key)}: ${val}`;
    bar.append(pill);
  }
  return bar;
}

export function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

export function cleanSeatLabel(seats, seatId, mySeatId = null) {
  const raw = seatName(seats, seatId);
  if (seatId === mySeatId && raw.trim().toLowerCase() === 'you') return 'You';
  return raw;
}

export function possessiveSeatLabel(seats, seatId, mySeatId, noun) {
  const clean = cleanSeatLabel(seats, seatId, mySeatId);
  if (seatId === mySeatId && clean.toLowerCase() === 'you') return `Your ${noun}`;
  return `${clean}${clean.endsWith('s') ? '’' : '’s'} ${noun}`;
}

const SLASH_SVG = `<svg class="paper-slash-svg" viewBox="0 0 44 24" preserveAspectRatio="none" aria-hidden="true"><path d="M -2 19 Q 22 12 46 6" fill="none" stroke="rgba(78,68,58,0.82)" stroke-width="1.85" stroke-linecap="round"/></svg>`;
const WINNER_LOOP_SVG = `<svg class="paper-winner-svg" viewBox="0 0 64 38" preserveAspectRatio="none" aria-hidden="true"><path d="M 44 4 C 24 1 4 8 4 19 C 4 30 20 36 37 35 C 53 34 61 25 60 16 C 59 7 47 3 34 5" fill="none" stroke="#a42a2c" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>`;

/// Peeking-edge pseudo-thumbnail of the unlined family notebook docked flush to the right rim.
export function renderPeekingScoreEdge({
  mode = 'individual', // 'individual' | 'teams' | 'bridge'
  myLabel = 'You',
  myScore = 0,
  myPriorScores = [],
  nextLabel = '',
  nextScore = null,
  nextPriorScores = [],
  weLabel = 'We',
  theyLabel = 'They',
  weScore = 0,
  theyScore = 0,
  wePriorScores = [],
  theyPriorScores = [],
  onClick = null,
} = {}) {
  const btn = document.createElement('button');
  btn.type = 'button';
  btn.className = `fch-score-peek mode-${mode}`;
  if (mode === 'bridge' || mode === 'teams') {
    btn.setAttribute('aria-label', `Open score sheet. ${weLabel} ${weScore ?? 0}, ${theyLabel} ${theyScore ?? 0}.`);
  } else {
    btn.setAttribute('aria-label', `Open score sheet. ${myLabel} ${myScore ?? 0}.`);
  }
  if (onClick) btn.onclick = onClick;

  if (mode === 'bridge') {
    btn.innerHTML = `
      <span class="peek-bridge-grid">
        <span class="peek-bridge-hdr"><span>WE</span><span>THEY</span></span>
        <span class="peek-bridge-bar"></span>
        <span class="peek-bridge-nums"><strong>${weScore ?? 0}</strong><strong>${theyScore ?? 0}</strong></span>
      </span>
    `;
    return btn;
  }

  if (mode === 'teams') {
    const renderCol = (lbl, priors, cur) => {
      const pHtml = (priors || []).slice(-2).map(
        (v) => `<span class="peek-num crossed">${v}${SLASH_SVG}</span>`,
      ).join('');
      return `
        <span class="peek-col">
          <span class="peek-hdr">${escapeHtml(lbl)}</span>
          ${pHtml}
          <span class="peek-num current">${cur ?? 0}</span>
        </span>
      `;
    };
    btn.innerHTML = `<span class="peek-cols">${renderCol(weLabel, wePriorScores, weScore)}${renderCol(theyLabel, theyPriorScores, theyScore)}</span>`;
    return btn;
  }

  // Individual mode: your full column + adjacent neighbor column header fading cleanly off the right rim.
  const myPriors = (myPriorScores || []).slice(-2);
  const myColHtml = `
    <span class="peek-col is-mine">
      <span class="peek-hdr">${escapeHtml(myLabel)}</span>
      ${myPriors.map((v) => `<span class="peek-num crossed">${v}${SLASH_SVG}</span>`).join('')}
      <span class="peek-num current">${myScore ?? 0}</span>
    </span>
  `;
  const bleedColHtml = nextLabel
    ? `
      <span class="peek-col is-bleed" aria-hidden="true">
        <span class="peek-hdr">${escapeHtml(nextLabel)}</span>
      </span>
    `
    : '';

  btn.innerHTML = `<span class="peek-cols">${myColHtml}${bleedColHtml}</span>`;
  return btn;
}

/// Plain unlined family notebook page laid directly on the card table.
export function renderPaperScorePad({
  columns = [],
  rows = [],
}) {
  const pad = document.createElement('div');
  pad.className = 'paper-pad';

  const table = document.createElement('table');
  table.className = 'paper-pad-table';

  const thead = document.createElement('thead');
  const htr = document.createElement('tr');
  for (const col of columns) {
    const th = document.createElement('th');
    th.innerHTML = `<span class="paper-col-name">${escapeHtml(col.title)}</span>${col.subtitle ? `<span class="paper-col-sub">${escapeHtml(col.subtitle)}</span>` : ''}`;
    htr.append(th);
  }
  thead.append(htr);
  table.append(thead);

  const tbody = document.createElement('tbody');
  for (const row of rows) {
    const tr = document.createElement('tr');
    for (const col of columns) {
      const td = document.createElement('td');
      const cell = row.cells?.[col.id];
      if (cell && cell.cumulative != null) {
        let html = '';
        if (cell.note) html += `<span class="paper-cell-note">${escapeHtml(cell.note)}</span>`;
        const numCls = `paper-score-num${cell.isCrossedOff ? ' crossed' : ''}${cell.isWinnerScore ? ' winner' : ''}`;
        const overlay = cell.isCrossedOff ? SLASH_SVG : (cell.isWinnerScore ? WINNER_LOOP_SVG : '');
        html += `<span class="paper-cell-main"><span class="${numCls}">${cell.cumulative}${overlay}</span></span>`;
        td.innerHTML = html;
        if (cell.write) {
          const button = document.createElement('button');
          button.type = 'button';
          button.className = 'paper-write';
          button.setAttribute('aria-label', cell.writeLabel);
          const number = td.querySelector('.paper-cell-main');
          number.replaceWith(button);
          if (cell.blank) button.textContent = 'Write';
          else button.append(number);
          button.onclick = () => cell.write(button);
        }
      }
      tr.append(td);
    }
    tbody.append(tr);
  }
  table.append(tbody);
  pad.append(table);

  if (!rows.length) {
    const blank = document.createElement('div');
    blank.className = 'paper-pad-blank-space';
    blank.setAttribute('aria-hidden', 'true');
    pad.append(blank);
  }

  return pad;
}

/// Pure unlined cream Bridge T-Pad (WE | THEY, ONE vertical center pen line, ONE horizontal T-bar).
export function renderBridgeTPad({ state, scores, seats, mySeatId, isFinished = false }) {
  const partnerships = state.partnerships || {};
  const nsSeats = partnerships.NS || [state.compass_seats?.N || 'North', state.compass_seats?.S || 'South'];
  const ewSeats = partnerships.EW || [state.compass_seats?.E || 'East', state.compass_seats?.W || 'West'];
  const viewerIsNS = nsSeats.includes(mySeatId);
  const weSide = viewerIsNS ? 'NS' : 'EW';
  const theySide = viewerIsNS ? 'EW' : 'NS';
  const weSeats = viewerIsNS ? nsSeats : ewSeats;
  const theySeats = viewerIsNS ? ewSeats : nsSeats;
  const weNames = weSeats.map((s) => cleanSeatLabel(seats, s, mySeatId)).join(' · ');
  const theyNames = theySeats.map((s) => cleanSeatLabel(seats, s, mySeatId)).join(' · ');
  const weTotal = scores?.[weSide]
    ?? scores?.[weSeats[0]]
    ?? (viewerIsNS
      ? ((state.rubber?.ns_below_total || 0) + (state.rubber?.ns_above_total || 0))
      : ((state.rubber?.ew_below_total || 0) + (state.rubber?.ew_above_total || 0)));
  const theyTotal = scores?.[theySide]
    ?? scores?.[theySeats[0]]
    ?? (viewerIsNS
      ? ((state.rubber?.ew_below_total || 0) + (state.rubber?.ew_above_total || 0))
      : ((state.rubber?.ns_below_total || 0) + (state.rubber?.ns_above_total || 0)));

  const deals = (state.deal_history && state.deal_history.length)
    ? state.deal_history
    : (state.last_breakdown ? [state.last_breakdown] : []);

  const aboveFor = (side) => {
    const out = [];
    for (const d of deals) {
      if (d.passed_out || d.awarded_to !== side) continue;
      const pts = (d.overtrick_score || 0) + (d.undertrick_penalty || 0) + (d.game_bonus || 0)
        + (d.part_score_bonus || 0) + (d.slam_bonus || 0) + (d.insult_bonus || 0) + (d.rubber_bonus || 0);
      if (pts <= 0) continue;
      out.push(pts);
    }
    return out;
  };

  const weAbove = aboveFor(weSide);
  const theyAbove = aboveFor(theySide);

  const below = [];
  let wePart = 0;
  let theyPart = 0;
  for (const d of deals) {
    if (d.passed_out || !d.made || !(d.contract_trick_score > 0)) continue;
    const side = d.awarded_to;
    let closesGame = false;
    if (side === weSide) {
      wePart += d.contract_trick_score;
      if (wePart >= 100 || (state.rules?.scoring_mode === 'chicago' && d.contract_trick_score >= 100)) {
        closesGame = true; wePart = 0; theyPart = 0;
      }
    } else {
      theyPart += d.contract_trick_score;
      if (theyPart >= 100 || (state.rules?.scoring_mode === 'chicago' && d.contract_trick_score >= 100)) {
        closesGame = true; wePart = 0; theyPart = 0;
      }
    }
    below.push({ side, pts: d.contract_trick_score, closesGame });
  }

  const hasScores = weAbove.length > 0 || theyAbove.length > 0 || below.length > 0 || weTotal > 0 || theyTotal > 0;
  const pad = document.createElement('div');
  pad.className = 'paper-pad bridge-tpad';
  pad.innerHTML = `
    <div class="bridge-tpad-cols">
      <div class="bridge-tpad-hdr"><strong>WE</strong><span>${escapeHtml(weNames)}</span></div>
      <div class="bridge-tpad-vrule"></div>
      <div class="bridge-tpad-hdr"><strong>THEY</strong><span>${escapeHtml(theyNames)}</span></div>
    </div>
    <div class="bridge-tpad-cols">
      <div class="bridge-tpad-above-col">
        ${weAbove.slice().reverse().map((pts) => `<div class="bridge-tpad-entry-pts">${pts}</div>`).join('')}
      </div>
      <div class="bridge-tpad-vrule"></div>
      <div class="bridge-tpad-above-col">
        ${theyAbove.slice().reverse().map((pts) => `<div class="bridge-tpad-entry-pts">${pts}</div>`).join('')}
      </div>
    </div>
    <div class="bridge-tpad-hline"></div>
    <div class="bridge-tpad-below-zone">
      ${below.length ? below.map((b) => `
        <div class="bridge-tpad-cols">
          <div class="bridge-tpad-below-cell">${b.side === weSide ? `<span class="bridge-tpad-entry-pts">${b.pts}</span>` : ''}</div>
          <div class="bridge-tpad-vrule"></div>
          <div class="bridge-tpad-below-cell">${b.side === theySide ? `<span class="bridge-tpad-entry-pts">${b.pts}</span>` : ''}</div>
        </div>
        ${b.closesGame ? '<div class="bridge-tpad-gameline"></div>' : ''}
      `).join('') : `
        <div class="bridge-tpad-cols">
          <div class="bridge-tpad-below-cell is-blank"></div>
          <div class="bridge-tpad-vrule"></div>
          <div class="bridge-tpad-below-cell is-blank"></div>
        </div>
      `}
    </div>
    ${hasScores ? `
      <div class="bridge-tpad-sumline"></div>
      <div class="bridge-tpad-cols">
        <div class="bridge-tpad-total-cell">
          <span class="paper-score-num${isFinished && weTotal >= theyTotal && weTotal > 0 ? ' winner' : ''}">${weTotal}${isFinished && weTotal >= theyTotal && weTotal > 0 ? WINNER_LOOP_SVG : ''}</span>
        </div>
        <div class="bridge-tpad-vrule"></div>
        <div class="bridge-tpad-total-cell">
          <span class="paper-score-num${isFinished && theyTotal >= weTotal && theyTotal > 0 ? ' winner' : ''}">${theyTotal}${isFinished && theyTotal >= weTotal && theyTotal > 0 ? WINNER_LOOP_SVG : ''}</span>
        </div>
      </div>
    ` : ''}
  `;
  return pad;
}

/// Clean tabletop modal overlay laid directly over the dimmed green felt to glance at a score sheet.
export function openPaperPadOverlay(contentEls) {
  document.querySelector('.paper-pad-backdrop')?.close();
  const backdrop = document.createElement('dialog');
  backdrop.className = 'paper-pad-backdrop';
  backdrop.setAttribute('aria-label', 'Score Sheet');
  backdrop.onclose = () => backdrop.remove();
  backdrop.onclick = event => {
    if (event.target === backdrop) backdrop.close();
  };
  const modal = document.createElement('div');
  modal.className = 'paper-pad-modal';
  const done = document.createElement('button');
  done.className = 'paper-done';
  done.textContent = 'Done';
  done.onclick = () => backdrop.close();
  modal.append(done);

  const items = Array.isArray(contentEls) ? contentEls : [contentEls];
  for (const el of items) {
    if (el) modal.append(el);
  }
  backdrop.append(modal);
  document.body.append(backdrop);
  backdrop.showModal();
}
