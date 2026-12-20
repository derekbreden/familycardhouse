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

export function cardParts(card) {
  const face = card?.face || card;
  if (!face) {
    return { label: '?', suit: '', suitKey: '', rankKey: '', red: false, isJoker: false, isHighJoker: false };
  }
  if (face.kind === 'joker' || face.joker) {
    const hi = String(face.joker || face.tier || '').toLowerCase() === 'high';
    return {
      label: hi ? 'HI' : 'LO',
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

export function pitchTrumpStrength(card, trumpSuit, pointsMode = 'thirteen') {
  if (!trumpSuit) return null;
  const mode = String(pointsMode || 'thirteen').toLowerCase();
  const hasJokers = mode !== 'three';
  const hasOffJack = mode !== 'three';
  const hasOffThree = mode === 'thirteen';
  const p = cardParts(card);

  if (p.isJoker) {
    if (!hasJokers) return null;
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

  // Pre-trump auction: [HI★, LO☆] leftmost + wide parting gap + void-aware alternating suits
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
  let cls = 'fch-card';
  cls += displayMode === 'cascadeTop' ? ' cascade-top' : ' fan-side';
  if (p.red) cls += ' red';
  if (p.suitKey) cls += ` ${p.suitKey}`;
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
  node.setAttribute('aria-label', p.isJoker ? `${p.label} Joker` : `${p.label} of ${SUIT_NAMES[p.suitKey] || p.suit}`);

  const isTen = p.label === '10';
  const rankSpan = `<span class="rk${isTen ? ' is-ten' : ''}">${escapeHtml(p.label)}</span>`;
  const pipSpan = `<span class="sp">${escapeHtml(p.suit)}</span>`;

  if (displayMode === 'cascadeTop') {
    node.innerHTML = `
      <span class="cascade-strip">${rankSpan}${pipSpan}</span>
      <span class="center-pip" aria-hidden="true">${escapeHtml(p.suit)}</span>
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
      microHtml = `<span class="micro-trump${redCls}">${sym}</span><span class="micro-3pt">3pt</span>`;
    } else if (pitchRole?.kind === 'on_three') {
      microHtml = `<span class="micro-3pt">3pt</span>`;
    }

    const isCourt = p.rankKey === 'king' || p.rankKey === 'queen' || p.rankKey === 'jack';
    let centerContent;
    if (p.isJoker) {
      centerContent = compact
        ? `<span class="center-joker"><strong>${escapeHtml(p.suit)}</strong><small>${p.isHighJoker ? 'BIG' : 'LIL'}</small></span>`
        : `<span class="center-pip joker-star" aria-hidden="true">${escapeHtml(p.suit)}</span>`;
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

// MARK: - Physical Curved Overlapping Held Hand Fan (`.fch-fan`)

export function renderHeldFan(
  orderedItems,
  {
    prefs = null,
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

  const displayItems = isLeft ? [...orderedItems].reverse() : orderedItems;
  const maxTilt = count >= 10 ? 8.5 : (count >= 7 ? 7.0 : 5.2);
  const archDrop = count <= 3 ? 3 : 11;

  displayItems.forEach((item, idx) => {
    const card = item.card || item;
    const t = count > 1 ? (idx / (count - 1)) * 2 - 1 : 0;
    const isSel = selectedIds?.has?.(card.id) || false;
    const isDisc = markedDiscardIds?.has?.(card.id) || false;
    const isPlay = playableIds ? playableIds.has(card.id) : Boolean(onCardClick);
    const isDim = dimNonPlayable && (!playableIds || !isPlay);
    const angle = isSel ? 0 : (t * maxTilt);
    const yDrop = isSel ? 0 : (t * t * archDrop);

    const slot = document.createElement('div');
    slot.className = 'fch-fan-slot';
    if (idx > 0) {
      const gapKey = isLeft ? (displayItems[idx - 1]?.gapBefore || 'none') : (item.gapBefore || 'none');
      if (gapKey === 'trump') slot.classList.add('gap-trump');
      else if (gapKey === 'suit') slot.classList.add('gap-suit');
    }
    if (isSel) slot.classList.add('is-selected');
    if (isDisc) slot.classList.add('is-discard');
    slot.style.setProperty('--fan-angle', `${angle.toFixed(2)}deg`);
    slot.style.setProperty('--fan-drop', `${yDrop.toFixed(1)}px`);
    slot.style.zIndex = String(isSel ? count + 20 : (isLeft ? count - idx : idx + 1));

    const el = renderCardEl(card, {
      displayMode: 'fanSide',
      pitchRole: item.pitchRole,
      trumpSuitForAccent,
      isMandatoryKeeper: mandatoryKeeperIds?.has?.(card.id) || false,
      isMarkedDiscard: isDisc,
      playable: isPlay || Boolean(onCardClick),
      selected: isSel,
      dimmed: isDim,
      onClick: onCardClick ? () => onCardClick(card) : null,
    });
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
        dimmed,
        onClick: canPlay && onCardClick ? () => onCardClick(card) : null,
      });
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
  nameRow.append(document.createTextNode(isSelf ? `${seat.name} (You)` : seat.name));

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
