// Shared parlor tabletop, seat-pod, playing-card, and score helpers for all six games.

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

const SUIT_ORDER = { spades: 0, hearts: 1, clubs: 2, diamonds: 3 };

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
      suitKey: 'joker',
      rankKey: hi ? 'high_joker' : 'low_joker',
      red: hi,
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

export function isPitchTrumpCard(card, trumpSuit) {
  if (!trumpSuit) return false;
  const p = cardParts(card);
  if (p.isJoker) return true;
  if (p.suitKey === trumpSuit) return true;
  if (p.rankKey === 'jack' && p.suitKey === sameColorSuit(trumpSuit)) return true;
  return false;
}

export function sortHandCards(cards, { trumpSuit = null, mode = 'trump_first' } = {}) {
  const list = [...(cards || [])];
  if (mode === 'manual') return list;
  const scoreCard = (c) => {
    const p = cardParts(c);
    const r = p.isJoker ? (p.isHighJoker ? 16 : 15) : (RANK_ORDER[p.rankKey] || 0);
    const s = SUIT_ORDER[p.suitKey] ?? 4;
    if (mode === 'rank_then_suit') return [-r, s];
    const isTrump = mode === 'trump_first' && trumpSuit && isPitchTrumpCard(c, trumpSuit);
    if (isTrump) {
      let trRank = r;
      if (p.rankKey === 'jack' && p.suitKey === trumpSuit) trRank = 11.6;
      else if (p.rankKey === 'jack' && p.suitKey === sameColorSuit(trumpSuit)) trRank = 11.4;
      else if (p.isHighJoker) trRank = 11.2;
      else if (p.isLowJoker || (p.isJoker && !p.isHighJoker)) trRank = 11.1;
      return [0, -trRank];
    }
    return [1 + s, -r];
  };
  list.sort((a, b) => {
    const ka = scoreCard(a);
    const kb = scoreCard(b);
    return ka[0] !== kb[0] ? ka[0] - kb[0] : ka[1] - kb[1];
  });
  return list;
}

export function renderCardEl(
  card,
  {
    playable = false,
    selected = false,
    winner = false,
    dimmed = false,
    compact = false,
    back = false,
    topBadge = null,
    topBadgeBlack = false,
    bottomBadge = null,
    bottomBadgeKind = 'kept',
    onClick = null,
  } = {},
) {
  const tag = playable || onClick ? 'button' : 'div';
  const node = document.createElement(tag);
  if (tag === 'button') node.type = 'button';

  if (back) {
    node.className = 'fch-card back' + (compact ? ' compact' : '') + (playable ? ' playable' : '');
    node.textContent = '✦';
    if (onClick) node.onclick = onClick;
    return node;
  }

  const { label, suit, suitKey, red, isJoker } = cardParts(card);
  let cls = 'fch-card';
  if (red) cls += ' red';
  if (suitKey) cls += ` ${suitKey}`;
  if (compact) cls += ' compact';
  if (playable) cls += ' playable';
  if (selected) cls += ' selected';
  if (winner) cls += ' winner';
  if (dimmed) cls += ' dimmed';
  node.className = cls;
  node.setAttribute('aria-label', isJoker ? `${label} Joker` : `${label} of ${SUIT_NAMES[suitKey] || suit}`);

  const centerMarkup = isJoker
    ? `<span class="pip" style="font-size:.95em;line-height:1.1;text-align:center">${suit}<br><small style="font-size:.52em;letter-spacing:.06em;font-family:system-ui">JOKER</small></span>`
    : `<span class="pip">${suit}</span>`;

  node.innerHTML = `
    <span class="tl">${escapeHtml(label)}<br>${escapeHtml(suit)}</span>
    ${centerMarkup}
    <span class="br" aria-hidden="true">${escapeHtml(label)}<br>${escapeHtml(suit)}</span>
  `;

  if (topBadge) {
    const b = document.createElement('span');
    b.className = 'card-top-badge' + (topBadgeBlack ? ' black' : '');
    b.textContent = topBadge;
    node.append(b);
  }
  if (bottomBadge) {
    const b = document.createElement('span');
    b.className = `card-bot-badge ${bottomBadgeKind}`;
    b.textContent = bottomBadge;
    node.append(b);
  }
  if (onClick) node.onclick = onClick;
  return node;
}

export function seatName(seats, id) {
  if (!id) return '';
  const found = (seats || []).find((s) => s.id === id);
  return found ? found.name : id;
}

export function seatMonogram(name) {
  const parts = String(name || '?').trim().split(/\s+/).filter(Boolean);
  if (parts.length >= 2) return `${parts[0][0]}${parts[1][0]}`.toUpperCase();
  return (parts[0] || '?').slice(0, 2).toUpperCase();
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
    isTurn = false,
    turnLabel = 'Turn',
    isDealer = false,
    isOnline = true,
    mediaState = null,
    statText = '',
    calloutText = '',
    calloutKind = 'brass',
    calloutSide = 'below',
  } = {},
) {
  const pod = document.createElement('div');
  let cls = 'fch-seat-pod';
  if (isTurn) cls += ' is-turn';
  if (!isOnline) cls += ' is-offline';
  if (calloutSide === 'right' && calloutText) cls += ' callout-right';
  if (calloutSide === 'left' && calloutText) cls += ' callout-left';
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
    badge.textContent = 'Away';
  } else if (mediaState?.in_external_call) {
    badge.classList.add('phone');
    badge.textContent = 'Call';
  } else if (mediaState?.video_enabled) {
    badge.classList.add('live');
    badge.textContent = mediaState.audio_enabled ? 'Live' : 'Muted';
  } else if (mediaState?.audio_enabled) {
    badge.classList.add('live');
    badge.textContent = 'Voice';
  } else {
    badge.textContent = 'Cam off';
  }
  inner.append(badge);
  frame.append(inner);

  if (isTurn) {
    const beacon = document.createElement('span');
    beacon.className = 'fch-turn-beacon';
    beacon.textContent = turnLabel || 'Turn';
    frame.append(beacon);
  }

  if (isDealer) {
    const puck = document.createElement('span');
    puck.className = 'fch-dealer-puck';
    puck.title = 'Dealer';
    puck.textContent = 'D';
    frame.append(puck);
  }

  const nameEl = document.createElement('span');
  nameEl.className = 'fch-seat-name';
  nameEl.textContent = seat.name;

  identity.append(frame, nameEl);

  if (statText) {
    const statEl = document.createElement('span');
    statEl.className = 'fch-seat-stat';
    statEl.textContent = statText;
    identity.append(statEl);
  }

  pod.append(identity);

  if (calloutText) {
    const chip = document.createElement('span');
    chip.className = `fch-callout ${calloutKind}`;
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
    // 4-handed (Bridge, Cribbage, Pitch-4): Left -> Top -> Right clockwise from You
    leftSeats = [opponents[0]];
    topSeats = [opponents[1]];
    rightSeats = [opponents[2]];
  } else if (opponents.length === 4) {
    // 5-handed (Pitch): Left -> Top-Left -> Top-Right -> Right clockwise from You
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
    for (const s of leftSeats) leftCol.append(makePod(s, 'right'));
    middle.append(leftCol);
  }

  const arena = document.createElement('div');
  arena.className = 'fch-arena-center';
  if (centerEl) arena.append(centerEl);
  middle.append(arena);

  if (hasSides) {
    const rightCol = document.createElement('div');
    rightCol.className = 'fch-side-col';
    for (const s of rightSeats) rightCol.append(makePod(s, 'left'));
    middle.append(rightCol);
  }

  table.append(middle);
  return table;
}

export function renderSelfSeatRow({
  mySeatId,
  myName,
  isTurn = false,
  isDealer = false,
  statusText = '',
  statText = '',
  extraEl = null,
}) {
  const row = document.createElement('div');
  row.className = 'fch-self-row' + (isTurn ? ' is-turn' : '');

  const left = document.createElement('div');
  left.className = 'fch-self-left';

  if (mySeatId) {
    const preview = document.createElement('div');
    preview.className = 'fch-self-preview';
    preview.dataset.seat = mySeatId;
    left.append(preview);
  }

  if (isDealer) {
    const puck = document.createElement('span');
    puck.className = 'fch-dealer-puck';
    puck.style.position = 'static';
    puck.title = 'You are dealer';
    puck.textContent = 'D';
    left.append(puck);
  }

  const label = document.createElement('strong');
  label.style.color = isTurn ? 'var(--brass)' : 'var(--text)';
  label.textContent = myName ? `${myName} (You)` : 'You';
  left.append(label);

  if (statText) {
    const stat = document.createElement('span');
    stat.className = 'muted';
    stat.textContent = `· ${statText}`;
    left.append(stat);
  }

  const right = document.createElement('div');
  right.className = 'fch-row';
  if (statusText) {
    const status = document.createElement('span');
    status.className = isTurn ? 'fch-turn-beacon' : 'fch-self-wait';
    status.textContent = statusText;
    right.append(status);
  }
  if (extraEl) right.append(extraEl);

  row.append(left, right);
  return row;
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
