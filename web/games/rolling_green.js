import { confirmChoice, openModalDialog, isKeyboardModality } from '../settings.js';
import { applyPlayerNameSizing } from '../player-name.js';
import { nertsBack, face } from './pitch-deck.js';
import {
  cardParts,
  orderRollingGreenHand,
  withTextPresentation,
  cardTokenHtml as sharedCardTokenHtml,
  actionCardHtml,
} from './cards.js';
import { bindRootClear, prefersReducedMotion } from './hand.js';
import { renderPaperScorePad, openPaperPadOverlay } from './scorepad.js';
import {
  seatsClockwiseFrom,
  cleanSeatLabel,
  possessive,
  getRootState,
  lockActionButtons,
  escapeHtml,
  element,
  renderSeatPod,
  patchSeatPod,
  showTableToast,
  clearTableToast,
} from './table.js';
import {
  mountBetweenHands,
  cleanupBetweenHands,
  mountWhileWeVisit,
} from './between.js';

const TAU = Math.PI * 2;
const ROUND_NAMES = [
  '', '', '', 'Threes', 'Fours', 'Fives', 'Sixes', 'Sevens',
  'Eights', 'Nines', 'Tens', 'Jacks', 'Queens', 'Kings',
];
const RANK_NUM = {
  ace: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7,
  eight: 8, nine: 9, ten: 10, jack: 11, queen: 12, king: 13,
};
const SPOKEN_RANK = [
  'Joker', 'Ace', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven',
  'Eight', 'Nine', 'Ten', 'Jack', 'Queen', 'King',
];
const SUIT_SYM = { hearts: '♥', clubs: '♣', spades: '♠', diamonds: '♦' };

const px = (n) => `${n}px`;
const centered = (i, count) => i - (count - 1) / 2;
const clamp = (x, lo, hi) => Math.max(lo, Math.min(x, hi));
const normalizeAngle = (a) => Math.atan2(Math.sin(a), Math.cos(a));

const backUrlCache = new Map();
const faceDataCache = new Map();

function deckBackUrl(deckIndex) {
  const idx = ((Math.trunc(Number(deckIndex) || 0) % 8) + 8) % 8;
  if (!backUrlCache.has(idx)) {
    backUrlCache.set(idx, `url("data:image/svg+xml,${encodeURIComponent(nertsBack(idx))}")`);
  }
  return backUrlCache.get(idx);
}

function cardFaceInfo(card, highContrast = false, fan = null) {
  const p = cardParts(card);
  const print = fan ? `${fan.left}:${fan.scale}:${fan.inset}` : 'table';
  const key = `${p.isJoker ? (p.isHighJoker ? 'jh' : 'jl') : `${p.rankKey}_${p.suitKey}`}:${highContrast ? 1 : 0}:${print}`;
  if (!faceDataCache.has(key)) {
    const drawing = p.isJoker
      ? { joker: p.isHighJoker ? 'high' : 'low' }
      : { rank: p.rankKey, suit: p.suitKey };
    let color;
    if (highContrast && !p.isJoker) {
      if (p.suitKey === 'diamonds') color = '#1a53a6';
      else if (p.suitKey === 'clubs') color = '#146c3e';
      else if (p.suitKey === 'hearts') color = '#c41e2e';
      else if (p.suitKey === 'spades') color = '#151918';
    }
    const rawSvg = face({ face: drawing }, { color, fan, layer: fan?.inset ? 'corner' : undefined })
      .replace(/color="([^"]+)"/, 'color="$1" style="color:$1"');
    const dataUri = `data:image/svg+xml,${encodeURIComponent(rawSvg)}`;
    faceDataCache.set(key, { key, dataUri, cssUrl: `url("${dataUri}")` });
  }
  return faceDataCache.get(key);
}

function cardRankNum(card) {
  const p = cardParts(card);
  if (p.isJoker) return 0;
  return RANK_NUM[p.rankKey] || 0;
}

function isWildCard(card, roundRank) {
  const p = cardParts(card);
  return p.isJoker || cardRankNum(card) === roundRank;
}

function cardPenalty(card, roundRank) {
  if (isWildCard(card, roundRank)) return 50;
  return Math.min(cardRankNum(card), 10);
}

function roundMultiplier(roundRank) {
  return roundRank === 13 ? 3 : roundRank === 12 ? 2 : 1;
}

function cardShortText(card) {
  const p = cardParts(card);
  if (p.isJoker) return 'Joker';
  return withTextPresentation(p.label + (SUIT_SYM[p.suitKey] || p.suit || ''));
}

function cardSpokenName(card) {
  const p = cardParts(card);
  if (p.isJoker) return 'Joker';
  const r = cardRankNum(card);
  return `${SPOKEN_RANK[r] || p.label} of ${p.suitKey || p.suit}`;
}

function pointsText(v) {
  const n = Number(v) || 0;
  return `${n} ${n === 1 ? 'pt' : 'pts'}`;
}

function arrangement(cards, roundRank) {
  if (!cards || cards.length < 3) return null;
  const ids = new Set(cards.map((c) => c.id));
  if (ids.size !== cards.length) return null;
  const fixed = cards.filter((c) => !isWildCard(c, roundRank));
  if (fixed.length === 0 || fixed.every((c) => cardRankNum(c) === cardRankNum(fixed[0]))) {
    return { kind: 'set', cards };
  }
  if (cards.length > 13) return null;
  const suit = cardParts(fixed[0]).suitKey;
  if (!suit || !fixed.every((c) => cardParts(c).suitKey === suit)) return null;
  const byRank = new Map();
  for (const c of fixed) {
    const r = cardRankNum(c);
    if (!r || byRank.has(r)) return null;
    byRank.set(r, c);
  }
  const nums = [...byRank.keys()];
  const lo = Math.min(...nums);
  const hi = Math.max(...nums);
  if (hi - lo >= cards.length) return null;
  const start = Math.min(lo, 14 - cards.length);
  const wilds = cards.filter((c) => isWildCard(c, roundRank));
  const ordered = [];
  for (let i = 0; i < cards.length; i++) {
    const slot = start + i;
    ordered.push(byRank.get(slot) || wilds.shift());
  }
  return { kind: 'run', cards: ordered };
}

function isAceHighAttempt(cards, roundRank) {
  if (!cards || cards.length < 3) return false;
  const fixed = cards.filter((c) => !isWildCard(c, roundRank));
  if (fixed.length < 2) return false;
  const suit = cardParts(fixed[0]).suitKey;
  if (!suit || !fixed.every((c) => cardParts(c).suitKey === suit)) return false;
  const hasAce = fixed.some((c) => cardRankNum(c) === 1);
  const hasKing = fixed.some((c) => cardRankNum(c) === 13);
  return hasAce && hasKing;
}

function orderedHandCards(handRaw, drawnCardId, sortMode = 'bySuit') {
  if (!handRaw.length) return [];
  const drawn = drawnCardId != null ? handRaw.find((c) => c.id === drawnCardId) : null;
  const rest = drawn ? handRaw.filter((c) => c.id !== drawnCardId) : handRaw;
  const sorted = orderRollingGreenHand(rest, sortMode).map((x) => x.card);
  if (drawn) sorted.push(drawn);
  return sorted;
}

// Mirror the paper and its exposed corners together. A draw sits outside the
// sorted rows, so taking the ninth or fourteenth card never moves a card between rows.
export function rollingGreenHandLayout({ width, heightLimit, count, hasDraw, left, stack, short, inPlay }) {
  const held = count - (hasDraw ? 1 : 0);
  const twoRows = stack && width <= 540 && held >= 8;
  const back = twoRows ? Math.ceil(held / 2) : 0;
  const longest = Math.max(1, back, held - back);
  const span = width * (stack ? 0.92 : 0.94);
  const reserve = inPlay && held > 0 ? 1.18 : 0;
  const cap = short ? 64 : twoRows ? 82 : stack && width < 550 ? 102 : 122;
  const rowSpacing = twoRows ? 0.96 : 0;
  const w = Math.min(cap, span / (1 + reserve + (twoRows ? 0.47 : 0.44) * (longest - 1)),
    (heightLimit - 4) / (1.46 + 0.19 + rowSpacing));
  const rowGap = w * rowSpacing;
  const lift = Math.min(20, w * 0.19);
  const extra = hasDraw ? reserve * w : 0;
  const dir = left ? -1 : 1;
  const step = Math.min(w * 1.045, (span - extra - w) / Math.max(1, longest - 1));
  const reach = (longest - 1) * step + w;
  const height = count ? Math.min(heightLimit, w * 1.46 + lift + rowGap + 4) : 0;
  const slots = Array.from({ length: count }, (_, index) => {
    const drawn = index === held;
    const n = index < back ? back : held - back;
    const i = index < back ? index : index - back;
    const offset = centered(i, n);
    const tilt = drawn ? 0.8 : offset / Math.max(1, n / 2);
    const dx = drawn ? (reach + extra - w) / 2 : offset * step - extra / 2;
    const dy = drawn ? rowGap / 2 : index < back ? 0 : rowGap;
    const indexOnly = !drawn && i < n - 1 && step < w * 0.62;
    return {
      x: dir * dx, y: lift + 2 + dy + tilt * tilt * w * 0.035 + w * 0.7,
      rotation: dir * tilt * (twoRows ? 2.6 : 3.4) * Math.PI / 180,
      lift: back && !drawn && index >= back ? w * 0.135 : lift,
      inset: indexOnly ? Math.min(45, Math.round(90 * step / w)) : null,
    };
  });
  return { w, height, slots };
}

// Gentle tabletop wood-knock audio & double gold ripple
let sharedAudio = null;
function audioReady() {
  if (typeof window === 'undefined') return;
  const Ctor = window.AudioContext || window.webkitAudioContext;
  if (!Ctor) return;
  try {
    sharedAudio ??= new Ctor();
    if (sharedAudio.state === 'suspended') sharedAudio.resume().catch(() => {});
  } catch {}
}

function playKnockEffect(cloth, seatEl) {
  if (!cloth || !seatEl) return;
  const rect = seatEl.getBoundingClientRect();
  const base = cloth.getBoundingClientRect();
  const x = rect.left - base.left + rect.width / 2;
  const y = rect.top - base.top + rect.height / 2;
  const reduced = prefersReducedMotion();
  for (const delay of [0, 175]) {
    if (!reduced && typeof HTMLElement.prototype.animate === 'function') {
      const ring = document.createElement('div');
      ring.className = 'rg-knock-ripple';
      ring.style.left = px(x);
      ring.style.top = px(y);
      cloth.append(ring);
      const anim = ring.animate(
        [{ transform: 'scale(.3)', opacity: 0.95 }, { transform: 'scale(2)', opacity: 0 }],
        { duration: 560, delay },
      );
      anim.onfinish = () => ring.remove();
      anim.oncancel = () => ring.remove();
    }
    if (sharedAudio && sharedAudio.state === 'running') {
      try {
        for (const [hz, strength] of [[165, 0.16], [368, 0.068], [542, 0.025]]) {
          const t0 = sharedAudio.currentTime + delay / 1000;
          const osc = sharedAudio.createOscillator();
          const gain = sharedAudio.createGain();
          osc.frequency.setValueAtTime(hz * (delay ? 1.04 : 1), t0);
          osc.frequency.exponentialRampToValueAtTime(hz * 0.74, t0 + 0.072);
          gain.gain.setValueAtTime(0.0001, t0);
          gain.gain.exponentialRampToValueAtTime(strength, t0 + 0.003);
          gain.gain.exponentialRampToValueAtTime(0.0001, t0 + 0.114);
          osc.connect(gain).connect(sharedAudio.destination);
          osc.start(t0);
          osc.stop(t0 + 0.12);
        }
      } catch {}
    }
  }
}

function openGroupsDialog(ownerSeatId, st, seats, me, highContrast) {
  const existing = document.getElementById('rg-groups-dialog');
  if (existing) {
    if (existing.open) existing.close();
    existing.remove();
  }
  const dialog = document.createElement('dialog');
  dialog.id = 'rg-groups-dialog';
  dialog.className = 'rg-groups-dialog';
  dialog.setAttribute('aria-labelledby', 'rg-group-title');

  const head = element('div', 'rg-dialog-head');
  const label = cleanSeatLabel(seats, ownerSeatId, me);
  const heading = element('h2', '', ownerSeatId === me && label.toLowerCase() === 'you'
    ? 'Your cards'
    : `${possessive(label)} cards`);
  heading.id = 'rg-group-title';

  const closeBtn = element('button', 'rg-dialog-close', 'Done');
  closeBtn.type = 'button';
  closeBtn.title = 'Back to table';
  closeBtn.onclick = () => dialog.close();

  head.append(heading, closeBtn);

  const rows = element('div', 'rg-groups-rows');
  const seatMelds = (st.melds || []).filter((m) => m.owner_seat === ownerSeatId);
  const spread = (cards) => {
    const wrap = element('div', 'rg-spread');
    for (const c of cards) {
      const info = cardFaceInfo(c, highContrast);
      const img = document.createElement('img');
      img.width = 90;
      img.height = 126;
      img.src = info.dataUri;
      img.alt = cardSpokenName(c);
      img.draggable = false;
      wrap.append(img);
    }
    return wrap;
  };

  if (seatMelds.length) {
    rows.append(element('h3', '', 'Laid down'));
    for (const m of seatMelds) {
      rows.append(spread(m.cards || []));
    }
  }

  const revealed = st.revealed_hands?.[ownerSeatId];
  if (Array.isArray(revealed) && revealed.length) {
    const pts = st.last_round_summary?.round_scores?.[ownerSeatId];
    rows.append(element('h3', '', `Still in hand${pts != null ? ` · ${pointsText(pts)}` : ''}`));
    rows.append(spread(orderRollingGreenHand(revealed, 'bySuit').map((x) => x.card)));
  }

  dialog.append(head, rows);
  document.body.append(dialog);
  openModalDialog(dialog, {
    dismissible: true,
    initialFocus: closeBtn,
    onClose: () => dialog.remove(),
  });
}

function rgStateFor(root) {
  return getRootState(root, () => ({
    rosterKey: '',
    shell: null,
    pick: [],
    targetId: null,
    handSort: 'bySuit',
    lastRoundKey: '',
    lastKnockSeq: null,
    lastVersion: null,
    pendingVersion: -1,
    unlockPending: null,
    paired: false,
    shuffleTimer: null,
    shuffleStep: 0,
    visitCtrl: null,
    latest: null,
  }), 'rolling_green');
}

function stopGrandpaShuffle(rgState) {
  if (rgState.shuffleTimer != null) {
    clearTimeout(rgState.shuffleTimer);
    rgState.shuffleTimer = null;
  }
  rgState.paired = false;
}

function buildShell(root, orderedSeats, me, rgState) {
  const surface = element('div', 'rg-surface');

  // Quiet top felt strip sharing baseline with Menu: tappable round & wild/scores trigger
  const bar = element('div', 'rg-bar');
  const roundBtn = element('button', 'rg-round-btn');
  roundBtn.type = 'button';
  roundBtn.setAttribute('aria-haspopup', 'dialog');
  const roundCoin = element('span', 'rg-round-coin');
  roundCoin.setAttribute('aria-hidden', 'true');
  const roundCoinRank = element('span', 'rg-round-coin-rank');
  roundCoin.append(roundCoinRank);
  const roundLabel = element('span', 'rg-round-label');
  roundBtn.append(roundCoin, roundLabel);
  bar.append(roundBtn);

  const cloth = element('div', 'rg-cloth');
  const seatEls = new Map();
  for (const sid of orderedSeats) {
    const seatEl = element('div', 'rg-seat' + (sid === me ? ' is-self' : ''));
    seatEl.dataset.seat = sid;
    const pod = renderSeatPod({ id: sid }, { isSelf: sid === me });
    const sub = element('span', 'rg-seat-sub');
    seatEl.append(pod, sub);
    cloth.append(seatEl);
    seatEls.set(sid, { el: seatEl, pod, sub });
  }

  const disc = element('div', 'rg-disc');
  disc.setAttribute('aria-hidden', 'true');
  const wildCoin = element('div', 'rg-wild-coin');
  wildCoin.setAttribute('aria-hidden', 'true');
  wildCoin.innerHTML = '<span class="rg-wild-bezel"></span><span class="rg-wild-face"><span class="rg-wild-rank"></span><span class="rg-wild-sub">WILD</span><span class="rg-wild-mult" hidden></span></span>';
  const wildCoinRank = wildCoin.querySelector('.rg-wild-rank');
  const wildCoinMult = wildCoin.querySelector('.rg-wild-mult');
  const empty = element('div', 'rg-empty');
  empty.hidden = true;
  const sweep = element('div', 'rg-sweep');
  sweep.setAttribute('role', 'group');
  sweep.setAttribute('aria-label', 'Drag the cards around the ring or use the arrow keys to push them');
  sweep.tabIndex = 0;
  sweep.hidden = true;
  const pack = element('div', 'rg-pack');
  const pointer = element('span', 'rg-pointer');
  pointer.hidden = true;
  pointer.setAttribute('aria-hidden', 'true');
  cloth.append(disc, wildCoin, empty, sweep, pack, pointer);

  const whoSr = element('span', 'rg-sr');
  whoSr.setAttribute('role', 'status');
  whoSr.setAttribute('aria-live', 'polite');
  whoSr.setAttribute('aria-atomic', 'true');

  const actions = element('div', 'rg-actions');
  actions.hidden = true;
  const victory = element('h2', 'rg-victory');
  victory.hidden = true;
  const ctrl = element('div', 'rg-ctrl');
  const prevBtn = element('button', 'rg-step', '‹');
  prevBtn.type = 'button';
  prevBtn.hidden = true;
  prevBtn.setAttribute('aria-label', 'Previous card in the ring');
  const primaryBtn = element('button', 'rg-press');
  primaryBtn.type = 'button';
  primaryBtn.hidden = true;
  const nextBtn = element('button', 'rg-step', '›');
  nextBtn.type = 'button';
  nextBtn.hidden = true;
  nextBtn.setAttribute('aria-label', 'Next card in the ring');
  ctrl.append(prevBtn, primaryBtn, nextBtn);
  const betweenSlot = element('div', 'rg-between-slot');
  betweenSlot.hidden = true;
  const visitSlot = element('div', 'rg-visit-slot');
  visitSlot.hidden = true;
  actions.append(victory, ctrl, betweenSlot, visitSlot);

  surface.append(bar, cloth, whoSr, actions);
  root.replaceChildren(surface);

  const shell = {
    surface,
    bar,
    roundBtn,
    roundCoin,
    roundCoinRank,
    roundLabel,
    cloth,
    seatEls,
    disc,
    wildCoin,
    wildCoinRank,
    wildCoinMult,
    empty,
    sweep,
    pack,
    pointer,
    actions,
    victory,
    betweenSlot,
    visitSlot,
    whoSr,
    ctrl,
    prevBtn,
    primaryBtn,
    nextBtn,
    sprites: new Map(),
    geo: null,
    primaryAction: null,
    observer: null,
    keyHandler: null,
    pushes: new Map(),
    pendingSpawnRaf: null,
    pendingSpawnSet: new Set(),
    destroy() {
      this.observer?.disconnect();
      if (this.keyHandler) document.removeEventListener('keydown', this.keyHandler);
      if (this.pendingSpawnRaf != null) cancelAnimationFrame(this.pendingSpawnRaf);
      this.pendingSpawnSet.clear();
      for (const info of this.sprites.values()) clearTimeout(info.lowerTimer);
      this.sprites.clear();
      this.pushes.clear();
    },
  };

  // Sweep pointer/keyboard wash handlers (persisted across renders!)
  const polarPos = (e) => {
    const g = shell.geo;
    if (!g) return { a: 0, r: 0 };
    const rect = cloth.getBoundingClientRect();
    const x = (e.clientX - rect.left - g.cx) / g.rx;
    const y = (e.clientY - rect.top - g.cy) / g.ry;
    return { a: Math.atan2(y, x), r: Math.hypot(x, y) };
  };

  const sendPush = (visAngle, da, dr, radius = 0.58) => {
    const cur = rgState.latest;
    if (!cur || cur.view.phase !== 'wash' || !cur.legal.push_wash) return;
    const clampedDa = clamp(da, -0.48, 0.48);
    const clampedDr = clamp(dr, -0.5, 0.5);
    if (Math.abs(clampedDa) <= 1e-4 && Math.abs(clampedDr) <= 1e-4) return;
    const authAngle = normalizeAngle(visAngle - cur.angleOffset);
    cur.ctx.sendAction({
      action: 'push_wash',
      angle: authAngle,
      delta_angle: clampedDa,
      delta_radius: clampedDr,
      radius,
    });
  };

  sweep.onmousedown = (e) => {
    e.preventDefault();
  };
  sweep.onfocus = () => {
    if (!isKeyboardModality()) sweep.blur();
  };
  sweep.onpointerdown = (e) => {
    if (e.button !== 0 && e.pointerType === 'mouse') return;
    audioReady();
    sweep.setPointerCapture?.(e.pointerId);
    shell.pushes.set(e.pointerId, { ...polarPos(e), dragged: false, lastSent: 0 });
  };
  sweep.onpointermove = (e) => {
    const prev = shell.pushes.get(e.pointerId);
    if (!prev) return;
    const now = polarPos(e);
    const da = normalizeAngle(now.a - prev.a) * 1.8;
    const dr = now.r - prev.r;
    const tNow = performance.now();
    if (now.r > 0.24 && (Math.abs(da) > 0.035 || Math.abs(dr) > 0.04) && tNow - prev.lastSent >= 38) {
      sendPush(now.a, da, dr, 0.58);
      shell.pushes.set(e.pointerId, { ...now, dragged: true, lastSent: tNow });
    } else if (Math.abs(da) > 0.02 || Math.abs(dr) > 0.02) {
      prev.dragged = true;
    }
  };
  sweep.onpointerup = (e) => {
    const prev = shell.pushes.get(e.pointerId);
    if (prev && !prev.dragged) sendPush(prev.a, 0.48, 0.12, 0.58);
    shell.pushes.delete(e.pointerId);
    if (!isKeyboardModality() && document.activeElement === sweep) sweep.blur();
  };
  sweep.onpointercancel = (e) => {
    shell.pushes.delete(e.pointerId);
    if (!isKeyboardModality() && document.activeElement === sweep) sweep.blur();
  };
  sweep.onlostpointercapture = (e) => shell.pushes.delete(e.pointerId);
  sweep.onkeydown = (e) => {
    const dir = { ArrowLeft: Math.PI, ArrowUp: 1.5 * Math.PI, ArrowDown: 0.5 * Math.PI, ArrowRight: 0 };
    if (dir[e.key] !== undefined) {
      e.preventDefault();
      audioReady();
      sendPush(dir[e.key], 0.52, 0.12, 1.0);
    }
  };

  prevBtn.onclick = () => rgState.latest?.cycleRing(-1);
  nextBtn.onclick = () => rgState.latest?.cycleRing(1);
  primaryBtn.onclick = () => { audioReady(); shell.primaryAction?.(); };
  roundBtn.onclick = () => { audioReady(); rgState.latest?.openScore(); };

  shell.keyHandler = (e) => {
    if (!surface.isConnected || document.querySelector('dialog[open]')) return;
    if (e.key === 'Enter' && document.activeElement === document.body && shell.primaryAction && !primaryBtn.hidden && !primaryBtn.disabled) {
      e.preventDefault();
      audioReady();
      shell.primaryAction();
    }
  };
  document.addEventListener('keydown', shell.keyHandler);

  if (typeof ResizeObserver !== 'undefined') {
    shell.observer = new ResizeObserver(() => {
      if (surface.isConnected) rgState.latest?.layout(true);
    });
    shell.observer.observe(cloth);
  }

  return shell;
}

export function renderRollingGreen(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, rerender, prefs } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const players = st.players || [];
  const orderedSeats = players.length ? players.map((p) => p.seat_id) : seats.map((s) => s.id);
  const onlineSet = new Set(onlineSeatIds || seats.map((s) => s.id));
  const myIndex = Math.max(0, orderedSeats.indexOf(me));
  const seatCount = Math.max(1, orderedSeats.length);
  const angleOffset = -(TAU * myIndex) / seatCount;
  const { opponents } = seatsClockwiseFrom(seats, orderedSeats, me);
  const legal = view.legal_actions || {};
  const roundRank = Number(st.round_rank) || 3;
  const roundName = st.round_name || ROUND_NAMES[roundRank] || 'Round';
  const highContrast = Boolean(prefs?.high_contrast);
  const circle = st.circle || [];
  const handRaw = st.your_hand || [];
  const rgState = rgStateFor(root);
  const hand = orderedHandCards(handRaw, st.drawn_card_id, rgState.handSort);
  const handById = new Map(hand.map((c) => [c.id, c]));
  const melds = st.melds || [];
  const discardPreview = st.discard_preview?.length
    ? st.discard_preview
    : (st.discard_top ? [st.discard_top] : []);
  const discardTop = st.discard_top || null;
  const playerMap = new Map(players.map((p) => [p.seat_id, p]));
  const history = (st.round_history && st.round_history.length)
    ? st.round_history
    : (st.last_round_summary ? [st.last_round_summary] : []);
  const isWash = view.phase === 'wash';
  const isPlay = view.phase === 'play';
  const isScore = view.phase === 'round_summary';
  const isMyTurn = isPlay && !view.finished && (st.turn_seat === me || (view.active_seats || []).includes(me));
  const isLastTurn = Boolean(isPlay && st.knocker && st.knocker !== me);

  const rosterKey = JSON.stringify([me, orderedSeats]);

  if (ctx.newGame || view.version !== rgState.pendingVersion) {
    rgState.unlockPending?.();
    rgState.unlockPending = null;
    rgState.pendingVersion = -1;
  }

  const roundKey = `${me}:${st.round || 1}:${roundRank}:${view.phase}`;
  if (ctx.newGame || roundKey !== rgState.lastRoundKey) {
    rgState.lastRoundKey = roundKey;
    rgState.pick = [];
    rgState.targetId = null;
    clearTableToast(root);
    if (!isWash) stopGrandpaShuffle(rgState);
  }

  // Prune stale selections/targets after server updates
  const handIds = new Set(hand.map((c) => c.id));
  rgState.pick = rgState.pick.filter((id) => handIds.has(id));
  const ringIds = new Set(circle.map((c) => c.id));
  if (rgState.targetId != null) {
    const validTarget = (discardTop && rgState.targetId === discardTop.id) || ringIds.has(rgState.targetId);
    if (!validTarget || !isMyTurn || (!legal.draw_from_circle && !legal.draw_from_discard)) {
      rgState.targetId = null;
    }
  }
  if (!isMyTurn || (!legal.lay_down && !legal.discard)) {
    rgState.pick = [];
  }

  // Mount or reuse persistent tabletop shell
  const needsShell = ctx.newGame
    || !rgState.shell
    || rgState.rosterKey !== rosterKey
    || !root.contains(rgState.shell.surface);
  if (needsShell) {
    stopGrandpaShuffle(rgState);
    cleanupBetweenHands(root);
    rgState.visitCtrl?.destroy();
    rgState.visitCtrl = null;
    rgState.shell?.destroy();
    rgState.shell = buildShell(root, orderedSeats, me, rgState);
    rgState.rosterKey = rosterKey;
    rgState.lastKnockSeq = st.last_action?.kind === 'knock' ? st.last_action.seq : null;
    rgState.lastVersion = null;
  }
  if (!isScore || view.finished) {
    cleanupBetweenHands(root);
  }
  if (!isScore || !view.finished) {
    if (rgState.visitCtrl) {
      rgState.visitCtrl.destroy();
      rgState.visitCtrl = null;
    }
  }
  const shell = rgState.shell;

  // Build unlined paper score pad (LOWEST total wins!) + optional round-count breakdown
  const buildRGPad = () => {
    const minScore = players.length
      ? Math.min(...players.map((p) => p.score ?? view.scores?.[p.seat_id] ?? 0))
      : 0;
    const winnerSet = new Set(
      view.finished
        ? players.filter((p) => (p.score ?? view.scores?.[p.seat_id] ?? 0) === minScore).map((p) => p.seat_id)
        : [],
    );
    const columns = players.map((p) => ({
      id: p.seat_id,
      title: cleanSeatLabel(seats, p.seat_id, me),
      isSelf: p.seat_id === me,
      isWinner: winnerSet.has(p.seat_id),
    }));
    const lastIdx = history.length - 1;
    const rows = history.map((r, idx) => {
      const isLatest = idx === lastIdx;
      const cells = {};
      for (const p of players) {
        const delta = r.round_scores?.[p.seat_id];
        cells[p.seat_id] = {
          cumulative: r.cumulative_scores?.[p.seat_id] ?? p.score ?? 0,
          note: delta != null ? (delta === 0 ? '0' : `+${delta}`) : '',
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && winnerSet.has(p.seat_id),
        };
      }
      return { cells, roundLabel: r.round_name || ROUND_NAMES[r.round_rank] || `R${r.round}` };
    });
    const pad = renderPaperScorePad({ columns, rows });
    pad.classList.add('rg-paper-pad');
    // Quiet table-native round/wild reminder & lowest-total rule on the notebook header
    const mult = roundMultiplier(roundRank);
    const jokersOn = st.rules?.include_jokers !== false;
    const wildLine = `${roundName}${jokersOn ? ' & jokers' : ''} wild (50 pts)`
      + (mult > 1 ? ` · ×${mult} hand` : '')
      + ' · Lowest total after kings wins';
    const note = element('p', 'rg-pad-note', wildLine);
    pad.prepend(note);
    // Prepend clean round-name stub column so Threes..Kings read down the left margin
    const headTr = pad.querySelector('thead tr');
    if (headTr) {
      const stubTh = document.createElement('th');
      stubTh.className = 'rg-pad-round';
      headTr.prepend(stubTh);
    }
    const bodyTrs = pad.querySelectorAll('tbody tr');
    bodyTrs.forEach((tr, idx) => {
      const th = document.createElement('th');
      th.className = 'rg-pad-round';
      th.scope = 'row';
      th.textContent = rows[idx]?.roundLabel || '';
      tr.prepend(th);
    });
    return pad;
  };

  const cardTokenHtml = (card) => sharedCardTokenHtml(card, {
    equalJokers: true,
    showSuitColor: true,
    className: 'rg-card-token',
  });

  const buildRoundBreakdown = () => {
    if (!isScore || !st.revealed_hands) return null;
    const box = element('div', 'rg-score-breakdown');
    const mult = roundMultiplier(roundRank);
    const title = element('h3', '', `${roundName}${mult > 1 ? ` · ×${mult}` : ''}`);
    box.append(title);
    for (const sid of orderedSeats) {
      const leftCards = orderRollingGreenHand(st.revealed_hands[sid] || [], 'bySuit').map((x) => x.card);
      const pts = st.last_round_summary?.round_scores?.[sid] ?? 0;
      const row = element('div', 'rg-breakdown-row');
      const seatLabel = cleanSeatLabel(seats, sid, me);
      const who = element('strong', 'fch-player-name', seatLabel);
      applyPlayerNameSizing(who, seatLabel);
      const detail = element('span', 'rg-breakdown-detail');
      if (!leftCards.length) {
        const tag = st.knocker === sid ? 'Knocked' : 'No cards left';
        detail.innerHTML = `${tag} &nbsp; <strong>${escapeHtml(pointsText(pts))}</strong>`;
      } else {
        const vals = leftCards.map((c) => cardPenalty(c, roundRank)).join(' + ');
        const showMath = leftCards.length > 1 || mult > 1;
        const eq = mult > 1 ? (leftCards.length > 1 ? `(${vals}) × ${mult}` : `${vals} × ${mult}`) : vals;
        const cardsStr = leftCards.map(cardTokenHtml).join(' &nbsp; ');
        detail.innerHTML = `${cardsStr}${showMath ? `<br><small>${escapeHtml(eq)}</small>` : ''} &nbsp; <strong>= ${escapeHtml(pointsText(pts))}</strong>`;
      }
      row.append(who, detail);
      box.append(row);
    }
    return box;
  };

  const openScore = () => {
    const items = [buildRGPad()];
    const breakdown = buildRoundBreakdown();
    if (breakdown) items.push(breakdown);
    openPaperPadOverlay(items, ctx.previousGames);
  };
  ctx.setScoreSheet?.(openScore);

  // Table Menu: secondary wash, sort, and round actions live inside the single Menu
  const syncMenuActions = () => {
    if (!ctx.setTableMenuContent) return;
    const menuNodes = [];
    if (isWash) {
      if (!video && orderedSeats.length >= 2 && legal.push_wash) {
        const washBtn = element('button', 'menu-row-btn', rgState.paired ? 'Stop washing' : 'Wash together');
        washBtn.type = 'button';
        washBtn.dataset.menuIcon = 'shuffle';
        washBtn.dataset.menuDetail = rgState.paired ? 'Pause shared ring wash' : 'Swirl the ring together';
        washBtn.onclick = () => {
          audioReady();
          toggleGrandpaShuffle();
          ctx.closeTableMenu?.();
          showTableToast(root, rgState.paired ? 'Swirling the ring together' : 'Stopped washing', {
            key: `rg:wash-pair:${rgState.paired}:${Date.now()}`,
            duration: 2400,
          });
          rerender?.();
        };
        menuNodes.push(washBtn);
      } else if (legal.quick_wash) {
        const swirlBtn = element('button', 'menu-row-btn', 'Swirl ring');
        swirlBtn.type = 'button';
        swirlBtn.dataset.menuIcon = 'swirl';
        swirlBtn.dataset.menuDetail = 'Give the ring a spin';
        swirlBtn.onclick = () => {
          audioReady();
          ctx.closeTableMenu?.();
          sendAction({ action: 'quick_wash' });
        };
        menuNodes.push(swirlBtn);
      }
    }
    if (isPlay && hand.length >= 4) {
      const bySuit = rgState.handSort === 'bySuit';
      const sortBtn = element('button', 'menu-row-btn', bySuit ? 'Sort hand by rank' : 'Sort hand by suit');
      sortBtn.type = 'button';
      sortBtn.dataset.menuIcon = 'sort';
      sortBtn.dataset.menuDetail = bySuit ? 'Currently sorted by suit' : 'Currently sorted by rank';
      sortBtn.onclick = () => {
        audioReady();
        rgState.handSort = bySuit ? 'byRank' : 'bySuit';
        ctx.closeTableMenu?.();
        rerender?.();
      };
      menuNodes.push(sortBtn);
    }
    if (isPlay && legal.end_round) {
      const endBtn = element('button', 'danger menu-row-btn', 'End round & score');
      endBtn.type = 'button';
      endBtn.onclick = async () => {
        if (!await confirmChoice({
          title: `End ${roundName}?`,
          action: 'End round & score',
          message: 'Everyone stops playing and cards left in hand count against each player’s score.',
          danger: true,
        })) return;
        if (!endBtn.isConnected) return;
        ctx.closeTableMenu?.();
        lockActionButtons(endBtn);
        sendAction({ action: 'end_round' });
      };
      menuNodes.push(endBtn);
    } else if (isScore && !view.finished && legal.finish_session) {
      const finBtn = element('button', 'menu-row-btn', 'Finish table early');
      finBtn.type = 'button';
      finBtn.onclick = async () => {
        if (!await confirmChoice({
          title: 'Finish table now?',
          action: 'Finish table',
          message: 'Lock the final standings after ' + roundName + '. Lowest total wins.',
        })) return;
        if (!finBtn.isConnected) return;
        ctx.closeTableMenu?.();
        lockActionButtons(finBtn);
        sendAction({ action: 'finish_session' });
      };
      menuNodes.push(finBtn);
    }
    if (menuNodes.length) {
      ctx.setTableMenuContent('This Table', menuNodes);
    }
  };

  const isLocked = () => rgState.pendingVersion === view.version;

  const commitAction = (payload) => {
    if (isLocked()) return;
    rgState.pendingVersion = view.version;
    rgState.pick = [];
    rgState.targetId = null;
    rgState.unlockPending?.();
    const timer = setTimeout(() => {
      if (rgState.pendingVersion === view.version) rgState.pendingVersion = -1;
    }, 1500);
    let observer = null;
    const cleanup = () => {
      clearTimeout(timer);
      observer?.disconnect();
      if (rgState.unlockPending === cleanup) rgState.unlockPending = null;
    };
    const fb = typeof document !== 'undefined' ? document.getElementById('table-feedback') : null;
    if (fb && typeof MutationObserver !== 'undefined') {
      observer = new MutationObserver(() => {
        if (fb.textContent && fb.textContent.trim()) {
          rgState.pendingVersion = -1;
          cleanup();
          rgState.latest?.layout(true);
        }
      });
      observer.observe(fb, { childList: true, characterData: true, subtree: true });
    }
    rgState.unlockPending = cleanup;
    sendAction(payload);
  };

  const pickedCards = () => rgState.pick.map((id) => handById.get(id)).filter(Boolean);
  const canLaySelection = (cards) => Boolean(
    legal.lay_down
    && arrangement(cards, roundRank)
    && (!legal.discard || cards.length < hand.length),
  );

  const clearSelection = () => {
    if (!rgState.pick.length && rgState.targetId == null) return;
    if (rgState.pick.length) clearTableToast(root, { resetKey: true });
    rgState.pick = [];
    rgState.targetId = null;
    rgState.latest?.layout(false);
  };
  bindRootClear(root, clearSelection);

  const cycleRing = (step, fromId = rgState.targetId, moveFocus = false) => {
    if (isLocked() || !isMyTurn || !legal.draw_from_circle || !circle.length) return;
    const sorted = [...circle].sort(
      (a, b) => normalizeAngle(a.ring_angle + angleOffset) - normalizeAngle(b.ring_angle + angleOffset),
    );
    const idx = sorted.findIndex((c) => c.id === fromId);
    const next = sorted[((idx < 0 ? 0 : idx) + step + sorted.length) % sorted.length];
    rgState.pick = [];
    rgState.targetId = next.id;
    rgState.latest?.layout(false);
    if (moveFocus) {
      shell.sprites.get(`c:${next.id}`)?.el.focus({ preventScroll: true });
    }
  };

  const toggleGrandpaShuffle = () => {
    if (rgState.paired) {
      stopGrandpaShuffle(rgState);
      syncControls();
      return;
    }
    rgState.paired = true;
    rgState.shuffleStep = 0;
    const swish = () => {
      if (!rgState.paired || !shell.surface.isConnected) {
        stopGrandpaShuffle(rgState);
        return;
      }
      const cur = rgState.latest;
      if (!cur || cur.view.phase !== 'wash' || !cur.legal.push_wash) {
        stopGrandpaShuffle(rgState);
        return;
      }
      if (!document.hidden && !document.querySelector('dialog[open]')) {
        const s = rgState.shuffleStep++;
        const visA = -Math.PI / 2 + 1.1 * Math.sin(0.24 * s);
        const da = 0.34 * Math.cos(0.24 * (s + 1));
        const dr = 0.15 * Math.sin((s + 1) * 0.5);
        cur.ctx.sendAction({
          action: 'push_wash',
          angle: normalizeAngle(visA - cur.angleOffset),
          delta_angle: clamp(da, -0.48, 0.48),
          delta_radius: dr,
          radius: 0.68,
        });
      }
      rgState.shuffleTimer = setTimeout(swish, 165);
    };
    swish();
    syncControls();
  };

  const touchSprite = (sprite) => {
    if (!sprite) return;
    if (sprite.readable) {
      openGroupsDialog(sprite.ownerSeat, st, seats, me, highContrast);
      return;
    }
    if (isLocked() || !isMyTurn) return;
    audioReady();

    if (sprite.zone === 'ring' || sprite.zone === 'top') {
      const canTake = sprite.zone === 'top' ? legal.draw_from_discard : legal.draw_from_circle;
      if (!canTake) return;
      if (rgState.targetId === sprite.cardId) {
        if (sprite.zone === 'top') commitAction({ action: 'draw_from_discard' });
        else commitAction({ action: 'draw_from_circle', card_id: sprite.cardId });
        return;
      }
      rgState.targetId = sprite.cardId;
      rgState.pick = [];
      rgState.latest?.layout(false);
      return;
    }

    if (sprite.zone === 'mine' && handById.has(sprite.cardId)) {
      rgState.targetId = null;
      const cid = sprite.cardId;
      if (rgState.pick.includes(cid)) {
        const cards = pickedCards();
        if (canLaySelection(cards)) {
          commitAction({ action: 'lay_down', card_ids: [...rgState.pick] });
          return;
        }
        if (legal.discard && rgState.pick.length === 1) {
          commitAction({ action: 'discard', card_id: cid });
          return;
        }
        rgState.pick = rgState.pick.filter((id) => id !== cid);
      } else if (legal.lay_down && (!legal.discard || hand.length > 3)) {
        rgState.pick = [...rgState.pick, cid];
      } else if (legal.discard) {
        rgState.pick = [cid];
      }
      rgState.latest?.layout(false);
    }
  };

  const swipeUpSprite = (sprite) => {
    if (!sprite || isLocked() || !isMyTurn) return false;
    audioReady();
    if (sprite.zone === 'top' && legal.draw_from_discard) {
      commitAction({ action: 'draw_from_discard' });
      return true;
    }
    if (sprite.zone === 'ring' && legal.draw_from_circle) {
      commitAction({ action: 'draw_from_circle', card_id: sprite.cardId });
      return true;
    }
    if (sprite.zone === 'mine' && handById.has(sprite.cardId)) {
      const cid = sprite.cardId;
      if (rgState.pick.length > 1 || (rgState.pick.length === 1 && !rgState.pick.includes(cid) && legal.lay_down)) {
        const trialIds = rgState.pick.includes(cid) ? [...rgState.pick] : [...rgState.pick, cid];
        const trialCards = trialIds.map((id) => handById.get(id)).filter(Boolean);
        if (canLaySelection(trialCards)) {
          commitAction({ action: 'lay_down', card_ids: trialIds });
          return true;
        }
        rgState.targetId = null;
        rgState.pick = trialIds;
        rgState.latest?.layout(false);
        return true;
      }
      if (legal.discard) {
        commitAction({ action: 'discard', card_id: cid });
        return true;
      }
      if (!rgState.pick.includes(cid)) {
        touchSprite(sprite);
        return true;
      }
    }
    return false;
  };

  // Ensure sprite DOM element exists (persisted across renders!)
  function getOrCreateSprite(key, deckIndex) {
    let info = shell.sprites.get(key);
    if (info) return info;
    const el = document.createElement('button');
    el.type = 'button';
    el.className = 'rg-card';
    el.draggable = false;
    el.innerHTML = '<span><i></i><i></i></span>';
    el.firstChild.firstChild.style.backgroundImage = deckBackUrl(deckIndex);
    info = {
      key,
      el,
      rotation: 0,
      zone: null,
      up: false,
      z: 1,
      deckIndex,
      faceKey: null,
      cardId: null,
      ownerSeat: null,
      readable: false,
      lowerTimer: null,
    };

    let hold = null;
    let skipClick = false;
    el.ondragstart = (e) => e.preventDefault();
    el.onclick = (e) => {
      if (skipClick && e.detail) { skipClick = false; return; }
      skipClick = false;
      rgState.latest?.touchSprite(info);
    };
    let returnMotion;
    const releaseHand = () => {
      if (el.style.translate && !prefersReducedMotion()) {
        returnMotion = el.animate([{ translate: el.style.translate }, { translate: '0 0' }],
          { duration: 170, easing: 'ease-out' });
      }
      hold = null;
      el.classList.remove('pulling', 'ready');
      el.style.removeProperty('translate');
    };
    el.onpointerdown = (e) => {
      if (!e.isPrimary || e.button !== 0 || el.disabled) return;
      skipClick = false;
      if (info.readable) return;
      returnMotion?.cancel();
      hold = { x: e.clientX, y: e.clientY, id: e.pointerId, zone: info.zone, max: 0 };
      el.setPointerCapture?.(e.pointerId);
    };
    el.onpointermove = (e) => {
      if (hold?.id !== e.pointerId || hold.zone !== 'mine') return;
      const up = hold.y - e.clientY;
      const across = Math.abs(e.clientX - hold.x);
      hold.max = Math.max(hold.max, Math.hypot(up, across));
      const pulling = up >= 28 && up > across * 1.15;
      el.classList.toggle('pulling', pulling);
      el.classList.toggle('ready', pulling && up > 36);
      el.style.translate = pulling ? `0 ${px(-Math.min(up, 64))}` : '';
    };
    el.onpointerup = (e) => {
      const q = hold;
      if (q?.id !== e.pointerId) return;
      releaseHand();
      const dy = q.y - e.clientY;
      const dx = Math.abs(q.x - e.clientX);
      if (q.zone !== info.zone || el.disabled) {
        skipClick = true;
      } else if (q.zone === 'mine') {
        // Returning to the starting point after a swipe must never count as the second tap.
        skipClick = Math.max(q.max, Math.hypot(dx, dy)) >= 28;
        if (dy > Math.max(36, dx * 1.15)) rgState.latest?.swipeUpSprite(info);
      } else if (dy > 29 && dx < Math.max(75, dy * 1.3)) {
        skipClick = rgState.latest?.swipeUpSprite(info);
      }
    };
    el.onpointercancel = el.onlostpointercapture = (e) => {
      if (hold?.id !== e.pointerId) return;
      skipClick = true;
      releaseHand();
    };
    el.onkeydown = (e) => {
      if (info.zone === 'ring' && e.key.startsWith('Arrow')) {
        e.preventDefault();
        const dir = e.key === 'ArrowLeft' || e.key === 'ArrowUp' ? -1 : 1;
        rgState.latest?.cycleRing(dir, info.cardId, true);
      }
    };

    shell.pack.append(el);
    shell.sprites.set(key, info);
    return info;
  }

  function syncControls() {
    const { prevBtn, primaryBtn, nextBtn, actions, betweenSlot, visitSlot, whoSr } = shell;
    prevBtn.hidden = primaryBtn.hidden = nextBtn.hidden = true;
    primaryBtn.disabled = prevBtn.disabled = nextBtn.disabled = false;
    shell.primaryAction = null;

    const showBetween = Boolean(isScore && !view.finished && legal.next_wash);
    const showVisit = Boolean(isScore && view.finished);
    if (!showBetween) {
      cleanupBetweenHands(root);
      betweenSlot.replaceChildren();
    }
    betweenSlot.hidden = !showBetween;
    if (!showVisit) {
      if (rgState.visitCtrl) {
        rgState.visitCtrl.destroy();
        rgState.visitCtrl = null;
      }
      visitSlot.replaceChildren();
    }
    visitSlot.hidden = !showVisit;

    const setPrimary = (text, fn, disabled = false, { html = null, ariaLabel = null } = {}) => {
      if (html != null) primaryBtn.innerHTML = html;
      else primaryBtn.textContent = text;
      if (ariaLabel) primaryBtn.setAttribute('aria-label', ariaLabel);
      else primaryBtn.removeAttribute('aria-label');
      primaryBtn.disabled = disabled;
      shell.primaryAction = disabled ? null : fn;
      primaryBtn.hidden = false;
    };

    const finishActionsVisibility = () => {
      actions.classList.toggle('is-between', !betweenSlot.hidden);
      actions.classList.toggle('is-finished', !visitSlot.hidden);
      actions.hidden = shell.victory.hidden && prevBtn.hidden && primaryBtn.hidden && nextBtn.hidden && betweenSlot.hidden && visitSlot.hidden;
    };
    shell.victory.hidden = true;
    shell.victory.textContent = '';

    // Screen-reader turn announcement
    const leadSeat = isPlay ? st.turn_seat : null;
    const leadName = leadSeat ? cleanSeatLabel(seats, leadSeat, me) : '';
    const leadPoss = leadSeat === me ? 'Your' : (leadName ? `${possessive(leadName)}` : '');
    const knockPrefix = isLastTurn && isMyTurn && st.knocker
      ? `${cleanSeatLabel(seats, st.knocker, me)} knocked. `
      : '';
    whoSr.textContent = knockPrefix
      + (leadSeat ? `${leadPoss}${st.is_last_turn ? ' last turn. ' : ' turn. '}` : '')
      + (discardTop ? `On top, ${cardSpokenName(discardTop)}. ` : '');

    if (isScore) {
      if (view.finished) {
        const minTotal = players.length
          ? Math.min(...players.map((p) => p.score ?? view.scores?.[p.seat_id] ?? 0))
          : 0;
        const winners = players
          .filter((p) => (p.score ?? view.scores?.[p.seat_id] ?? 0) === minTotal)
          .map((p) => cleanSeatLabel(seats, p.seat_id, me))
          .join(' & ');
        shell.victory.textContent = `${winners} won · ${minTotal}`;
        shell.victory.hidden = false;
        showTableToast(root, `${winners} won · ${minTotal}`, {
          key: `rg:done:${view.version}`,
          detail: 'Lowest total after kings wins',
          duration: 5000,
        });
        if (ctx.playAgain) {
          setPrimary(ctx.video ? 'Next game' : 'Play again', () => ctx.playAgain());
        }
        if (!rgState.visitCtrl || !rgState.visitCtrl.el.isConnected || !visitSlot.contains(rgState.visitCtrl.el)) {
          rgState.visitCtrl?.destroy();
          visitSlot.replaceChildren();
          rgState.visitCtrl = mountWhileWeVisit(visitSlot, { compact: true, showToggle: true });
        }
      } else if (legal.next_wash) {
        const nextName = (ROUND_NAMES[roundRank + 1] || 'next hand').toLowerCase();
        mountBetweenHands(betweenSlot, {
          root,
          deckMode: 'ring',
          deckIndices: [0, 1, 2, 3],
          transitionKey: `rg:r${roundRank}:v${view.version}`,
          nextLabel: `Gathering for ${nextName}`,
          shufflingLabel: `Gathering the ring · ${nextName}`,
          settleMs: 5400,
          shufflePasses: 1,
          shufflePassMs: 1350,
          shouldLeadAdvance: !ctx.video || st.dealer_seat === me || !onlineSet.has(st.dealer_seat),
          onAdvance: () => rgState.latest?.commitAction({ action: 'next_wash' }),
        });
      }
      finishActionsVisibility();
      return;
    }

    if (isWash) {
      showTableToast(root, 'Swirl the ring, then deal', {
        key: `rg:wash:${st.round || 1}:${roundRank}`,
        duration: 3600,
      });
      if (legal.start_deal) {
        setPrimary(
          `Deal ${roundRank} each`,
          () => {
            stopGrandpaShuffle(rgState);
            commitAction({ action: 'start_deal' });
          },
          false,
        );
      }
      finishActionsVisibility();
      return;
    }

    if (!isMyTurn) {
      const la = st.last_action;
      let msg = '';
      if (la && la.seat_id && la.kind !== 'wash') {
        const actor = cleanSeatLabel(seats, la.seat_id, me);
        if (la.kind === 'knock') msg = `${actor} knocks.`;
        else if (la.kind === 'draw_discard' && la.card) msg = `${actor} takes ${cardShortText(la.card)}.`;
        else if (la.kind === 'draw_ring') msg = `${actor} draws from the ring.`;
        else if (la.kind === 'lay_down') msg = `${actor} lays down ${la.count || 3}.`;
        else if (la.kind === 'discard' && la.card) msg = `${actor} discards ${cardShortText(la.card)}.`;
        else if (la.kind === 'deal') msg = `${roundName} · ${roundRank} cards each.`;
      }
      if (msg && la?.seq != null) {
        showTableToast(root, msg, {
          key: `rg:act:${la.seq}`,
          tone: la.kind === 'knock' ? 'warning' : 'info',
          duration: la.kind === 'knock' ? 4000 : 2800,
        });
      }
      finishActionsVisibility();
      return;
    }

    if (legal.knock || st.turn_stage === 'knock') {
      setPrimary('Knock', () => commitAction({ action: 'knock' }));
      finishActionsVisibility();
      return;
    }

    if (rgState.targetId != null) {
      const isDiscardTarget = Boolean(discardTop && rgState.targetId === discardTop.id);
      if (isDiscardTarget) {
        setPrimary(
          `Take ${cardShortText(discardTop)}`,
          () => commitAction({ action: 'draw_from_discard' }),
          false,
          {
            html: actionCardHtml('Take', discardTop, { equalJokers: true, showSuitColor: true }),
            ariaLabel: `Take ${cardSpokenName(discardTop)}`,
          },
        );
      } else {
        setPrimary('Draw this card', () => commitAction({ action: 'draw_from_circle', card_id: rgState.targetId }));
      }
      finishActionsVisibility();
      return;
    }

    if (rgState.pick.length) {
      const cards = pickedCards();
      if (canLaySelection(cards)) {
        clearTableToast(root, { resetKey: true });
        setPrimary(`Lay down ${cards.length}`, () => commitAction({ action: 'lay_down', card_ids: [...rgState.pick] }));
      } else if (legal.discard && cards.length === 1) {
        if (legal.lay_down && hand.length >= 4) {
          showTableToast(root, 'Select more to lay down, or discard', {
            key: `rg:pick-one:${cards[0].id}:${view.version}`,
            duration: 2400,
          });
        }
        setPrimary(
          `Discard ${cardShortText(cards[0])}`,
          () => commitAction({ action: 'discard', card_id: cards[0].id }),
          false,
          {
            html: actionCardHtml('Discard', cards[0], { equalJokers: true, showSuitColor: true }),
            ariaLabel: `Discard ${cardSpokenName(cards[0])}`,
          },
        );
      } else {
        let hint = 'Same rank or a run in one suit.';
        if (cards.length === 1) hint = 'Select three or more.';
        else if (cards.length === 2) hint = 'Pick one more.';
        else if (legal.discard && cards.length === hand.length) hint = 'Keep one to discard.';
        else if (isAceHighAttempt(cards, roundRank)) hint = 'The ace goes before the two.';
        showTableToast(root, hint, {
          key: `rg:hint:${rgState.pick.join(',')}:${view.version}`,
          duration: 2800,
        });
      }
      finishActionsVisibility();
      return;
    }

    // Idle your-turn transition toast (deduplicated per version + stage, never persistent)
    const la = st.last_action;
    if (isLastTurn && st.knocker) {
      showTableToast(root, `${cleanSeatLabel(seats, st.knocker, me)} knocked`, {
        key: `rg:last:${st.round}:${st.knocker}`,
        detail: 'Your last turn',
        tone: 'warning',
        duration: 4200,
      });
    } else if (la && la.seat_id && la.seat_id !== me && la.seq != null && la.kind !== 'wash') {
      const actor = cleanSeatLabel(seats, la.seat_id, me);
      let lead = '';
      if (la.kind === 'discard' && la.card) lead = `${actor} discarded ${cardShortText(la.card)}`;
      else if (la.kind === 'deal') lead = `${roundName} · ${roundRank} cards each`;
      if (lead) {
        const prompt = legal.discard
          ? 'Discard one'
          : (!hand.length ? 'Draw one for your discard' : (hand.length < 3 || !legal.lay_down ? 'Take the middle or ring card' : 'Lay down or draw'));
        showTableToast(root, lead, {
          key: `rg:turn:${la.seq}:${st.turn_stage}`,
          detail: prompt,
          duration: 3200,
        });
      }
    }
    finishActionsVisibility();
  }

  function layout(skip = false) {
    const { cloth, disc, empty, sweep, pack, pointer, seatEls } = shell;
    const W = cloth.clientWidth;
    const H = cloth.clientHeight;
    if (W < 40 || H < 40) return;

    const reduced = prefersReducedMotion();
    const short = typeof window !== 'undefined'
      && window.matchMedia?.('(orientation: landscape) and (max-height: 535px)').matches;
    const stack = !short && (W <= 660 || W / H < 0.99);
    cloth.classList.toggle('is-stack', stack);
    cloth.classList.toggle('is-counting', isScore);

    // Round context indicator in quiet top strip + brushed-brass Wild-Rank coin text
    const mult = roundMultiplier(roundRank);
    const wildShortRank = roundRank === 11 ? 'Js' : roundRank === 12 ? 'Qs' : roundRank === 13 ? 'Ks' : `${roundRank}s`;
    const titleParts = [roundName];
    if (mult > 1) titleParts.push(`×${mult}`);
    if (isPlay && st.knocker && !isScore) titleParts.push('After a knock');
    const titleText = titleParts.join(' · ');
    shell.roundCoinRank.textContent = wildShortRank;
    shell.roundLabel.textContent = titleText;
    shell.wildCoinRank.textContent = wildShortRank;
    if (mult > 1) {
      shell.wildCoinMult.textContent = `×${mult}`;
      shell.wildCoinMult.hidden = false;
    } else {
      shell.wildCoinMult.textContent = '';
      shell.wildCoinMult.hidden = true;
    }
    shell.roundBtn.setAttribute(
      'aria-label',
      `${titleText}. ${roundName} and jokers are wild. Open score sheet.`,
    );

    const left = prefs?.handedness === 'left';
    const indexScale = prefs?.index_size === 'extra_large' ? 1.1 : prefs?.index_size === 'standard' ? 0.94 : 1;
    const oppCount = opponents.length;
    const totalSeats = oppCount + 1;
    const wideWings = !stack && !short && W >= 860;

    // Partition ALL seats (opponents + You) uniformly so every chair has the exact same WxH video frame.
    let filmWidth = 112;
    let filmHeight = 84;
    let wingLeft = [];
    let wingRight = [];
    let topSeats = [];
    let topGridCols = 2;
    let topGridRows = 1;
    let topGridGapX = 6;
    let topGridRowH = 96;
    let ringTop = 40;
    let centerLaneW = W - 24;

    if (wideWings) {
      // Wide desktop/tablet: symmetrical left & right wings (You anchored bottom-left beside hand) + 0..2 top seats.
      if (oppCount <= 1) {
        wingLeft = [me];
        wingRight = opponents.map((s) => s.id);
      } else if (oppCount === 2) {
        wingLeft = [opponents[0].id, me];
        wingRight = [opponents[1].id];
      } else if (oppCount === 3) {
        wingLeft = [opponents[0].id, me];
        wingRight = [opponents[1].id, opponents[2].id];
      } else if (oppCount === 4) {
        wingLeft = [opponents[0].id, opponents[1].id, me];
        wingRight = [opponents[2].id, opponents[3].id];
      } else if (oppCount === 5) {
        wingLeft = [opponents[0].id, opponents[1].id, me];
        wingRight = [opponents[2].id, opponents[3].id, opponents[4].id];
      } else if (oppCount === 6) {
        wingLeft = [opponents[0].id, opponents[1].id, me];
        topSeats = [opponents[2].id];
        wingRight = [opponents[3].id, opponents[4].id, opponents[5].id];
      } else {
        wingLeft = [opponents[0].id, opponents[1].id, me];
        topSeats = [opponents[2].id, opponents[3].id];
        wingRight = [opponents[4].id, opponents[5].id, opponents[6].id];
      }
      const maxWingRows = Math.max(wingLeft.length, wingRight.length, 1);
      const maxWingW = totalSeats >= 7 ? 224 : totalSeats >= 5 ? 232 : totalSeats >= 3 ? 244 : 256;
      const availRowH = Math.floor((H - 22 - (maxWingRows - 1) * 18) / maxWingRows) - 18;
      const maxWByH = Math.floor(availRowH * (4 / 3));
      const maxWByW = Math.floor((W - 440) / 2);
      filmWidth = Math.max(148, Math.min(maxWingW, maxWByH, maxWByW));
      filmHeight = Math.round(filmWidth * 0.75);
      centerLaneW = Math.max(380, W - 2 * (filmWidth + 24));

      ringTop = topSeats.length ? (10 + filmHeight + (isWash ? 16 : 26)) : 18;
    } else if (stack) {
      // Phone & narrow portrait: ALL seats (peers + You) in a clean uniform top gallery; ring lowered strictly below!
      topGridCols = totalSeats <= 2 ? 2 : totalSeats === 3 ? 3 : totalSeats === 4 ? 2 : totalSeats <= 6 ? 3 : 4;
      topGridRows = Math.ceil(totalSeats / topGridCols);
      topGridGapX = W <= 440 ? 5 : 10;
      const marginX = W <= 440 ? 6 : 12;
      filmWidth = Math.min(276, Math.floor((W - marginX * 2 - topGridGapX * (topGridCols - 1)) / topGridCols));
      const rowMeta = W <= 440 ? 18 : 22;
      const maxHByAspect = Math.round(filmWidth * (topGridCols === 4 ? 1.15 : topGridCols === 3 ? 0.86 : 0.75));
      const maxHByViewport = Math.floor((H * (topGridRows === 2 ? 0.34 : 0.21) - topGridRows * rowMeta) / topGridRows);
      filmHeight = Math.max(68, Math.min(maxHByAspect, maxHByViewport, 186));
      topGridRowH = filmHeight + rowMeta;
      ringTop = 6 + topGridRows * topGridRowH + (isWash ? 10 : 14);
    } else {
      // Landscape phone / compact wide: symmetrical left & right rails (You bottom-left)
      const allIds = [...opponents.map((s) => s.id), me];
      const half = Math.ceil(allIds.length / 2);
      wingLeft = allIds.slice(0, half);
      wingRight = allIds.slice(half);
      const maxWingRows = Math.max(wingLeft.length, wingRight.length, 1);
      const availRowH = Math.floor((H - 12 - (maxWingRows - 1) * 6) / maxWingRows) - 10;
      filmHeight = Math.max(46, Math.min(92, availRowH));
      filmWidth = Math.max(72, Math.min(132, Math.round(filmHeight * 1.42), Math.floor(W * 0.16)));
      centerLaneW = Math.max(260, W - 2 * (filmWidth + 16));
      ringTop = 10;
    }

    const controls = isPlay ? (short ? 52 : 60) : 0;
    const foot = isWash ? (short ? 54 : 76) : isScore ? 98 : short ? 8 : 12;
    const room = H - ringTop - controls - foot;
    const fan = rollingGreenHandLayout({
      width: stack ? W : Math.min(820, centerLaneW),
      heightLimit: Math.max(short ? 62 : 106, room - (short ? 114 : 120)),
      count: hand.length, hasDraw: isPlay && handById.has(st.drawn_card_id), left, stack, short, inPlay: isPlay,
    });
    const own = fan.w;
    const handTop = H - foot - fan.height;
    const my = handTop + fan.height / 2;
    const ringBottom = handTop - controls;
    shell.actions.classList.toggle('in-play', isPlay);
    shell.actions.style.setProperty('--rg-hand-height', px(foot + fan.height));
    shell.actions.style.setProperty('--rg-choice-height', px(controls));

    cloth.style.setProperty('--rg-film-height', px(filmHeight));
    cloth.style.setProperty('--rg-film-width', px(filmWidth));
    shell.surface.style.setProperty('--rg-center-lane', px(Math.floor(stack ? W : centerLaneW)));

    const pwBase = Math.min(
      stack ? W * 0.08 : W * 0.044,
      short ? H * 0.10 : stack ? H * 0.068 : H * 0.072,
      46,
    );
    const pw = Math.max(22, pwBase);
    const top = ringTop;
    const bottom = Math.max(top + 70, ringBottom);
    const free = Math.max(70, bottom - top);
    const lowRing = short || free < centerLaneW * 0.42;
    const rx = isWash
      ? Math.min(centerLaneW * (wideWings ? 0.36 : stack ? 0.37 : 0.35), free * (lowRing ? 1.05 : 0.62))
      : Math.min(centerLaneW * (wideWings ? 0.34 : stack ? 0.38 : 0.34), free * (lowRing ? 1.45 : 0.82));
    const cw = Math.min(rx * (stack ? 0.20 : 0.16), Math.max(16, free * (short ? 0.125 : 0.115)), isWash ? 60 : (short ? 40 : 50));
    // Outer ring radius is 1.16. Allow for the half-diagonal of a rotating back.
    const ry = Math.min((free * 0.5 - cw * 0.87 - 1) / 1.16, rx * (short ? 0.56 : 0.88));
    const cx = W / 2;
    const cy = top + free * 0.5;
    const mainW = Math.min(rx * 0.52, ry * (short ? 0.90 : 0.78), short ? 54 : 108);
    shell.geo = { cx, cy, rx, ry };

    const usedKeys = new Set();
    const incremental = !skip && !reduced && rgState.lastVersion !== null && rgState.lastVersion !== view.version;

    const setPos = (el, x, y, w, h) => {
      el.style.left = px(x);
      el.style.top = px(y);
      if (w !== undefined) {
        el.style.width = px(w);
        el.style.height = px(h);
      }
    };

    const placeSprite = ({
      key, card, cardId, deckIndex, x, y, w, rotation, z, zone, up,
      enabled = false, caption = '', ownerSeat = null, readable = false,
      ringDefaultTab = false, origin = null, slot = null,
    }) => {
      usedKeys.add(key);
      const info = getOrCreateSprite(key, deckIndex);
      const el = info.el;
      const isNew = info.zone === null;
      const isRing = zone === 'ring';
      const selected = (zone === 'ring' || zone === 'top')
        ? (rgState.targetId === cardId)
        : (zone === 'mine' && rgState.pick.includes(cardId));
      const moving = Boolean(info.zone && zone !== info.zone);
      const quick = Boolean(info.zone === zone && !moving);

      if (info.deckIndex !== deckIndex) {
        info.deckIndex = deckIndex;
        el.firstChild.firstChild.style.backgroundImage = deckBackUrl(deckIndex);
      }
      if (up && card) {
        const print = slot ? { left, scale: indexScale, inset: slot.inset } : null;
        const fInfo = cardFaceInfo(card, highContrast, print);
        if (info.faceKey !== fInfo.key) {
          info.faceKey = fInfo.key;
          const paper = el.firstChild.lastChild;
          if (print?.inset) {
            const full = cardFaceInfo(card, highContrast, { ...print, inset: null });
            paper.style.backgroundImage = full.cssUrl;
            paper.style.setProperty('--rg-corner', fInfo.cssUrl);
          } else {
            paper.style.backgroundImage = fInfo.cssUrl;
            paper.style.removeProperty('--rg-corner');
          }
          paper.classList.toggle('tucked', !!print?.inset);
        }
      }

      if (moving && info.zone === 'ring') info.rotation = normalizeAngle(info.rotation);
      info.rotation = isNew ? rotation : info.rotation + normalizeAngle(rotation - info.rotation);

      const finalTransform = `translate3d(${px(x)},${px(y)},0) translate(-50%,-50%) rotate(${info.rotation}rad)`;
      const ms = skip || reduced || isNew ? 0 : (quick ? (isRing ? 115 : 215) : 475);

      info.cardId = cardId;
      info.ownerSeat = ownerSeat;
      info.readable = readable;
      info.zone = zone;
      info.up = up;
      info.z = z;

      el.dataset.zone = zone;
      if (slot) el.style.setProperty('--rg-lift', px(slot.lift));
      if (readable) el.dataset.readable = 'true';
      else delete el.dataset.readable;

      const interactive = readable || enabled;
      if (el.disabled === interactive) el.disabled = !interactive;

      if (readable) {
        el.tabIndex = 0;
        el.removeAttribute('aria-hidden');
        el.removeAttribute('aria-pressed');
        el.setAttribute('aria-label', `${card ? cardSpokenName(card) : 'Card'}. View group`);
      } else if (enabled) {
        el.tabIndex = isRing && !ringDefaultTab ? -1 : 0;
        el.removeAttribute('aria-hidden');
        el.setAttribute('aria-pressed', String(selected));
        el.setAttribute('aria-label', caption || (card ? cardSpokenName(card) : 'Card'));
      } else {
        el.setAttribute('aria-hidden', 'true');
        el.removeAttribute('aria-label');
        el.removeAttribute('aria-pressed');
      }

      clearTimeout(info.lowerTimer);

      if (isNew && incremental && origin) {
        el.style.transition = 'none';
        el.firstChild.style.transition = 'none';
        el.classList.toggle('face', false);
        el.style.width = px(origin.w || w);
        el.style.height = px((origin.w || w) * 1.4);
        el.style.transform = `translate3d(${px(origin.x)},${px(origin.y)},0) translate(-50%,-50%) rotate(0rad)`;
        el.style.zIndex = '1800';
        info.pendingSpawn = { finalTransform, w, up, z };
        shell.pendingSpawnSet.add(info);
      } else if (info.pendingSpawn && !skip && !reduced) {
        info.pendingSpawn = { finalTransform, w, up, z };
        shell.pendingSpawnSet.add(info);
      } else {
        info.pendingSpawn = null;
        shell.pendingSpawnSet.delete(info);
        el.style.transition = ms
          ? `transform ${ms}ms cubic-bezier(.2,.68,.22,1), width ${ms}ms, height ${ms}ms`
          : 'none';
        if (!ms) el.firstChild.style.transition = 'none';
        else el.firstChild.style.removeProperty('transition');
        el.classList.toggle('face', up);
        el.style.width = px(w);
        el.style.height = px(w * 1.4);
        el.style.transform = finalTransform;
        el.style.zIndex = String(moving && ms ? 1800 : z);
        if (moving && ms) {
          info.lowerTimer = setTimeout(() => { el.style.zIndex = String(info.z); }, ms);
        }
      }
    };

    const placeRow = (items, x, y, w, span, step, zBase, zone, up, {
      enabled = false, tilt = 0.04, ownerSeat = null, readable = false, origin = null,
    } = {}) => {
      if (!items.length) return;
      const delta = Math.min(w * step, (span - w) / Math.max(items.length - 1, 1));
      items.forEach((item, idx) => {
        const l = centered(idx, items.length);
        const ratio = l / Math.max(1, (items.length - 1) * 0.5);
        const bowed = Math.abs(ratio) * w * tilt;
        placeSprite({
          key: item.key,
          card: item.card || null,
          cardId: item.cardId,
          deckIndex: item.deckIndex,
          x: x + l * delta,
          y: y + bowed,
          w,
          rotation: tilt * ratio,
          z: zBase + idx,
          zone,
          up,
          enabled,
          ownerSeat,
          readable,
          origin,
        });
      });
    };

    const placeMeldsForSeat = (seatId, x, y, space, h, maxW, maxRows = 2, origin = null) => {
      const seatMelds = melds.filter((m) => m.owner_seat === seatId);
      if (!seatMelds.length) return;
      const lines = seatMelds.map((m) => [m]);
      while (lines.length > maxRows) {
        const last = lines.pop();
        lines[lines.length - 1].push(...last);
      }
      const lineUnits = (arr) => arr.reduce((s, m) => s + 1 + ((m.cards?.length || 1) - 1) * 0.355, 0) + 0.12 * (arr.length - 1);
      const maxUnits = Math.max(...lines.map(lineUnits), 1);
      const w = Math.min(maxW, space / maxUnits, h / (1.56 * lines.length - 0.16));
      if (w <= 4) return;
      lines.forEach((items, rIdx) => {
        let start = x - (w * lineUnits(items)) / 2;
        for (const meld of items) {
          const cards = meld.cards || [];
          const size = w * (1 + (cards.length - 1) * 0.355);
          placeRow(
            cards.map((c) => ({ key: `c:${c.id}`, card: c, cardId: c.id, deckIndex: c.deck_index })),
            start + size / 2,
            y + w * 1.56 * centered(rIdx, lines.length),
            w,
            size,
            0.355,
            600 + 17 * rIdx,
            'laid',
            true,
            { tilt: 0.02, ownerSeat: seatId, readable: true, origin },
          );
          start += size + 0.12 * w;
        }
      });
    };

    // Position felt disc & wash sweep hit target
    setPos(disc, cx, cy, rx * 2, ry * 2);
    sweep.hidden = !(isWash && legal.push_wash);
    setPos(sweep, cx - rx * 1.34, cy - ry * 1.35, rx * 2.68, ry * 2.7);

    // 1. Open ring cards
    const canDrawRing = Boolean(isMyTurn && !isLocked() && legal.draw_from_circle);
    const defaultRingTabId = circle.some((c) => c.id === rgState.targetId)
      ? rgState.targetId
      : (circle.length ? circle[circle.length - 1].id : null);
    circle.forEach((c, idx) => {
      const visAngle = c.ring_angle + angleOffset;
      const lifted = canDrawRing && rgState.targetId === c.id;
      const x = cx + Math.cos(visAngle) * rx * c.ring_radius;
      const y = cy + Math.sin(visAngle) * ry * c.ring_radius;
      const loc = Math.round((visAngle + Math.PI / 2) * 6 / Math.PI);
      const clock = (((loc % 12) + 12) % 12) || 12;
      placeSprite({
        key: `c:${c.id}`,
        card: null,
        cardId: c.id,
        deckIndex: c.deck_index,
        x,
        y,
        w: cw * (lifted ? 1.55 : 1),
        rotation: c.tilt + angleOffset,
        z: lifted ? 435 : idx + 5,
        zone: 'ring',
        up: false,
        enabled: canDrawRing,
        caption: `Face down, ${clock} o’clock. Arrow keys move around the ring.`,
        ringDefaultTab: c.id === defaultRingTabId,
      });
    });

    // 2. Uniform Seat Video Pods & Peer Card Fans (supports 2..8 players cleanly!)
    const seatAnchors = new Map();
    const seatStatusText = (sid) => {
      if (isScore) {
        const pts = st.last_round_summary?.round_scores?.[sid];
        if (pts == null) return '';
        if (pts === 0 && st.knocker === sid) return 'Knocked · 0';
        return pointsText(pts);
      }
      const p = playerMap.get(sid);
      if (p?.knocked || st.knocker === sid) return 'Knocked';
      if (sid === me && isLastTurn && st.turn_seat === me) return 'Last turn';
      if (isWash && sid === me) return '';
      if (p?.is_dealer || st.dealer_seat === sid) return 'Dealer';
      if (p?.done_last_turn || (st.passed_seats || []).includes(sid)) return 'Done';
      return '';
    };

    const placeSeatVisual = (sid, posKind, x, y, cardAnchorX, cardAnchorY, cardSpan) => {
      const entry = seatEls.get(sid);
      if (!entry) return;
      const isLocal = sid === me;
      const p = playerMap.get(sid);
      const displayName = cleanSeatLabel(seats, sid, me);
      const status = seatStatusText(sid);
      entry.sub.textContent = status;
      const roundPts = isScore ? (st.last_round_summary?.round_scores?.[sid] ?? null) : null;
      entry.el.classList.toggle('is-knocked', isScore ? (roundPts === 0) : (st.knocker === sid));
      entry.el.classList.toggle('is-penalty', Boolean(isScore && roundPts != null && roundPts > 0));
      entry.el.classList.toggle('is-active', isPlay && !view.finished && st.turn_seat === sid);
      entry.el.classList.toggle('is-stacked', true);
      entry.el.classList.toggle('is-side', posKind === 'left' || posKind === 'right');
      entry.el.style.setProperty('--rg-seat-width', px(filmWidth));
      patchSeatPod(entry.pod, {
        name: displayName,
        isSelf: isLocal,
        isOnline: isLocal ? true : onlineSet.has(sid),
        mediaState: video?.getSeatMediaState?.(sid) ?? null,
      });
      setPos(entry.el, x, y);

      if (isLocal) {
        seatAnchors.set(sid, { x: cx, y: my, w: own });
        const myMeldsNow = melds.filter((m) => m.owner_seat === me);
        entry.el.setAttribute(
          'aria-label',
          [
            displayName,
            status,
            hand.map(cardSpokenName).join(', '),
            myMeldsNow.map((m) => `Down, ${(m.cards || []).map(cardSpokenName).join(', ')}`).join('. '),
          ].filter(Boolean).join('. '),
        );
        return;
      }

      const peerMelds = melds.filter((m) => m.owner_seat === sid);
      const revealed = isScore && Array.isArray(st.revealed_hands?.[sid]);
      const handItems = revealed
        ? orderRollingGreenHand(st.revealed_hands[sid], 'bySuit').map(({ card }) => ({
            key: `c:${card.id}`,
            card,
            cardId: card.id,
            deckIndex: card.deck_index,
          }))
        : (p?.hand_backs || []).map((deckIdx, i) => ({
            key: `p:${sid}:${i}`,
            card: null,
            cardId: null,
            deckIndex: deckIdx,
          }));

      seatAnchors.set(sid, { x: cardAnchorX, y: cardAnchorY, w: pw });

      // Keep compact opponent backs/melds neatly tucked beside wing videos or revealed cleanly at round summary
      if (revealed || peerMelds.length > 0 || (wideWings && handItems.length > 0)) {
        const peerW = Math.min(pw, revealed ? 42 : 34);
        const limit = Math.max(peerW * 1.4, cardSpan);
        const both = handItems.length > 0 && peerMelds.length > 0;
        const privSpace = both ? 0.44 : 1;
        const backW = Math.min(
          peerW,
          (limit * privSpace) / (1 + Math.max(0, handItems.length - 1) * (revealed ? 0.34 : 0.16)),
        );
        // Keep the far end of a long fan clear of the next player's packet.
        if (wideWings && hand.length && isPlay) {
          const allowance = backW * (peerMelds.length ? 2.2 : 0.8) + 8;
          cardAnchorY = Math.min(cardAnchorY, handTop - allowance);
          seatAnchors.set(sid, { x: cardAnchorX, y: cardAnchorY, w: backW });
        }
        placeRow(
          handItems,
          cardAnchorX,
          cardAnchorY,
          backW,
          Math.max(backW, limit * privSpace),
          revealed ? 0.36 : 0.17,
          740,
          `peer:${sid}`,
          revealed,
          { ownerSeat: sid, readable: revealed },
        );
        if (peerMelds.length) {
          placeMeldsForSeat(
            sid,
            cardAnchorX,
            cardAnchorY + (handItems.length ? backW * 1.42 : 0),
            limit,
            peerW * 1.4,
            peerW,
            1,
            { x: cardAnchorX, y: cardAnchorY, w: backW },
          );
        }
      }

      const desc = `${handItems.length} ${handItems.length === 1 ? 'card' : 'cards'}`
        + (revealed ? ` ${handItems.map((h) => cardSpokenName(h.card)).join(', ')}` : '');
      entry.el.setAttribute(
        'aria-label',
        [displayName, status, desc, peerMelds.map((m) => (m.cards || []).map(cardSpokenName).join(', ')).join('. ')]
          .filter(Boolean)
          .join('. '),
      );
    };

    if (wideWings || !stack) {
      const marginX = wideWings ? 14 : 8;
      const leftX = marginX + filmWidth / 2;
      const rightX = W - marginX - filmWidth / 2;
      const wingPadTop = wideWings ? 14 : 6;
      const wingPadBot = wideWings ? 22 : 8;
      const placeWing = (ids, side) => {
        const n = ids.length;
        if (!n) return;
        const usableH = H - wingPadTop - wingPadBot - filmHeight - 16;
        const slotY = (idx) => (n === 1
          ? (H - filmHeight) / 2
          : wingPadTop + (usableH * idx) / (n - 1));
        ids.forEach((sid, idx) => {
          const y = slotY(idx);
          const x = side === 'left' ? leftX : rightX;
          const cardX = side === 'left'
            ? x + filmWidth / 2 + pw * 0.95
            : x - filmWidth / 2 - pw * 0.95;
          placeSeatVisual(sid, side, x, y, cardX, y + filmHeight * 0.5, Math.max(52, pw * 2.1));
        });
      };
      placeWing(wingLeft, 'left');
      placeWing(wingRight, 'right');
      if (topSeats.length) {
        const topGap = 24;
        const totalTopW = topSeats.length * filmWidth + (topSeats.length - 1) * topGap;
        const startX = cx - totalTopW / 2 + filmWidth / 2;
        topSeats.forEach((sid, idx) => {
          const x = startX + idx * (filmWidth + topGap);
          // Tuck top-row mini card backs strictly beside each video frame (never below into the ring!)
          const placeOnLeft = topSeats.length >= 2 && idx === 0;
          const cardX = placeOnLeft
            ? x - filmWidth / 2 - pw * 0.92
            : x + filmWidth / 2 + pw * 0.92;
          placeSeatVisual(sid, 'top-multi', x, 8, cardX, 8 + filmHeight * 0.5, Math.max(48, pw * 1.9));
        });
      }
    } else {
      const allIds = [...opponents.map((s) => s.id), me];
      const totalW = topGridCols * filmWidth + (topGridCols - 1) * topGridGapX;
      const startX = (W - totalW) / 2 + filmWidth / 2;
      allIds.forEach((sid, idx) => {
        const col = idx % topGridCols;
        const row = Math.floor(idx / topGridCols);
        const x = startX + col * (filmWidth + topGridGapX);
        const y = 6 + row * topGridRowH;
        placeSeatVisual(sid, 'top-multi', x, y, x, y + filmHeight + 24, filmWidth * 0.9);
      });
    }

    // 3. Middle discard pile & your laid-down groups inside the ring
    const myMelds = melds.filter((m) => m.owner_seat === me);
    const hasMyMelds = myMelds.length > 0;
    const discX = cx - (hasMyMelds ? rx * 0.38 : 0);
    const discW = Math.min(mainW, hasMyMelds ? rx * 0.362 : 999);
    const canDrawDiscard = Boolean(isMyTurn && !isLocked() && legal.draw_from_discard);
    const discardOrigin = st.last_action?.kind === 'discard' && st.last_action.seat_id !== me
      ? seatAnchors.get(st.last_action.seat_id) || null
      : null;

    discardPreview.forEach((c, idx) => {
      const isTop = discardTop && c.id === discardTop.id;
      const lifted = Boolean(isTop && canDrawDiscard && rgState.targetId === c.id);
      placeSprite({
        key: `c:${c.id}`,
        card: c,
        cardId: c.id,
        deckIndex: c.deck_index,
        x: discX,
        y: cy - (lifted ? discW * 0.08 : 0),
        w: discW,
        rotation: isTop ? -0.053 : Math.sin(idx * 1.7) * 0.11,
        z: 440 + idx,
        zone: isTop ? 'top' : 'under',
        up: true,
        enabled: Boolean(isTop && canDrawDiscard),
        caption: `Take ${cardSpokenName(c)} from the middle`,
        origin: isTop ? discardOrigin : null,
      });
    });

    if (!isWash && !discardTop) {
      empty.hidden = false;
      setPos(empty, discX, cy, discW, discW * 1.4);
    } else {
      empty.hidden = true;
    }

    placeMeldsForSeat(me, cx + rx * 0.31, cy, rx * 0.764, ry * 1.21, discW * 0.79, 2);

    // Brushed-brass Wild-Rank Medallion coin: centered during wash, or docked in unobstructed ring hollow during play
    let showCenterCoin = false;
    let coinX = cx;
    let coinY = cy;
    let coinSize = 0;
    if (isWash) {
      const innerMin = Math.min(rx, ry) - cw * 0.85;
      if (innerMin >= 36) {
        coinSize = clamp(innerMin * 1.04, 62, 102);
        showCenterCoin = true;
      }
    } else if (!view.finished) {
      const discH = discW * 1.4;
      const topInnerEdge = cy - ry + cw * 0.88;
      const middleTopEdge = cy - discH * 0.54;
      const topGap = middleTopEdge - topInnerEdge - 8;
      const rightInnerEdge = cx + rx - cw * 0.88;
      const discRightEdge = discX + discW * 0.54;
      const rightGap = !hasMyMelds ? (rightInnerEdge - discRightEdge - 10) : 0;

      if (topGap >= 50) {
        coinSize = clamp(topGap * 0.86, 48, 66);
        coinX = cx;
        coinY = (topInnerEdge + middleTopEdge) * 0.5;
        showCenterCoin = true;
      } else if (rightGap >= 52) {
        coinSize = clamp(rightGap * 0.82, 48, 64);
        coinX = (discRightEdge + rightInnerEdge) * 0.5;
        coinY = cy;
        showCenterCoin = true;
      }
    }
    shell.wildCoin.hidden = !showCenterCoin;
    shell.roundBtn.classList.toggle('is-coin-prominent', !showCenterCoin);
    if (showCenterCoin) {
      shell.wildCoin.classList.toggle('is-compact', coinSize < 68);
      shell.wildCoin.style.setProperty('--rg-coin-size', px(coinSize));
      setPos(shell.wildCoin, coinX, coinY, coinSize, coinSize);
    }

    // 4. Your hand at the bottom center (clear of wings & lowered ring)

    if (hand.length) {
      const handEnabled = Boolean(isMyTurn && !isLocked() && (legal.lay_down || legal.discard));
      hand.forEach((c, idx) => {
        const slot = fan.slots[idx];
        placeSprite({
          key: `c:${c.id}`,
          card: c,
          cardId: c.id,
          deckIndex: c.deck_index,
          x: cx + slot.x,
          y: handTop + slot.y - (rgState.pick.includes(c.id) ? slot.lift : 0),
          w: own,
          rotation: slot.rotation,
          z: 810 + idx,
          zone: 'mine',
          up: true,
          enabled: handEnabled,
          caption: cardSpokenName(c) + (st.drawn_card_id === c.id ? ', just drawn' : ''),
          ownerSeat: me,
          readable: isScore,
          slot,
        });
      });
    }

    // Prune cards no longer present on the felt
    for (const [k, info] of [...shell.sprites.entries()]) {
      if (!usedKeys.has(k)) {
        clearTimeout(info.lowerTimer);
        info.pendingSpawn = null;
        shell.pendingSpawnSet.delete(info);
        info.el.remove();
        shell.sprites.delete(k);
      }
    }

    // Trigger smooth flight for all queued newly-appeared opponent melds/discards without dropping prior spawns
    if (shell.pendingSpawnSet.size) {
      if (shell.pendingSpawnRaf != null) cancelAnimationFrame(shell.pendingSpawnRaf);
      void cloth.offsetWidth;
      shell.pendingSpawnRaf = requestAnimationFrame(() => {
        shell.pendingSpawnRaf = null;
        const batch = [...shell.pendingSpawnSet];
        shell.pendingSpawnSet.clear();
        for (const info of batch) {
          const target = info.pendingSpawn;
          info.pendingSpawn = null;
          if (!target || !info.el.isConnected) continue;
          const { finalTransform, w, up, z } = target;
          info.el.style.transition = 'transform 440ms cubic-bezier(.2,.68,.22,1), width 440ms, height 440ms';
          info.el.firstChild.style.removeProperty('transition');
          info.el.classList.toggle('face', up);
          info.el.style.width = px(w);
          info.el.style.height = px(w * 1.4);
          info.el.style.transform = finalTransform;
          clearTimeout(info.lowerTimer);
          info.lowerTimer = setTimeout(() => { info.el.style.zIndex = String(z); }, 440);
        }
      });
    }

    // 5. Traveling gold triangle beacon beside active seat's name
    const activeSeat = isPlay && !view.finished ? st.turn_seat : null;
    const activeEntry = activeSeat ? seatEls.get(activeSeat) : null;
    pointer.hidden = !activeEntry;
    if (activeEntry) {
      const b = activeEntry.pod.getBoundingClientRect();
      const base = cloth.getBoundingClientRect();
      if (b.width > 0 && base.width > 0) {
        setPos(pointer, b.left - base.left + 5, b.top - base.top + b.height / 2);
      }
    }

    syncControls();
  }

  syncMenuActions();

  rgState.latest = {
    view,
    ctx,
    legal,
    angleOffset,
    openScore,
    commitAction,
    layout,
    cycleRing,
    touchSprite,
    swipeUpSprite,
  };

  layout(needsShell);

  // Trigger Brand's expanding double gold knock ripple + wood knock tone on fresh knock events
  if (st.last_action?.kind === 'knock' && st.last_action.seq !== rgState.lastKnockSeq) {
    rgState.lastKnockSeq = st.last_action.seq;
    const knockerSeatEl = shell.seatEls.get(st.last_action.seat_id)?.el;
    if (knockerSeatEl) playKnockEffect(shell.cloth, knockerSeatEl);
  }

  rgState.lastVersion = view.version;
}
