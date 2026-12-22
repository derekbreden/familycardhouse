import { RANK_LABELS, jesterHatSvg, jokerStarSvg, face, pip, roadBack, nertsBack } from './pitch-deck.js';
import { escapeHtml } from './table.js';

export { RANK_LABELS, jesterHatSvg, jokerStarSvg };

export const SUIT_SYMBOLS = {
  clubs: '♣',
  diamonds: '♦',
  hearts: '♥',
  spades: '♠',
};

// Unicode text-presentation selector (\uFE0E) prevents Safari/iOS/Android from
// hijacking playing-card suits into glossy Color Emoji that ignore CSS ink color.
export const SUIT_TEXT_SYMBOLS = {
  clubs: '♣\uFE0E',
  diamonds: '♦\uFE0E',
  hearts: '♥\uFE0E',
  spades: '♠\uFE0E',
};

export function withTextPresentation(text) {
  return String(text ?? '').replace(/([♠♥♦♣])(?!\uFE0E)/g, '$1\uFE0E');
}

export function formatCardText(card, equalJokers = false) {
  return withTextPresentation(cardName(card, equalJokers));
}

export function suitChipHtml(rankText, suitKey, {
  className = '',
  showSuitColor = false,
} = {}) {
  const key = String(suitKey || '').toLowerCase();
  const isRed = key === 'hearts' || key === 'diamonds';
  const colorCls = showSuitColor ? ` is-suit-colored${isRed ? ' is-red' : ''}` : '';
  const extra = className ? ` ${className}` : '';
  return `<span class="fch-card-token ${escapeHtml(key)}${colorCls}${extra}"><span class="fch-card-rank">${escapeHtml(rankText)}</span>${pip(key)}</span>`;
}

export function cardTokenHtml(card, {
  equalJokers = false,
  compactJoker = false,
  showSuitColor = false,
  className = '',
} = {}) {
  const p = cardParts(card);
  const extra = className ? ` ${className}` : '';
  if (p.isJoker) {
    const full = equalJokers ? 'Joker' : `${p.label} ★\uFE0E`;
    const short = equalJokers ? 'Jkr' : (p.isHighJoker ? 'Hi ★\uFE0E' : 'Lo ☆\uFE0E');
    if (compactJoker) {
      return `<span class="fch-card-token is-joker${extra}"><span class="pc-play-full">${escapeHtml(full)}</span><span class="pc-play-short">${escapeHtml(short)}</span></span>`;
    }
    return `<span class="fch-card-token is-joker${extra}"><span class="fch-card-rank">${escapeHtml(full)}</span></span>`;
  }
  return suitChipHtml(p.label, p.suitKey, { showSuitColor, className });
}

export function actionCardHtml(verb, card, opts = {}) {
  const verbSpan = `<span class="fch-action-verb">${escapeHtml(String(verb || '').trim())}</span>`;
  return `<span class="fch-action-card">${verbSpan}${cardTokenHtml(card, opts)}</span>`;
}

export const SUIT_NAMES = {
  clubs: 'Clubs',
  diamonds: 'Diamonds',
  hearts: 'Hearts',
  spades: 'Spades',
};

export const SUIT_IS_RED = { hearts: true, diamonds: true, spades: false, clubs: false };

const RANK_ORDER = {
  two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8,
  nine: 9, ten: 10, jack: 11, queen: 12, king: 13, ace: 14,
};

const RANK_ORDER_ACE_LOW = {
  ace: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7,
  eight: 8, nine: 9, ten: 10, jack: 11, queen: 12, king: 13,
};

export function cardParts(card) {
  const cardFace = card?.face || card;
  if (!cardFace) {
    return { label: '?', suit: '', suitKey: '', rankKey: '', red: false, isJoker: false, isHighJoker: false };
  }
  if (cardFace.kind === 'joker' || cardFace.joker) {
    const hi = String(cardFace.joker || cardFace.tier || '').toLowerCase() === 'high';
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
  const suitKey = String(cardFace.suit || '').toLowerCase();
  const rankKey = String(cardFace.rank || '').toLowerCase();
  const suit = SUIT_SYMBOLS[suitKey] || cardFace.suit || '';
  const label = RANK_LABELS[rankKey] || String(cardFace.rank || '');
  const red = suitKey === 'hearts' || suitKey === 'diamonds';
  return { label, suit, suitKey, rankKey, red, isJoker: false, isHighJoker: false };
}

export function cardName(card, equalJokers = false) {
  const p = cardParts(card);
  if (p.isJoker && equalJokers) return 'Joker';
  return p.isJoker ? (p.isHighJoker ? 'High Joker' : 'Low Joker') : p.label + p.suit;
}

export function cardAccessibleName(card, equalJokers = false) {
  const p = cardParts(card);
  if (p.isJoker) return equalJokers ? 'Joker' : (p.isHighJoker ? 'High Joker' : 'Low Joker');
  return `${p.label} of ${SUIT_NAMES[p.suitKey] || p.suit}`;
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
    if (p.rankKey === 'three' && mode !== 'three') {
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

export function orderPitchHand(cards, { trumpSuit = null, pointsMode = 'thirteen', firstJokerHigh = true } = {}) {
  const list = [...(cards || [])];
  if (!list.length) return [];

  if (trumpSuit) {
    const trumps = [];
    const offs = [];
    for (const c of list) {
      const s = pitchTrumpStrength(c, trumpSuit, pointsMode, firstJokerHigh);
      if (s !== null) trumps.push({ card: c, strength: s });
      else offs.push(c);
    }
    trumps.sort((a, b) => (b.strength - a.strength)
      || ((cardParts(b.card).isHighJoker ? 1 : 0) - (cardParts(a.card).isHighJoker ? 1 : 0))
      || ((a.card.id || 0) - (b.card.id || 0)));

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

export function pitchExchangePartition(cards, { trumpSuit = null, pointsMode = 'thirteen', firstJokerHigh = true } = {}) {
  const ordered = orderPitchHand(cards, { trumpSuit, pointsMode, firstJokerHigh });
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
  const list = [...(cards || [])];
  if (!list.length) return [];
  const jokers = list
    .filter((c) => cardParts(c).isJoker)
    .sort((a, b) => ((cardParts(b).isHighJoker ? 2 : 1) - (cardParts(a).isHighJoker ? 2 : 1))
      || ((a.id || 0) - (b.id || 0)));
  const suited = list.filter((c) => !cardParts(c).isJoker);

  if (mode === 'byRank') {
    const orderedSuited = orderCribbageHand(suited);
    const orderedJokers = jokers.map((card, idx) => ({
      card,
      gapBefore: idx === 0 && orderedSuited.length ? 'suit' : 'none',
      pitchRole: { kind: 'off', isTrump: false },
    }));
    return [...orderedSuited, ...orderedJokers];
  }

  const suitOrder = alternatingSuitOrder(suited.map((c) => cardParts(c).suitKey));
  const suitIdx = Object.fromEntries(suitOrder.map((s, i) => [s, i]));
  suited.sort((a, b) => {
    const pa = cardParts(a);
    const pb = cardParts(b);
    const sa = suitIdx[pa.suitKey] ?? 99;
    const sb = suitIdx[pb.suitKey] ?? 99;
    if (sa !== sb) return sa - sb;
    return (RANK_ORDER_ACE_LOW[pa.rankKey] ?? 99) - (RANK_ORDER_ACE_LOW[pb.rankKey] ?? 99);
  });

  const out = jokers.map((card) => ({
    card,
    gapBefore: 'none',
    pitchRole: { kind: 'off', isTrump: false },
  }));
  let prevSuit = null;
  suited.forEach((card, idx) => {
    const sk = cardParts(card).suitKey;
    const gap = idx === 0 && jokers.length ? 'suit' : (prevSuit && prevSuit !== sk ? 'suit' : 'none');
    prevSuit = sk;
    out.push({ card, gapBefore: gap, pitchRole: { kind: 'off', isTrump: false } });
  });
  return out;
}

// Legacy alias kept compatible if referenced anywhere
export function sortHandCards(cards, { trumpSuit = null, mode = 'trump_first', pointsMode = 'thirteen', firstJokerHigh = true } = {}) {
  if (mode === 'rank_then_suit') return orderCribbageHand(cards).map((x) => x.card);
  if (mode === 'suit_then_rank') return orderBridgeHand(cards, { trumpSuit }).map((x) => x.card);
  return orderPitchHand(cards, { trumpSuit, pointsMode, firstJokerHigh }).map((x) => x.card);
}

// MARK: - Card Rendering

export function buildCardFaceHtml(card, {
  displayMode = 'fanSide',
  equalJokers = false,
  isMarkedDiscard = false,
} = {}) {
  const p = cardParts(card);
  const filledJoker = equalJokers || p.isHighJoker;
  const cascade = displayMode === 'cascadeTop';
  const drawing = p.isJoker
    ? { joker: filledJoker ? 'high' : 'low' }
    : { rank: p.rankKey, suit: p.suitKey };
  let html = face({ face: drawing }, { layer: cascade ? 'center' : undefined });
  if (cascade) {
    // A vertical pile exposes only the top edge. Keep both marks in that strip.
    const rank = p.isJoker ? jesterHatSvg(filledJoker) : escapeHtml(p.label);
    const suit = p.isJoker ? jokerStarSvg(filledJoker) : pip(p.suitKey);
    html += `<span class="cascade-strip">
      <span class="rk${p.isJoker ? ' joker-rk' : p.label === '10' ? ' is-ten' : ''}">${rank}</span>
      <span class="sp${p.isJoker ? ' joker-sp' : ''}">${suit}</span></span>`;
  }
  if (isMarkedDiscard) html += '<span class="discard-x" aria-hidden="true">×</span>';
  return html;
}

export function renderCardBack({
  compact = false,
  playable = false,
  deckIndex = null,
  onClick = null,
} = {}) {
  const tag = playable || onClick ? 'button' : 'div';
  const node = document.createElement(tag);
  if (tag === 'button') node.type = 'button';
  node.draggable = false;
  node.className = 'fch-card back' + (compact ? ' compact' : '') + (playable ? ' playable' : '');
  node.innerHTML = deckIndex == null ? roadBack : nertsBack(deckIndex);
  if (onClick) {
    node.setAttribute('aria-label', deckIndex == null ? 'Draw a card' : 'Flip stock');
    node.onclick = onClick;
  }
  return node;
}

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
    deckIndex = null,
    equalJokers = false,
    onClick = null,
  } = {},
) {
  if (back) {
    return renderCardBack({ compact, playable, deckIndex, onClick });
  }

  const tag = playable || onClick ? 'button' : 'div';
  const node = document.createElement(tag);
  if (tag === 'button') node.type = 'button';
  node.draggable = false;

  const p = cardParts(card);
  const isTrump = Boolean(pitchRole?.isTrump);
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
  if (card?.id != null) node.dataset.card = String(card.id);
  node.setAttribute('aria-label', cardAccessibleName(card, equalJokers));
  node.innerHTML = buildCardFaceHtml(card, { displayMode, equalJokers, isMarkedDiscard });

  if (onClick) node.onclick = onClick;
  return node;
}
