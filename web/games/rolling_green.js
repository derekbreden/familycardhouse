import { confirmChoice, bindDialogBackdrop, blurPointerFocus } from '../settings.js';
import { applyPlayerNameSizing } from '../player-name.js';
import { nertsBack, face } from './pitch-deck.js';
import { cardParts, orderRollingGreenHand } from './cards.js';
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

function cardFaceInfo(card, highContrast = false) {
  const p = cardParts(card);
  const key = `${p.isJoker ? (p.isHighJoker ? 'jh' : 'jl') : `${p.rankKey}_${p.suitKey}`}:${highContrast ? 1 : 0}`;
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
    const rawSvg = face({ face: drawing }, { color })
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
  return p.label + (SUIT_SYM[p.suitKey] || p.suit || '');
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

  const closeBtn = element('button', 'rg-dialog-close', '×');
  closeBtn.type = 'button';
  closeBtn.setAttribute('aria-label', 'Back to table');
  closeBtn.onclick = () => dialog.close();

  const label = cleanSeatLabel(seats, ownerSeatId, me);
  const heading = element('h2', '', ownerSeatId === me && label.toLowerCase() === 'you'
    ? 'Your cards'
    : `${possessive(label)} cards`);
  heading.id = 'rg-group-title';
  heading.tabIndex = -1;
  heading.autofocus = true;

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

  dialog.append(closeBtn, heading, rows);
  bindDialogBackdrop(dialog, { dismissible: true });
  dialog.addEventListener('close', () => {
    dialog.remove();
    blurPointerFocus();
  }, { once: true });
  document.body.append(dialog);
  dialog.showModal();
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
  cloth.append(disc, empty, sweep, pack, pointer);

  const whoSr = element('span', 'rg-sr');
  whoSr.setAttribute('role', 'status');
  whoSr.setAttribute('aria-live', 'polite');
  whoSr.setAttribute('aria-atomic', 'true');

  const actions = element('div', 'rg-actions');
  actions.hidden = true;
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
  actions.append(ctrl);

  surface.append(bar, cloth, whoSr, actions);
  root.replaceChildren(surface);

  const shell = {
    surface,
    bar,
    roundBtn,
    cloth,
    seatEls,
    disc,
    empty,
    sweep,
    pack,
    pointer,
    actions,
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
    destroy() {
      this.observer?.disconnect();
      if (this.keyHandler) document.removeEventListener('keydown', this.keyHandler);
      if (this.pendingSpawnRaf != null) cancelAnimationFrame(this.pendingSpawnRaf);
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
  };
  sweep.onpointercancel = (e) => shell.pushes.delete(e.pointerId);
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
    rgState.shell?.destroy();
    rgState.shell = buildShell(root, orderedSeats, me, rgState);
    rgState.rosterKey = rosterKey;
    rgState.lastKnockSeq = st.last_action?.kind === 'knock' ? st.last_action.seq : null;
    rgState.lastVersion = null;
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

  const cardTokenHtml = (card) => {
    const p = cardParts(card);
    if (p.isJoker) return '<span class="rg-card-token">Joker</span>';
    const sym = SUIT_SYM[p.suitKey] || p.suit || '';
    let cls = 'rg-card-token';
    if (highContrast) {
      if (p.suitKey === 'hearts') cls += ' rg-suit-red';
      else if (p.suitKey === 'diamonds') cls += ' rg-suit-blue';
      else if (p.suitKey === 'clubs') cls += ' rg-suit-green';
    } else if (p.suitKey === 'hearts' || p.suitKey === 'diamonds') {
      cls += ' rg-suit-red';
    }
    return `<span class="${cls}">${escapeHtml(p.label + sym)}</span>`;
  };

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
    el.onpointerdown = (e) => {
      if ((e.button !== 0 && e.pointerType === 'mouse') || el.disabled) return;
      hold = { x: e.clientX, y: e.clientY, id: e.pointerId };
      skipClick = false;
      el.setPointerCapture?.(e.pointerId);
    };
    el.onpointerup = (e) => {
      const q = hold;
      hold = null;
      if (!q || q.id !== e.pointerId) return;
      const dy = q.y - e.clientY;
      const dx = Math.abs(q.x - e.clientX);
      if (dy > 29 && dx < Math.max(75, dy * 1.3)) {
        if (rgState.latest?.swipeUpSprite(info)) {
          skipClick = true;
        }
      }
    };
    el.onpointercancel = () => { hold = null; };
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
    const { prevBtn, primaryBtn, nextBtn, actions, whoSr } = shell;
    prevBtn.hidden = primaryBtn.hidden = nextBtn.hidden = true;
    primaryBtn.disabled = prevBtn.disabled = nextBtn.disabled = false;
    shell.primaryAction = null;

    const setPrimary = (text, fn, disabled = false) => {
      primaryBtn.textContent = text;
      primaryBtn.disabled = disabled;
      shell.primaryAction = disabled ? null : fn;
      primaryBtn.hidden = false;
    };

    const finishActionsVisibility = () => {
      actions.hidden = prevBtn.hidden && primaryBtn.hidden && nextBtn.hidden;
    };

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
        showTableToast(root, `${winners} · ${minTotal} overall`, {
          key: `rg:done:${view.version}`,
          detail: 'Lowest score wins',
          duration: 5000,
        });
        if (ctx.playAgain) {
          setPrimary(ctx.video ? 'Next game' : 'Play again', () => ctx.playAgain());
        }
      } else {
        if (legal.next_wash) {
          const nextName = (ROUND_NAMES[roundRank + 1] || 'next hand').toLowerCase();
          setPrimary(`Gather for ${nextName}`, () => commitAction({ action: 'next_wash' }));
        }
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
        setPrimary(`Take ${cardShortText(discardTop)}`, () => commitAction({ action: 'draw_from_discard' }));
      } else {
        setPrimary('Draw this card', () => commitAction({ action: 'draw_from_circle', card_id: rgState.targetId }));
      }
      finishActionsVisibility();
      return;
    }

    if (rgState.pick.length) {
      const cards = pickedCards();
      if (canLaySelection(cards)) {
        setPrimary(`Lay down ${cards.length}`, () => commitAction({ action: 'lay_down', card_ids: [...rgState.pick] }));
      } else if (legal.discard && cards.length === 1) {
        if (legal.lay_down && hand.length >= 4) {
          showTableToast(root, 'Select more to lay down, or discard', {
            key: `rg:pick-one:${cards[0].id}:${view.version}`,
            duration: 2400,
          });
        }
        setPrimary(`Discard ${cardShortText(cards[0])}`, () => commitAction({ action: 'discard', card_id: cards[0].id }));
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

    // Round context indicator in quiet top strip (tappable to open round/wild details & scores)
    const mult = roundMultiplier(roundRank);
    const titleParts = [roundName];
    if (mult > 1) titleParts.push(`×${mult}`);
    if (isPlay && st.knocker && !isScore) titleParts.push('After a knock');
    const titleText = titleParts.join(' · ');
    shell.roundBtn.textContent = titleText;
    shell.roundBtn.setAttribute(
      'aria-label',
      `${titleText}. ${roundName} and jokers are wild. Open score sheet.`,
    );

    const twoRows = Boolean(stack && W <= 540 && hand.length >= 9);
    const maxHandSpan = stack ? W * 0.925 : W * 0.87;
    let own;
    let my;
    let ny;
    let twoRowMetrics = null;

    if (twoRows) {
      const topCount = Math.floor(hand.length / 2);
      const botCount = hand.length - topCount;
      const rowMax = Math.max(topCount, botCount);
      own = Math.min(
        82,
        H * 0.132,
        maxHandSpan / (1 + 0.56 * Math.max(0, rowMax - 1)),
      );
      own = Math.max(52, own);
      const rowGapY = own * 0.68;
      const botY = H - own * 0.72 - 12;
      const topY = botY - rowGapY;
      my = botY;
      ny = topY - own * 0.78 - 36;
      twoRowMetrics = { topCount, botCount, topY, botY };
    } else {
      const nForScale = Math.max(hand.length, roundRank + 1, 4);
      const maxCardW = short ? 60 : (stack && W <= 440 ? 108 : 129);
      own = Math.min(
        maxCardW,
        H * (short ? 0.184 : stack ? 0.191 : 0.178),
        maxHandSpan / Math.min(5.2, 1.14 + (nForScale - 1) * 0.50),
      );
      own = Math.min(own, maxHandSpan / (1 + 0.343 * (nForScale - 1)));
      my = H - own * 0.744 - (short ? 8 : 14);
      ny = (isScore || isPlay) && !hand.length
        ? H - (short ? 46 : 74)
        : H - own * 1.48 - (short ? 36 : stack ? 54 : 62);
    }

    const oppCount = opponents.length;
    const manyStack = stack && oppCount >= 5;
    const pwBase = Math.min(
      stack ? W * (manyStack ? 0.082 : 0.103) : W * 0.055,
      short ? H * 0.11 : stack ? H * 0.086 : H * 0.095,
      62,
    );
    const pw = Math.max(26, pwBase);
    const hasSideSeats = !stack && oppCount >= 3;
    const multiTopWide = !stack && (oppCount === 2 || oppCount >= 4);
    const splitPeers = stack && oppCount > 4 && W / oppCount < 84;
    const filmHeight = short || splitPeers ? 48 : Math.round(clamp(H * .078, 48, 72));
    const filmWidth = Math.round(filmHeight * 1.6);
    cloth.style.setProperty('--rg-film-height', px(filmHeight));
    cloth.style.setProperty('--rg-film-width', px(filmWidth));
    const peerRow = filmHeight + (isWash ? 28 : 33 + pw * 1.45);
    const top = short
      ? Math.max(filmHeight + (multiTopWide ? 21 : 6), pw * 1.62)
      : stack || multiTopWide
        ? peerRow * (splitPeers ? 2 : 1)
        : Math.max(filmHeight + 12, pw * 1.86);
    if (isWash || !hand.length) ny = H - (short ? 58 : 80) - filmHeight / 2;
    const bottom = ny - filmHeight / 2 - 7;
    const free = Math.max(55, bottom - top);
    const lowRing = short || (splitPeers && free < W * .5);
    const rx = isWash
      ? Math.min(W * (stack ? 0.363 : short ? 0.35 : (hasSideSeats ? 0.292 : 0.344)), free * (short ? 1.2 : 0.58))
      : Math.min(W * (stack ? 0.379 : short ? 0.33 : (hasSideSeats ? 0.282 : 0.35)), free * (lowRing ? 1.9 : 0.84));
    const ry = Math.min(free * (lowRing ? 0.32 : 0.373), rx * (short ? 0.56 : 1.27));
    const cw = Math.min(rx * (stack ? 0.199 : short ? 0.145 : 0.156), ry * (lowRing ? 0.38 : 0.24), isWash ? 67 : (short ? 42 : 54));
    const cx = W / 2;
    const cy = top + free * 0.5;
    const mainW = Math.min(rx * 0.524, ry * (short ? 0.92 : 0.751), short ? 54 : 112);

    shell.geo = { W, H, short, stack, cx, cy, rx, ry, cw, own, my, ny, pw, top, mainW };

    const usedKeys = new Set();
    const newlySpawned = [];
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
      ringDefaultTab = false, origin = null,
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
        const fInfo = cardFaceInfo(card, highContrast);
        if (info.faceKey !== fInfo.key) {
          info.faceKey = fInfo.key;
          el.firstChild.lastChild.style.backgroundImage = fInfo.cssUrl;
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
        newlySpawned.push({ info, finalTransform, w, up, z });
      } else {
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

    // 2. Opponents around the ring (supports 2..8 players cleanly!)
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

    const renderPeer = (seat, posKind, x, span, topSlotCount, row = 0) => {
      const sid = seat.id;
      const entry = seatEls.get(sid);
      if (!entry) return;
      const p = playerMap.get(sid);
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

      const displayName = cleanSeatLabel(seats, sid, me);
      const status = seatStatusText(sid);
      entry.sub.textContent = status;
      const roundPts = isScore ? (st.last_round_summary?.round_scores?.[sid] ?? null) : null;
      entry.el.classList.toggle('is-knocked', isScore ? (roundPts === 0) : (st.knocker === sid));
      entry.el.classList.toggle('is-penalty', Boolean(isScore && roundPts != null && roundPts > 0));
      entry.el.classList.toggle('is-active', isPlay && !view.finished && st.turn_seat === sid);
      const aboveCards = stack || (posKind === 'top-multi' && !short);
      const besideCards = short && posKind === 'top-multi';
      entry.el.classList.toggle('is-stacked', aboveCards);
      entry.el.classList.toggle('is-side', besideCards || posKind === 'left' || posKind === 'right');
      const cameraWidth = Math.min(filmWidth, Math.max(64, span - (besideCards ? 41 : 16)));
      entry.el.style.setProperty('--rg-seat-width', px(cameraWidth));
      patchSeatPod(entry.pod, {
        name: displayName,
        isSelf: false,
        isOnline: onlineSet.has(sid),
        mediaState: video?.getSeatMediaState?.(sid) ?? null,
      });

      const over = stack || posKind === 'top' || posKind === 'top-multi';
      const labelLeftOfCards = over && !aboveCards && (handItems.length > 0 || peerMelds.length > 0);
      const sideGap = Math.max(pw * (short ? 1.38 : 1.72), pw * .72 + filmHeight / 2 + 16);
      const sideY = short && multiTopWide ? Math.max(cy, top + filmHeight / 2 + 12 + sideGap) : cy;
      const labelY = aboveCards
        ? 7 + peerRow * row
        : over
          ? top * 0.48
          : sideY - sideGap;
      const cardsY = aboveCards
        ? labelY + filmHeight + (status ? 21 : 8) + .7 * pw
        : over
          ? top * 0.48
          : sideY;

      const both = over && handItems.length > 0 && peerMelds.length > 0;
      const privSpace = both ? 0.39 : 1;
      const groupSpace = both ? 0.57 : 1;
      const gap = short ? 6 : 32;
      const seatWidth = entry.el.offsetWidth || cameraWidth;
      const limit = labelLeftOfCards
        ? Math.min(
            Math.max(14, span - seatWidth - gap),
            Math.max(
              pw * 2.1,
              peerMelds.length
                ? pw * (handItems.length ? 6.5 : 4.2)
                : pw * (1 + 0.19 * Math.max(0, handItems.length - 1)),
            ),
          )
        : span;

      const cardsX = labelLeftOfCards ? x + (seatWidth + gap) / 2 : x;
      const rawLabelX = labelLeftOfCards ? x - (limit + gap) / 2 : x;
      const clampedLabelX = clamp(rawLabelX, seatWidth / 2 + (stack ? 16 : 24), W - seatWidth / 2 - 4);
      setPos(entry.el, clampedLabelX, labelY);
      seatAnchors.set(sid, { x: cardsX, y: cardsY, w: pw });

      const peerW = topSlotCount >= 5 ? pw * 0.85 : pw;
      const backW = Math.min(
        peerW,
        (limit * privSpace) / (1 + Math.max(0, handItems.length - 1) * (revealed ? 0.34 : 0.148)),
      );
      placeRow(
        handItems,
        cardsX - (limit * (1 - privSpace)) / 2,
        cardsY,
        backW,
        Math.max(backW, limit * privSpace),
        revealed ? 0.39 : 0.19,
        740,
        `peer:${sid}`,
        revealed,
        { ownerSeat: sid, readable: revealed },
      );

      if (over) {
        placeMeldsForSeat(
          sid,
          cardsX + (limit * (1 - groupSpace)) / 2,
          cardsY,
          limit * groupSpace,
          peerW * 1.4,
          peerW,
          1,
          { x: cardsX, y: cardsY, w: backW },
        );
      } else {
        const topY = labelY + (short ? 18 : 34) + (handItems.length ? pw * 1.97 : 0);
        const room = Math.max(pw * 1.2, Math.min(ny - (short ? 0 : 14) - topY, pw * 4.4));
        placeMeldsForSeat(
          sid,
          x,
          topY + room / 2,
          span,
          room,
          pw * 1.3,
          2,
          { x: cardsX, y: cardsY, w: backW },
        );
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

    if (stack) {
      const splitAt = Math.floor(oppCount / 2);
      const rows = splitPeers ? [opponents.slice(0, splitAt), opponents.slice(splitAt)] : [opponents];
      rows.forEach((seats, row) => {
        const span = W / seats.length;
        seats.forEach((seat, i) => renderPeer(seat, 'top-multi', span * (i + .5) + 5, span, seats.length, row));
      });
    } else if (opponents.length === 1) {
      renderPeer(opponents[0], 'top', cx, W * 0.54, 1);
    } else if (opponents.length === 2) {
      renderPeer(opponents[0], 'top-multi', W * 0.28, W * 0.40, 2);
      renderPeer(opponents[1], 'top-multi', W * 0.72, W * 0.40, 2);
    } else if (opponents.length === 3) {
      const leftX = cx - (W * 0.25 + 0.5 * rx * 1.28);
      const rightX = cx + (W * 0.25 + 0.5 * rx * 1.28);
      const sideSpan = Math.max(pw * 1.5, 2 * Math.min(leftX, W - rightX) - 12);
      renderPeer(opponents[0], 'left', leftX, sideSpan, 1);
      renderPeer(opponents[1], 'top', cx, W * 0.46, 1);
      renderPeer(opponents[2], 'right', rightX, sideSpan, 1);
    } else {
      // 5..8 players wide: first on left, last on right, middle seats evenly along top
      const leftX = cx - (W * 0.25 + 0.5 * rx * 1.28);
      const rightX = cx + (W * 0.25 + 0.5 * rx * 1.28);
      const sideSpan = Math.max(pw * 1.5, 2 * Math.min(leftX, W - rightX) - 12);
      renderPeer(opponents[0], 'left', leftX, sideSpan, 1);
      const midOpps = opponents.slice(1, opponents.length - 1);
      const k = midOpps.length;
      const topSpan = short ? (W - 48) / k : W * .72 / k;
      midOpps.forEach((seat, idx) => {
        const x = short ? 24 + (idx + .5) * topSpan : W * (.18 + .64 * idx / (k - 1));
        renderPeer(seat, 'top-multi', x, topSpan - (short ? 16 : 0), k);
      });
      renderPeer(opponents[opponents.length - 1], 'right', rightX, sideSpan, 1);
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

    // 4. Your chair label & hand at the bottom
    const myEntry = seatEls.get(me);
    if (myEntry) {
      const myName = cleanSeatLabel(seats, me, me);
      const myStatus = seatStatusText(me);
      myEntry.sub.textContent = myStatus;
      const myRoundPts = isScore ? (st.last_round_summary?.round_scores?.[me] ?? null) : null;
      myEntry.el.classList.toggle('is-knocked', isScore ? (myRoundPts === 0) : (st.knocker === me));
      myEntry.el.classList.toggle('is-penalty', Boolean(isScore && myRoundPts != null && myRoundPts > 0));
      myEntry.el.classList.toggle('is-active', isPlay && !view.finished && st.turn_seat === me);
      patchSeatPod(myEntry.pod, {
        name: myName,
        isSelf: true,
        isOnline: onlineSet.has(me),
        mediaState: video?.getSeatMediaState?.(me) ?? null,
      });
      setPos(myEntry.el, cx, ny);
      myEntry.el.setAttribute(
        'aria-label',
        [
          myName,
          myStatus,
          hand.map(cardSpokenName).join(', '),
          myMelds.map((m) => `Down, ${(m.cards || []).map(cardSpokenName).join(', ')}`).join('. '),
        ].filter(Boolean).join('. '),
      );
    }

    if (hand.length) {
      const handEnabled = Boolean(isMyTurn && !isLocked() && (legal.lay_down || legal.discard));
      if (twoRowMetrics) {
        const { topCount, topY, botY } = twoRowMetrics;
        const rows = [
          { cards: hand.slice(0, topCount), y: topY, zBase: 800 },
          { cards: hand.slice(topCount), y: botY, zBase: 830 },
        ];
        const rowSpan = W * 0.92;
        for (const row of rows) {
          const n = row.cards.length;
          if (!n) continue;
          const step = Math.min(1.04, (rowSpan / own - 1) / Math.max(n - 1, 1));
          const hasDrawnInRow = st.drawn_card_id != null && row.cards.some((c) => c.id === st.drawn_card_id);
          const shift = hasDrawnInRow && n > 1
            ? Math.min(own * 0.14, Math.max(0, rowSpan - own * (1 + step * (n - 1))))
            : 0;
          row.cards.forEach((c, idx) => {
            const r = centered(idx, n);
            const k = r / Math.max(1, n / 2);
            const isDrawnCard = st.drawn_card_id === c.id;
            const xx = cx + r * step * own + (isDrawnCard ? shift / 2 : -shift / 2);
            const picked = rgState.pick.includes(c.id);
            const yy = row.y + k * k * own * 0.045 - (picked ? Math.min(18, own * 0.22) : 0);
            placeSprite({
              key: `c:${c.id}`,
              card: c,
              cardId: c.id,
              deckIndex: c.deck_index,
              x: xx,
              y: yy,
              w: own,
              rotation: k * 0.052,
              z: row.zBase + idx,
              zone: 'mine',
              up: true,
              enabled: handEnabled,
              caption: cardSpokenName(c) + (isDrawnCard ? ', just drawn' : ''),
              ownerSeat: me,
              readable: isScore,
            });
          });
        }
      } else {
        const span = Math.min(W * (stack ? 0.924 : 0.85), own * 8.6);
        const step = Math.min(1.055, (span / own - 1) / (hand.length - 1 || 1));
        const hasDrawn = st.drawn_card_id != null && handById.has(st.drawn_card_id);
        const shift = hasDrawn && hand.length > 1
          ? Math.min(own * 0.13, Math.max(0, span - own * (1 + step * (hand.length - 1))))
          : 0;
        hand.forEach((c, idx) => {
          const r = centered(idx, hand.length);
          const k = r / Math.max(1, hand.length / 2);
          const isDrawnCard = st.drawn_card_id === c.id;
          const xx = cx + r * step * own + (isDrawnCard ? shift / 2 : -shift / 2);
          const picked = rgState.pick.includes(c.id);
          const yy = my + k * k * own * 0.07 - (picked ? Math.min(short ? 13 : 24, own * 0.22) : 0);
          placeSprite({
            key: `c:${c.id}`,
            card: c,
            cardId: c.id,
            deckIndex: c.deck_index,
            x: xx,
            y: yy,
            w: own,
            rotation: k * 0.073,
            z: 810 + idx,
            zone: 'mine',
            up: true,
            enabled: handEnabled,
            caption: cardSpokenName(c) + (isDrawnCard ? ', just drawn' : ''),
            ownerSeat: me,
            readable: isScore,
          });
        });
      }

      // Keep your hand cards at the end of pack DOM order so tab order matches visual overlap
      const lastHandEl = shell.sprites.get(`c:${hand[hand.length - 1].id}`)?.el;
      if (lastHandEl && pack.lastElementChild !== lastHandEl) {
        for (const c of hand) {
          const spriteEl = shell.sprites.get(`c:${c.id}`)?.el;
          if (spriteEl) pack.append(spriteEl);
        }
      }
    }

    // Prune cards no longer present on the felt
    for (const [k, info] of [...shell.sprites.entries()]) {
      if (!usedKeys.has(k)) {
        clearTimeout(info.lowerTimer);
        info.el.remove();
        shell.sprites.delete(k);
      }
    }

    // Trigger smooth flight for newly appeared opponent melds/discards
    if (newlySpawned.length) {
      if (shell.pendingSpawnRaf != null) cancelAnimationFrame(shell.pendingSpawnRaf);
      void cloth.offsetWidth;
      shell.pendingSpawnRaf = requestAnimationFrame(() => {
        shell.pendingSpawnRaf = null;
        for (const item of newlySpawned) {
          const { info, finalTransform, w, up, z } = item;
          if (!info.el.isConnected) continue;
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
        setPos(pointer, b.left - base.left - (stack ? 5 : 8), b.top - base.top + b.height / 2);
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
