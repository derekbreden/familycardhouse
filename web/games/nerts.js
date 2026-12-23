import { face, nertsBack } from './pitch-deck.js';
import { cardParts, formatCardText, renderCardEl, suitChipHtml } from './cards.js';
import {
  animateCardFlight,
  animateHandReflow,
  attachCardInteractions,
  bindRootClear,
  captureCardPositions,
  prefersReducedMotion,
} from './hand.js';
import { playerNameHtml } from '../player-name.js';
import {
  renderPaperScorePad,
  renderPeekingScoreEdge,
  openPaperPadOverlay,
  replayOnTable,
} from './scorepad.js';
import {
  seatsClockwiseFrom,
  seatName,
  cleanSeatLabel,
  getRootState,
  lockActionButtons,
  escapeHtml,
  mountTableScaffold,
  showTableToast,
} from './table.js';
import {
  mountBetweenHands,
  cleanupBetweenHands,
  mountWhileWeVisit,
} from './between.js';

const MAX_HOMECOMING_CARDS = 16;

function nertsStateFor(root) {
  return getRootState(root, () => ({
    pick: null,
    pendingRace: null,
    raceSeq: 0,
    latest: null,
    submitting: false,
    submittingVersion: -1,
    submittingUntil: 0,
    unlockSubmit: null,
    deferredRerender: false,
    hcTimers: [],
    hcObserver: null,
    hcAutoPlayedKey: null,
    visitCtrl: null,
  }), 'nerts');
}

function clearHomecomingEffects(nState) {
  for (const id of nState.hcTimers) clearTimeout(id);
  nState.hcTimers = [];
  if (nState.hcObserver) {
    nState.hcObserver.disconnect();
    nState.hcObserver = null;
  }
}

function clamp(v, lo, hi) {
  return Math.max(lo, Math.min(hi, v));
}

function sameSource(a, b) {
  if (!a || !b) return false;
  if (a === b) return true;
  return a.work != null && a.work === b.work && (a.count ?? 1) === (b.count ?? 1);
}

function hasAnyLegalMove(source, legal) {
  if (!source || !legal) return false;
  if (legal.foundation_plays?.some((o) => sameSource(o.source, source))) return true;
  if (legal.work_moves?.some((o) => sameSource(o.source, source))) return true;
  return false;
}

function unambiguousFoundationMove(source, legal) {
  if (!source || !legal?.foundation_plays?.length) return null;
  const matches = legal.foundation_plays.filter((o) => sameSource(o.source, source));
  return matches.length ? matches[0] : null;
}

function unambiguousWorkMove(source, legal) {
  if (!source || !legal?.work_moves?.length) return null;
  const matches = legal.work_moves.filter((o) => sameSource(o.source, source));
  return matches.length === 1 ? matches[0] : null;
}

function unambiguousCommitMove(source, legal, isExposed = true) {
  const fMove = unambiguousFoundationMove(source, legal);
  if (fMove) return { kind: 'foundation', option: fMove };
  if (isExposed) {
    const wMove = unambiguousWorkMove(source, legal);
    if (wMove) return { kind: 'work', option: wMove };
  }
  return null;
}

function playTabMarkup() {
  return '<span class="fch-play-tab-text">Play</span>';
}

function findSourceCardEl(sc, source, cardId) {
  if (!sc) return null;
  if (cardId != null) {
    const byId = sc.split?.querySelector(`.fch-card[data-card="${cardId}"]`)
      || sc.swGroup?.querySelector(`.fch-card[data-card="${cardId}"]`);
    if (byId) return byId;
  }
  if (source === 'nerts') return sc.split?.querySelector('[data-nerts-source="nerts"]') || null;
  if (source === 'waste') return sc.swGroup?.querySelector('[data-nerts-source="waste"]') || null;
  if (source && typeof source === 'object' && source.work != null) {
    return sc.split?.querySelector(`.fch-card[data-work-col="${source.work}"][data-is-bottom="1"]`) || null;
  }
  return null;
}

function animateLostRace(cardEl, targetEl) {
  if (!cardEl || !cardEl.isConnected) return;
  cardEl.classList.remove('selected', 'is-play-primed', 'pulling', 'ready');
  cardEl.style.translate = '';

  if (prefersReducedMotion() || typeof cardEl.animate !== 'function') {
    cardEl.classList.add('nerts-race-settled');
    clearTimeout(cardEl._nertsSettledTimer);
    cardEl._nertsSettledTimer = setTimeout(() => {
      cardEl.classList.remove('nerts-race-settled');
    }, 900);
    return;
  }

  cardEl._nertsRaceAnim?.cancel();
  const cardRect = cardEl.getBoundingClientRect();
  const targetRect = targetEl?.isConnected ? targetEl.getBoundingClientRect() : null;
  let dx = 0;
  let dy = -26;
  if (cardRect.width > 0 && targetRect?.width > 0) {
    const cx = cardRect.left + cardRect.width / 2;
    const cy = cardRect.top + cardRect.height / 2;
    const tx = targetRect.left + targetRect.width / 2;
    const ty = targetRect.top + targetRect.height / 2;
    dx = clamp((tx - cx) * 0.24, -48, 48);
    dy = clamp((ty - cy) * 0.24, -52, -16);
  }
  const tilt = dx >= 0 ? 4.5 : -4.5;
  cardEl.classList.add('nerts-race-returning');
  const anim = cardEl.animate(
    [
      { transform: 'translate(0, 0) rotate(0deg) scale(1)', offset: 0 },
      { transform: `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px) rotate(${tilt}deg) scale(1.035)`, offset: 0.34 },
      { transform: `translate(${(dx * 0.86).toFixed(1)}px, ${(dy * 0.86).toFixed(1)}px) rotate(${(tilt * 0.7).toFixed(1)}deg) scale(1.02)`, offset: 0.5 },
      { transform: 'translate(0, 2px) rotate(0deg) scale(0.99)', offset: 0.86 },
      { transform: 'translate(0, 0) rotate(0deg) scale(1)', offset: 1 },
    ],
    { duration: 520, easing: 'cubic-bezier(.22, .62, .3, 1)' },
  );
  cardEl._nertsRaceAnim = anim;
  anim.finished.catch(() => {}).finally(() => {
    if (cardEl._nertsRaceAnim === anim) cardEl._nertsRaceAnim = null;
    cardEl.classList.remove('nerts-race-returning');
  });
}

function notifyRaceLost(root, sc, nState, { source, cardId, card, foundationIndex, beaterName, wasAttempt }) {
  nState.raceSeq += 1;
  const title = beaterName ? `${beaterName} got there first` : 'Pile already taken';
  const detail = card
    ? `Your ${formatCardText(card)} ${wasAttempt ? 'came back' : 'stayed put'}`
    : (wasAttempt ? 'Your card came back' : 'Selection cleared');
  showTableToast(root, title, {
    key: `nerts:race:${nState.raceSeq}`,
    detail,
    tone: 'info',
    duration: 2600,
  });
  const runAnim = () => {
    const cardEl = findSourceCardEl(sc, source, cardId);
    const targetEl = foundationIndex != null
      ? sc.riverRow?.querySelector(`[data-foundation-index="${foundationIndex}"]`)
      : null;
    animateLostRace(cardEl, targetEl);
  };
  if (typeof requestAnimationFrame === 'function') requestAnimationFrame(runAnim);
  else runAnim();
}

function selectHomecomingEntries(foundations, deckBySeat) {
  const nonEmpty = (foundations || []).filter((p) => Array.isArray(p.cards) && p.cards.length > 0);
  const totalBySeat = new Map();
  let totalCards = 0;
  for (const pile of nonEmpty) {
    for (const entry of pile.cards) {
      totalCards += 1;
      totalBySeat.set(entry.owner_seat, (totalBySeat.get(entry.owner_seat) || 0) + 1);
    }
  }
  if (!totalCards) return { totalCards: 0, totalBySeat, entries: [] };

  const sortedPiles = [...nonEmpty].sort((a, b) => b.cards.length - a.cards.length);
  const picked = [];
  const pickedIds = new Set();

  const pushEntry = (pile, entry) => {
    const cid = entry.card?.id ?? `${pile.index}:${picked.length}`;
    if (pickedIds.has(cid)) return false;
    pickedIds.add(cid);
    picked.push({
      card: entry.card,
      ownerSeat: entry.owner_seat,
      deckIndex: deckBySeat.get(entry.owner_seat) ?? entry.card?.deck_index ?? 0,
      pileIndex: pile.index,
    });
    return true;
  };

  if (totalCards <= MAX_HOMECOMING_CARDS) {
    for (const pile of sortedPiles) {
      for (const entry of pile.cards) pushEntry(pile, entry);
    }
  } else {
    const activeOwners = [...totalBySeat.keys()];
    const tallest = sortedPiles[0];
    const represented = new Set();
    const reserveForOthers = Math.min(activeOwners.length, MAX_HOMECOMING_CARDS - 1);
    const tallestCap = Math.max(1, MAX_HOMECOMING_CARDS - Math.max(0, reserveForOthers - new Set(tallest.cards.map((e) => e.owner_seat)).size));

    for (const entry of tallest.cards.slice(0, tallestCap)) {
      if (pushEntry(tallest, entry)) represented.add(entry.owner_seat);
    }
    for (const seatId of activeOwners) {
      if (represented.has(seatId) || picked.length >= MAX_HOMECOMING_CARDS) continue;
      for (const pile of sortedPiles) {
        const match = pile.cards.find((e) => e.owner_seat === seatId);
        if (match && pushEntry(pile, match)) {
          represented.add(seatId);
          break;
        }
      }
    }
    for (const pile of sortedPiles) {
      for (const entry of pile.cards) {
        if (picked.length >= MAX_HOMECOMING_CARDS) break;
        pushEntry(pile, entry);
      }
      if (picked.length >= MAX_HOMECOMING_CARDS) break;
    }
  }

  return { totalCards, totalBySeat, entries: picked };
}

function buildFoundationHomecoming({ st, players, seats, me, latestRound, nState, roundKey }) {
  clearHomecomingEffects(nState);
  const deckBySeat = new Map(players.map((p) => [p.seat_id, p.deck_index ?? 0]));
  const { totalCards, totalBySeat, entries } = selectHomecomingEntries(st.foundations, deckBySeat);
  if (!totalCards || !entries.length) return null;

  // Prefer server-scored foundation counts if present so tally always matches the paper sheet
  const scoredBySeat = new Map();
  for (const s of latestRound?.seat_scores || []) {
    if (s.foundation_cards != null) scoredBySeat.set(s.seat_id, s.foundation_cards);
  }
  const finalCountFor = (seatId) => scoredBySeat.get(seatId) ?? totalBySeat.get(seatId) ?? 0;

  const cols = players.length <= 4 ? Math.max(2, players.length) : (players.length <= 6 ? 3 : 4);

  const section = document.createElement('section');
  section.className = 'nerts-homecoming';
  section.dataset.hcPhase = 'spread';
  section.setAttribute('aria-label', 'Center cards sorted by deck back');

  const stage = document.createElement('div');
  stage.className = 'nerts-hc-stage';
  stage.style.setProperty('--hc-cols', String(cols));

  const spreadLane = document.createElement('div');
  spreadLane.className = 'nerts-hc-spread-lane';
  const caption = document.createElement('span');
  caption.className = 'nerts-hc-caption';
  spreadLane.append(caption);

  const cardsLayer = document.createElement('div');
  cardsLayer.className = 'nerts-hc-cards';
  cardsLayer.setAttribute('aria-hidden', 'true');

  const stackIndexBySeat = new Map();
  const cardEls = entries.map((entry) => {
    const stackIdx = stackIndexBySeat.get(entry.ownerSeat) || 0;
    stackIndexBySeat.set(entry.ownerSeat, stackIdx + 1);
    const el = document.createElement('div');
    el.className = 'nerts-hc-card';
    el.dataset.ownerSeat = entry.ownerSeat;
    el.dataset.stackIdx = String(stackIdx);
    el.style.zIndex = String(stackIdx + 1);
    const faceSvg = face({ face: entry.card.face });
    const backSvg = nertsBack(entry.deckIndex);
    el.innerHTML =
      `<div class="nerts-hc-face nerts-hc-front">${faceSvg}<span class="nerts-owner">${backSvg}</span></div>` +
      `<div class="nerts-hc-face nerts-hc-back">${backSvg}</div>`;
    cardsLayer.append(el);
    return el;
  });

  const ownersGrid = document.createElement('div');
  ownersGrid.className = 'nerts-hc-owners';
  const slotBySeat = new Map();

  for (const p of players) {
    const count = finalCountFor(p.seat_id);
    const hasStageCards = (stackIndexBySeat.get(p.seat_id) || 0) > 0;
    const ownerEl = document.createElement('div');
    ownerEl.className = 'nerts-hc-owner'
      + (count === 0 ? ' is-zero' : '')
      + (hasStageCards ? ' has-landing' : '')
      + (p.seat_id === me ? ' is-self' : '');
    ownerEl.dataset.seat = p.seat_id;

    const slot = document.createElement('div');
    slot.className = 'nerts-hc-home-slot';
    slot.dataset.seat = p.seat_id;
    slot.innerHTML = `<span class="nerts-hc-ghost-back">${nertsBack(p.deck_index ?? 0)}</span>`;
    slotBySeat.set(p.seat_id, slot);

    const meta = document.createElement('div');
    meta.className = 'nerts-hc-owner-meta';
    const nameEl = document.createElement('span');
    nameEl.className = 'nerts-hc-owner-name';
    nameEl.innerHTML = playerNameHtml(cleanSeatLabel(seats, p.seat_id, me), escapeHtml);

    const countEl = document.createElement('span');
    countEl.className = 'nerts-hc-count';
    countEl.textContent = count > 0 ? `+${count}` : '0';
    countEl.setAttribute('aria-label', `${count} center ${count === 1 ? 'card' : 'cards'}`);

    meta.append(nameEl, countEl);
    ownerEl.append(slot, meta);
    ownersGrid.append(ownerEl);
  }

  stage.append(spreadLane, cardsLayer, ownersGrid);

  const controls = document.createElement('div');
  controls.className = 'nerts-hc-controls';
  const toggleBtn = document.createElement('button');
  toggleBtn.type = 'button';
  toggleBtn.className = 'btn subtle nerts-hc-toggle';
  toggleBtn.textContent = 'Flip & sort by back';
  controls.append(toggleBtn);

  section.append(stage, controls);

  const layoutCards = () => {
    const stageRect = stage.getBoundingClientRect();
    if (stageRect.width < 16) return;
    const colWidth = (stageRect.width - (cols - 1) * 8 - 16) / cols;
    const cardW = clamp(Math.min(stageRect.width * 0.145, colWidth * 0.96, 62), 34, 62);
    const cardH = cardW * 1.4;
    stage.style.setProperty('--hc-card-w', `${cardW.toFixed(1)}px`);

    const n = cardEls.length;
    const padX = Math.max(8, stageRect.width * 0.035);
    const availW = Math.max(cardW, stageRect.width - padX * 2);
    const step = n > 1 ? Math.min(cardW * 0.78, (availW - cardW) / (n - 1)) : 0;
    const spanW = cardW + step * Math.max(0, n - 1);
    const startX = (stageRect.width - spanW) / 2;
    const mid = (n - 1) / 2;
    const arcLift = Math.min(12, cardH * 0.14);
    const maxAngle = Math.min(7.5, n * 0.9);

    cardEls.forEach((el, idx) => {
      const t = n > 1 ? (idx - mid) / Math.max(1, mid) : 0;
      const sx = startX + idx * step;
      const sy = 10 + t * t * arcLift;
      const sa = t * maxAngle;
      el.style.setProperty('--sx', `${sx.toFixed(1)}px`);
      el.style.setProperty('--sy', `${sy.toFixed(1)}px`);
      el.style.setProperty('--sa', `${sa.toFixed(2)}deg`);

      const slot = slotBySeat.get(el.dataset.ownerSeat);
      if (slot) {
        const slotRect = slot.getBoundingClientRect();
        const cx = slotRect.left - stageRect.left + slotRect.width / 2;
        const cy = slotRect.top - stageRect.top + slotRect.height / 2;
        const stackIdx = Number(el.dataset.stackIdx) || 0;
        const capStack = Math.min(stackIdx, 6);
        const hx = cx - cardW / 2 + capStack * 1.3;
        const hy = cy - cardH / 2 - capStack * 2.1;
        const ha = ((stackIdx % 3) - 1) * 1.5;
        el.style.setProperty('--hx', `${hx.toFixed(1)}px`);
        el.style.setProperty('--hy', `${hy.toFixed(1)}px`);
        el.style.setProperty('--ha', `${ha.toFixed(1)}deg`);
      }
    });
  };

  const setPhase = (phase, { instant = false } = {}) => {
    section.dataset.hcPhase = phase;
    const noMotion = instant || prefersReducedMotion();
    cardEls.forEach((el, idx) => {
      let delay = 0;
      if (!noMotion) {
        if (phase === 'flipped') delay = idx * 48;
        else if (phase === 'sorted') delay = idx * 40;
        else delay = (cardEls.length - 1 - idx) * 22;
      }
      el.style.transitionDelay = `${delay}ms`;
    });
    if (phase === 'sorted') {
      caption.textContent = totalCards === 1
        ? 'Sorted by back · 1 center card'
        : `Sorted by back · ${totalCards} center cards`;
      toggleBtn.textContent = 'Show faces';
    } else if (phase === 'flipped') {
      caption.textContent = 'Revealing deck backs…';
      toggleBtn.textContent = 'Sort by back';
    } else {
      caption.textContent = totalCards > entries.length
        ? `${entries.length} of ${totalCards} center cards`
        : `${totalCards} center ${totalCards === 1 ? 'card' : 'cards'}`;
      toggleBtn.textContent = 'Flip & sort by back';
    }
  };

  toggleBtn.onclick = () => {
    for (const id of nState.hcTimers) clearTimeout(id);
    nState.hcTimers = [];
    layoutCards();
    const cur = section.dataset.hcPhase;
    if (cur === 'sorted') {
      setPhase('spread');
    } else if (cur === 'flipped' || prefersReducedMotion()) {
      setPhase('sorted', { instant: prefersReducedMotion() });
    } else {
      setPhase('flipped');
      const settleMs = Math.min(920, 480 + cardEls.length * 36);
      nState.hcTimers.push(setTimeout(() => {
        if (section.isConnected) setPhase('sorted');
      }, settleMs));
    }
  };

  if (typeof ResizeObserver !== 'undefined') {
    const ro = new ResizeObserver(() => {
      if (section.isConnected) layoutCards();
    });
    ro.observe(stage);
    nState.hcObserver = ro;
  }

  const init = () => {
    if (!section.isConnected) return;
    layoutCards();
    const reduced = prefersReducedMotion();
    if (reduced || nState.hcAutoPlayedKey === roundKey) {
      setPhase('sorted', { instant: true });
      return;
    }
    nState.hcAutoPlayedKey = roundKey;
    setPhase('spread', { instant: true });
    nState.hcTimers.push(setTimeout(() => {
      if (!section.isConnected) return;
      layoutCards();
      setPhase('flipped');
    }, 620));
    nState.hcTimers.push(setTimeout(() => {
      if (!section.isConnected) return;
      layoutCards();
      setPhase('sorted');
    }, 1520));
  };

  if (typeof requestAnimationFrame === 'function') requestAnimationFrame(init);
  else init();

  return section;
}

export function renderNerts(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const players = st.players || [];
  const stuckVotes = players.filter((p) => p.stuck_voted).length;
  const myBoard = players.find((p) => p.seat_id === me);
  const foundations = st.foundations || [];
  const legal = view.legal_actions || {};
  const nState = nertsStateFor(root);
  const key = JSON.stringify([me, view.phase, st.round]);
  const scoring = view.phase === 'round_summary' || view.phase === 'game_over' || Boolean(view.finished);

  const held = (source, board = myBoard) => {
    if (!source || !board) return null;
    if (source === 'nerts') return board.nerts_top;
    if (source === 'waste') return board.waste_top;
    return board.work_piles?.[source.work]?.at(-source.count);
  };

  const beaterNameForFoundation = (foundationIdx) => {
    if (foundationIdx == null) return null;
    const lp = st.last_foundation_play;
    if (lp?.foundation_index === foundationIdx && lp.seat_id && lp.seat_id !== me) {
      return cleanSeatLabel(seats, lp.seat_id, me);
    }
    const pile = foundations.find((f) => f.index === foundationIdx);
    const ownerSeat = pile?.cards?.[pile.cards.length - 1]?.owner_seat;
    if (ownerSeat && ownerSeat !== me) return cleanSeatLabel(seats, ownerSeat, me);
    return null;
  };

  if (ctx.newGame || view.version !== nState.submittingVersion) {
    nState.submitting = false;
    nState.unlockSubmit?.();
    nState.unlockSubmit = null;
  } else if (nState.submitting && performance.now() >= nState.submittingUntil) {
    nState.submitting = false;
  }
  if (ctx.newGame) {
    nState.pick = null;
    nState.pendingRace = null;
    nState.deferredRerender = false;
    nState.hcAutoPlayedKey = null;
    clearHomecomingEffects(nState);
    cleanupBetweenHands(root);
    nState.visitCtrl?.destroy();
    nState.visitCtrl = null;
  }

  // Detect lost foundation races (either in-flight attempt or beaten primed selection)
  let lostRaceToAnimate = null;
  const pending = nState.pendingRace;
  if (pending) {
    if (scoring || pending.key !== key || performance.now() - pending.sentAt > 3500) {
      nState.pendingRace = null;
    } else if (view.version !== pending.sentVersion) {
      const stillHeld = held(pending.source)?.id === pending.cardId;
      if (!stillHeld) {
        nState.pendingRace = null;
      } else if (pending.foundationIndex != null) {
        const stillLegalOnTarget = Boolean(legal.foundation_plays?.some((o) =>
          o.foundation_index === pending.foundationIndex && sameSource(o.source, pending.source)));
        if (!stillLegalOnTarget) {
          lostRaceToAnimate = {
            source: pending.source,
            cardId: pending.cardId,
            card: pending.card || held(pending.source),
            foundationIndex: pending.foundationIndex,
            beaterName: beaterNameForFoundation(pending.foundationIndex),
            wasAttempt: true,
          };
          nState.pendingRace = null;
        }
      }
    }
  }

  let selectedSource = null;
  const pick = nState.pick;
  if (!scoring && pick?.key === key && held(pick.source)?.id === pick.id) {
    const currentFoundationIndices = (legal.foundation_plays || [])
      .filter((o) => sameSource(o.source, pick.source))
      .map((o) => o.foundation_index)
      .filter((idx) => idx != null);
    const hadContestedFoundation = Array.isArray(pick.foundationIndices) && pick.foundationIndices.length > 0;
    const stillHasFoundation = Boolean(legal.foundation_plays?.some((o) => sameSource(o.source, pick.source)));

    if (hadContestedFoundation && !stillHasFoundation) {
      // Another player took the foundation pile(s) this primed card was targeting — clear stale cue cleanly
      const beatenIdx = pick.foundationIndices.find((idx) => beaterNameForFoundation(idx) != null)
        ?? pick.foundationIndices[0];
      if (!lostRaceToAnimate) {
        lostRaceToAnimate = {
          source: pick.source,
          cardId: pick.id,
          card: pick.card || held(pick.source),
          foundationIndex: beatenIdx,
          beaterName: beaterNameForFoundation(beatenIdx),
          wasAttempt: false,
        };
      }
      nState.pick = null;
    } else if (!hasAnyLegalMove(pick.source, legal)) {
      nState.pick = null;
    } else {
      selectedSource = pick.source;
      pick.foundationIndices = currentFoundationIndices;
    }
  } else {
    nState.pick = null;
  }

  const orderedIds = players.length ? players.map((p) => p.seat_id) : seats.map((s) => s.id);
  const { opponents } = seatsClockwiseFrom(seats, orderedIds, me);
  const onlineSet = new Set(onlineSeatIds || seats.map((s) => s.id));
  const boardBySeat = new Map(players.map((p) => [p.seat_id, p]));

  const history = (st.round_history && st.round_history.length)
    ? st.round_history
    : (st.last_round_summary ? [st.last_round_summary] : []);

  const buildNertsPad = () => {
    const winnerSet = new Set(st.winners || []);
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
      for (const s of r.seat_scores || []) {
        const called = r.caller_seat === s.seat_id ? '★ ' : '';
        const foundPts = s.foundation_cards ?? 0;
        const nertsPen = (s.remaining_nerts ?? 0) * 2;
        const delta = s.round_delta ?? (foundPts - nertsPen);
        const sign = delta >= 0 ? `+${delta}` : `−${Math.abs(delta)}`;
        cells[s.seat_id] = {
          cumulative: s.cumulative_score,
          note: `${called}+${foundPts} −${nertsPen} (${sign})`,
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && winnerSet.has(s.seat_id),
        };
      }
      return { cells };
    });
    return renderPaperScorePad({ columns, rows });
  };

  const openScore = () => openPaperPadOverlay(buildNertsPad(), ctx.previousGames);
  ctx.setScoreSheet?.(openScore);

  const isSendLocked = () => Boolean(
    nState.submitting
    && nState.submittingVersion === (nState.latest?.view?.version ?? view.version)
    && performance.now() < nState.submittingUntil,
  );

  // Store latest handlers/state on nState so preserved DOM sub-trees always dispatch against fresh state
  const latest = {
    key,
    me,
    view,
    ctx,
    myBoard,
    legal,
    selectedSource,
    sc: null,
    syncSelection: null,
    foundationMove(index) {
      const cur = nState.latest;
      return cur.legal.foundation_plays?.find((option) =>
        option.foundation_index === index && sameSource(option.source, cur.selectedSource)) || null;
    },
    workDropFor(colIdx) {
      const cur = nState.latest;
      return cur.legal.work_moves?.find((option) =>
        option.dest_col === colIdx && sameSource(option.source, cur.selectedSource)) || null;
    },
    send(payload) {
      const cur = nState.latest;
      if (isSendLocked()) return false;
      if (payload.action === 'play_to_foundation') {
        const playedCard = held(payload.source, cur.myBoard);
        nState.pendingRace = {
          key: cur.key,
          source: payload.source,
          cardId: playedCard?.id ?? null,
          card: playedCard,
          foundationIndex: payload.foundation_index ?? null,
          sentVersion: cur.view.version,
          sentAt: performance.now(),
        };
      } else {
        nState.pendingRace = null;
      }
      nState.submitting = true;
      nState.submittingVersion = cur.view.version;
      nState.submittingUntil = performance.now() + 900;
      nState.unlockSubmit?.();
      const timer = setTimeout(() => {
        if (nState.submittingVersion === cur.view.version) nState.submitting = false;
      }, 900);
      let observer = null;
      const cleanup = () => {
        clearTimeout(timer);
        observer?.disconnect();
        if (nState.unlockSubmit === cleanup) nState.unlockSubmit = null;
      };
      const fb = typeof document !== 'undefined' ? document.getElementById('table-feedback') : null;
      if (fb && typeof MutationObserver !== 'undefined') {
        observer = new MutationObserver(() => {
          const msg = fb.textContent?.trim();
          if (!msg) return;
          nState.submitting = false;
          cleanup();
          const activePending = nState.pendingRace;
          if (
            activePending
            && activePending.key === nState.latest?.key
            && /foundation|needs rank|cannot accept/i.test(msg)
          ) {
            nState.pendingRace = null;
            fb.textContent = '';
            const curLatest = nState.latest;
            const fIdx = activePending.foundationIndex;
            const curFoundations = curLatest?.view?.state?.foundations || [];
            const pile = fIdx != null ? curFoundations.find((f) => f.index === fIdx) : null;
            const topOwner = pile?.cards?.[pile.cards.length - 1]?.owner_seat;
            const beaterName = topOwner && topOwner !== curLatest?.me
              ? cleanSeatLabel(curLatest.ctx.seats, topOwner, curLatest.me)
              : null;
            if (curLatest?.sc) {
              notifyRaceLost(root, curLatest.sc, nState, {
                source: activePending.source,
                cardId: activePending.cardId,
                card: activePending.card,
                foundationIndex: fIdx,
                beaterName,
                wasAttempt: true,
              });
            }
          }
        });
        observer.observe(fb, { childList: true, characterData: true, subtree: true });
      }
      nState.unlockSubmit = cleanup;
      nState.pick = null;
      cur.selectedSource = null;
      cur.syncSelection?.();
      cur.ctx.sendAction(payload);
      return true;
    },
    choose(source) {
      const cur = nState.latest;
      if (isSendLocked()) return;
      if (cur.selectedSource && typeof source === 'object' && source?.work != null
        && !sameSource(source, cur.selectedSource)) {
        const drop = cur.workDropFor(source.work);
        if (drop) {
          cur.move(drop);
          return;
        }
      }
      const card = held(source, cur.myBoard);
      if (!card) return;
      const isExposed = source === 'nerts' || source === 'waste'
        || (typeof source === 'object' && source?.work != null && (source.count ?? 1) === 1);

      if (sameSource(source, cur.selectedSource)) {
        // 2nd click / Play tab click on primed card: commit unambiguous foundation or single exposed work move
        const commitMove = unambiguousCommitMove(source, cur.legal, isExposed);
        if (commitMove) {
          const action = commitMove.kind === 'foundation' ? 'play_to_foundation' : 'move_work';
          cur.send({ action, ...commitMove.option });
          return;
        }
        nState.pick = null;
        cur.selectedSource = null;
        cur.syncSelection?.();
        return;
      }
      if (!hasAnyLegalMove(source, cur.legal)) {
        if (nState.pick) {
          nState.pick = null;
          cur.selectedSource = null;
          cur.syncSelection?.();
        }
        return;
      }
      const fIndices = (cur.legal.foundation_plays || [])
        .filter((o) => sameSource(o.source, source))
        .map((o) => o.foundation_index)
        .filter((idx) => idx != null);
      nState.pick = { key: cur.key, source, id: card.id, card, foundationIndices: fIndices };
      cur.selectedSource = source;
      cur.syncSelection?.();
    },
    commitFoundation(source, liftedBtn = null) {
      if (liftedBtn) {
        liftedBtn.classList.remove('pulling', 'ready');
        liftedBtn.style.translate = '';
      }
      const cur = nState.latest;
      const fMove = unambiguousFoundationMove(source, cur.legal);
      if (!fMove) return;
      cur.send({ action: 'play_to_foundation', ...fMove });
    },
    move(option) {
      const cur = nState.latest;
      if (!option || !cur.selectedSource) return;
      const action = option.dest_col == null ? 'play_to_foundation' : 'move_work';
      cur.send({ action, ...option });
    },
    flipStock() {
      const cur = nState.latest;
      if (!cur.legal.can_flip_stock) return;
      cur.send({ action: 'flip_stock' });
    },
    flushDeferred() {
      if (nState.deferredRerender) {
        nState.deferredRerender = false;
        nState.latest?.ctx.rerender();
      }
    },
  };
  nState.latest = latest;

  const rosterKey = JSON.stringify([me, opponents.map((o) => o.id)]);
  const sc = mountTableScaffold(root, 'nerts', ({ seatPod }) => {
    const totalSeats = opponents.length + 1;
    const shell = document.createElement('div');
    shell.className = 'nerts-shell';
    shell.dataset.seats = String(totalSeats);

    const topRow = document.createElement('div');
    topRow.className = 'fch-uniform-seats nerts-seats nerts-opponents-row';
    topRow.dataset.seats = String(totalSeats);
    for (const seat of opponents) {
      const p = boardBySeat.get(seat.id);
      topRow.append(seatPod(seat, {
        isTurn: false,
        isOnline: onlineSet.has(seat.id),
        mediaState: video?.getSeatMediaState?.(seat.id) ?? null,
        statText: `${view.scores?.[seat.id] ?? p?.score ?? 0} pts`,
        nertsCount: p?.nerts_count ?? 13,
        deckIndex: p?.deck_index,
        calloutText: p?.stuck_voted ? 'Stuck' : '',
        calloutKind: 'subtle',
      }));
    }

    const selfPod = seatPod(
      { id: me, name: seatName(seats, me) },
      {
        isSelf: true,
        isTurn: false,
        isOnline: true,
        mediaState: video?.getSeatMediaState?.(me) ?? null,
        statText: `${view.scores?.[me] ?? myBoard?.score ?? 0} pts`,
        nertsCount: null,
        deckIndex: myBoard?.deck_index,
      },
    );
    topRow.append(selfPod);

    const centerCol = document.createElement('div');
    centerCol.className = 'nerts-center-col';

    const aceArea = document.createElement('div');
    aceArea.className = 'nerts-ace-area';
    const riverRow = document.createElement('div');
    riverRow.className = 'fch-row nerts-ace-row';
    aceArea.append(riverRow);

    const split = document.createElement('div');
    split.className = 'nerts-board-split';

    const summaryWrap = document.createElement('div');
    summaryWrap.className = 'nerts-summary-wrap';
    summaryWrap.hidden = true;

    const bottomRow = document.createElement('div');
    bottomRow.className = 'fch-row nerts-bottom-row';

    const swGroup = document.createElement('div');
    swGroup.className = 'fch-row nerts-sw-group';
    bottomRow.append(swGroup);

    centerCol.append(aceArea, split, summaryWrap, bottomRow);
    shell.append(topRow, centerCol);

    return {
      nodes: [shell],
      anchor: shell,
      shell,
      topRow,
      centerCol,
      aceArea,
      riverRow,
      split,
      summaryWrap,
      bottomRow,
      selfPod,
      swGroup,
      lastAceSig: '',
      lastTableauSig: '',
      lastSwSig: '',
      lastSummarySig: '',
    };
  }, { key: rosterKey, reset: Boolean(ctx.newGame) });
  latest.sc = sc;

  if (!sc.mountedFresh) {
    // Patch opponent & self pods in place without detaching mounted <video> slots
    for (const seat of opponents) {
      const p = boardBySeat.get(seat.id);
      sc.patchSeat(seat.id, {
        seat,
        isOnline: onlineSet.has(seat.id),
        mediaState: video?.getSeatMediaState?.(seat.id) ?? null,
        statText: `${view.scores?.[seat.id] ?? p?.score ?? 0} pts`,
        nertsCount: p?.nerts_count ?? 13,
        deckIndex: p?.deck_index,
        calloutText: p?.stuck_voted ? 'Stuck' : '',
        calloutKind: 'subtle',
      });
    }
    sc.patchSeat(me, {
      seat: { id: me, name: seatName(seats, me) },
      isSelf: true,
      isOnline: true,
      mediaState: video?.getSeatMediaState?.(me) ?? null,
      statText: `${view.scores?.[me] ?? myBoard?.score ?? 0} pts`,
      nertsCount: null,
      deckIndex: myBoard?.deck_index,
      calloutText: '',
    });
  }

  if (!scoring && myBoard && ctx.setTableMenuContent) {
    const stuckItem = document.createElement('button');
    stuckItem.type = 'button';
    stuckItem.dataset.menuIcon = 'hand';
    stuckItem.disabled = Boolean(myBoard.stuck_voted || !legal.can_vote_stuck);
    const voteSuffix = stuckVotes > 0 ? ` (${stuckVotes}/${players.length})` : '';
    stuckItem.textContent = myBoard.stuck_voted ? `Voted stuck ✓${voteSuffix}` : 'We’re stuck';
    stuckItem.dataset.menuDetail = myBoard.stuck_voted
      ? 'Waiting on the table to agree'
      : (stuckVotes > 0 ? `${stuckVotes} of ${players.length} voted stuck` : 'Vote to turn everyone’s stock');
    stuckItem.onclick = () => {
      if (myBoard.stuck_voted || !nState.latest.legal?.can_vote_stuck) return;
      ctx.closeTableMenu?.();
      nState.latest.ctx.sendAction({ action: 'vote_stuck' });
    };
    ctx.setTableMenuContent('This Table', [stuckItem]);
  }
  if (!scoring && stuckVotes > 0) {
    showTableToast(root, `${stuckVotes} of ${players.length} voted stuck`, {
      key: `nerts:stuck:${st.round || 1}:${stuckVotes}:${Boolean(myBoard?.stuck_voted)}`,
      detail: myBoard?.stuck_voted ? 'Waiting for the rest of the table' : 'Open Menu if you’re stuck too',
      tone: 'warning',
      duration: 3600,
    });
  }
  if (scoring) {
    bindRootClear(root, () => false);
    sc.syncSlot('scorePeek', null, sc.aceArea);
    sc.aceArea.hidden = true;
    sc.split.hidden = true;
    sc.swGroup.hidden = true;
    sc.summaryWrap.hidden = false;
    sc.bottomRow.classList.add('is-summary');

    const latestRound = history[history.length - 1];
    const roundKey = JSON.stringify([st.round, latestRound?.round, latestRound?.caller_seat, Boolean(view.finished)]);
    const summarySig = JSON.stringify([
      roundKey,
      view.finished,
      Boolean(legal.next_round),
      history.length,
      foundations.map((f) => [f.index, f.cards?.length ?? 0]),
    ]);
    if (sc.lastSummarySig !== summarySig) {
      sc.lastSummarySig = summarySig;
      nState.visitCtrl?.destroy();
      nState.visitCtrl = null;
      sc.summaryWrap.replaceChildren();
      if (view.finished && players.length) {
        const topScore = Math.max(...players.map((p) => p.score ?? view.scores?.[p.seat_id] ?? 0));
        const winners = players
          .filter((p) => (p.score ?? view.scores?.[p.seat_id] ?? 0) === topScore)
          .map((p) => cleanSeatLabel(seats, p.seat_id, me));
        const victory = document.createElement('h2');
        victory.className = 'fch-finish-victory';
        victory.textContent = winners.length > 1 && winners.length === players.length
          ? `Match tied · ${topScore}`
          : `${winners.join(' & ')} won · ${topScore}`;
        sc.summaryWrap.append(victory);
      }
      if (latestRound?.caller_seat) {
        const caller = latestRound.caller_seat === me ? 'You' : cleanSeatLabel(seats, latestRound.caller_seat, me);
        const h = document.createElement(view.finished ? 'p' : 'h3');
        h.className = view.finished ? 'nerts-round-sub' : 'nerts-round-headline';
        h.innerHTML = `Round ${escapeHtml(latestRound.round ?? st.round ?? '')} · ${playerNameHtml(caller, escapeHtml)} called NERTS!`;
        sc.summaryWrap.append(h);
      }

      const homecoming = buildFoundationHomecoming({
        st,
        players,
        seats,
        me,
        latestRound,
        nState,
        roundKey,
      });
      if (homecoming) sc.summaryWrap.append(homecoming);

      const pad = buildNertsPad();
      sc.summaryWrap.append(pad);

      if (legal.next_round && !view.finished) {
        const nextRoundNum = (st.round || 1) + 1;
        const betweenCtrl = mountBetweenHands(sc.summaryWrap, {
          root,
          deckMode: 'nerts',
          deckIndices: [
            myBoard?.deck_index ?? 0,
            opponents[0] ? (boardBySeat.get(opponents[0].id)?.deck_index ?? 1) : 1,
          ],
          transitionKey: `nerts:r${st.round || 1}:v${view.version}`,
          nextLabel: `Round ${nextRoundNum}`,
          shufflingLabel: `Shuffling packs · Round ${nextRoundNum}`,
          settleMs: 6200,
          readSurface: pad,
          shouldLeadAdvance: !ctx.video || orderedIds[0] === me || !onlineSet.has(orderedIds[0]),
          onAdvance: () => {
            nState.pick = null;
            nState.pendingRace = null;
            clearHomecomingEffects(nState);
            nState.latest.ctx.sendAction({ action: 'next_round' });
          },
        });
        const hcToggle = homecoming?.querySelector('.nerts-hc-toggle');
        if (hcToggle) {
          hcToggle.addEventListener('click', () => betweenCtrl.extend(3000));
        }
      } else {
        cleanupBetweenHands(root);
      }
      replayOnTable(sc.summaryWrap, view, ctx);
      if (view.finished) {
        nState.visitCtrl = mountWhileWeVisit(sc.summaryWrap, { compact: true, showToggle: true });
      }
    }
    return;
  }

  // Playing phase — clean up any summary homecoming observers/timers & between-hands choreography
  clearHomecomingEffects(nState);
  cleanupBetweenHands(root);
  if (nState.visitCtrl) {
    nState.visitCtrl.destroy();
    nState.visitCtrl = null;
  }
  if (sc.lastSummarySig) {
    sc.summaryWrap.replaceChildren();
    sc.lastSummarySig = '';
  }
  sc.summaryWrap.hidden = true;
  sc.aceArea.hidden = false;
  sc.split.hidden = false;
  sc.swGroup.hidden = false;
  sc.bottomRow.classList.remove('is-summary');

  // Peeking-Edge Score Sheet
  const priorsFor = (sid) => history
    .map((r) => (r.seat_scores || []).find((s) => s.seat_id === sid)?.cumulative_score)
    .filter((v) => v != null)
    .slice(0, -1)
    .slice(-2);
  const nextOpp = opponents[0];
  sc.syncSlot('scorePeek', renderPeekingScoreEdge({
    mode: 'individual',
    myLabel: cleanSeatLabel(seats, me, me),
    myScore: view.scores?.[me] ?? myBoard?.score ?? 0,
    myPriorScores: priorsFor(me),
    nextLabel: nextOpp ? cleanSeatLabel(seats, nextOpp.id, me) : '',
    nextScore: nextOpp ? (view.scores?.[nextOpp.id] ?? boardBySeat.get(nextOpp.id)?.score ?? 0) : null,
    nextPriorScores: nextOpp ? priorsFor(nextOpp.id) : [],
    onClick: openScore,
  }), sc.aceArea);

  const foundationMove = (index) => latest.foundationMove(index);

  // Center Ace Foundations — preserve riverRow.scrollLeft across every opponent tick
  // and patch local selection targets in place without tearing down DOM!
  const aceSig = JSON.stringify([
    foundations.map((f) => [f.index, f.count, f.cards?.[f.cards.length - 1]?.card?.id, f.cards?.[f.cards.length - 1]?.owner_seat]),
    st.last_foundation_play?.foundation_index ?? null,
    (legal.foundation_plays || []).map((o) => o.foundation_index),
  ]);
  const tableauSig = myBoard
    ? JSON.stringify([
        myBoard.nerts_count,
        myBoard.nerts_top?.id ?? null,
        myBoard.work_piles?.map((p) => p.map((c) => c.id)),
        legal.foundation_plays,
        legal.work_moves,
        Boolean(legal.can_call_nerts),
      ])
    : '';

  const needsAceRebuild = sc.lastAceSig !== aceSig;
  const isPulling = Boolean(root.querySelector('.pulling'));
  const needsSplitRebuild = Boolean(myBoard) && sc.lastTableauSig !== tableauSig && !isPulling;
  const canAnimate = !ctx.newGame && !sc.mountedFresh && !prefersReducedMotion() && !isPulling;
  const prevPositions = canAnimate && (needsAceRebuild || needsSplitRebuild)
    ? captureCardPositions(sc.centerCol)
    : new Map();
  const prevFoundationRects = new Map();
  if (canAnimate && needsAceRebuild) {
    for (const el of sc.riverRow.querySelectorAll('[data-foundation-index]')) {
      const rect = el.getBoundingClientRect();
      if (rect.width > 0 && rect.height > 0) prevFoundationRects.set(el.dataset.foundationIndex, rect);
    }
  }

  const animateRiverReflow = () => {
    if (!needsAceRebuild || (!prevPositions.size && !prevFoundationRects.size)) return;
    animateHandReflow(sc.riverRow, prevPositions, { duration: 220 });
    for (const cardEl of sc.riverRow.querySelectorAll('[data-foundation-index]')) {
      if (prevPositions.has(String(cardEl.dataset.card))) continue;
      const prevRect = prevFoundationRects.get(cardEl.dataset.foundationIndex);
      if (prevRect) animateCardFlight(cardEl, prevRect, { duration: 220 });
    }
  };

  if (needsAceRebuild) {
    sc.lastAceSig = aceSig;
    const prevScroll = sc.riverRow.scrollLeft;
    sc.riverRow.replaceChildren();

    const newAce = document.createElement('button');
    newAce.type = 'button';
    newAce.dataset.newAce = '1';
    const ace = foundationMove(null);
    newAce.className = ace ? 'btn primary nerts-new-ace is-ready' : 'btn subtle nerts-new-ace';
    newAce.disabled = !ace;
    newAce.setAttribute('aria-label', 'Start an ace');
    newAce.innerHTML = '+ A<span>ce</span>';
    newAce.onclick = () => {
      const opt = nState.latest.foundationMove(null);
      if (opt) nState.latest.move(opt);
    };
    sc.riverRow.append(newAce);

    const lastPlayIdx = st.last_foundation_play?.foundation_index ?? null;
    const completedBadges = [];
    for (const pile of foundations) {
      const topEntry = pile.cards?.[pile.cards.length - 1];
      const top = topEntry?.card;
      if (!top) continue;
      const pileCount = pile.count ?? pile.cards?.length ?? 0;
      const topParts = cardParts(top);
      const isComplete = pileCount >= 13 || topParts.rankKey === 'king';
      if (isComplete) {
        completedBadges.push({ pile, top, parts: topParts });
        continue;
      }
      const canEverAccept = Boolean(legal.foundation_plays?.some((o) => o.foundation_index === pile.index));
      const option = foundationMove(pile.index);
      const card = renderCardEl(top, {
        compact: true,
        playable: Boolean(option),
        onClick: canEverAccept
          ? () => {
              const curOpt = nState.latest.foundationMove(pile.index);
              if (curOpt) nState.latest.move(curOpt);
            }
          : null,
      });
      card.dataset.foundationIndex = String(pile.index);
      if (card.tagName === 'BUTTON') card.disabled = !option;
      const owner = players.find((p) => p.seat_id === topEntry.owner_seat || p.deck_index === top.deck_index);
      const backIdx = owner?.deck_index ?? top.deck_index ?? 0;
      card.insertAdjacentHTML('beforeend', `<span class="nerts-owner">${nertsBack(backIdx)}</span>`);
      if (owner) {
        card.setAttribute('aria-label', `${card.getAttribute('aria-label')}, ${seatName(seats, owner.seat_id)}`);
      }
      if (option) card.classList.add('accepts-card');
      if (lastPlayIdx === pile.index) card.classList.add('just-landed');
      sc.riverRow.append(card);
    }

    if (completedBadges.length) {
      const doneGroup = document.createElement('div');
      doneGroup.className = 'nerts-completed-group';
      doneGroup.setAttribute('aria-label', `${completedBadges.length} completed foundation piles`);
      for (const { parts } of completedBadges) {
        const badge = document.createElement('span');
        badge.className = 'nerts-completed-pile'
          + (parts.red ? ' red' : '')
          + (parts.suitKey ? ` ${parts.suitKey}` : '');
        badge.innerHTML = `<span class="nerts-completed-check" aria-hidden="true">✓</span>${suitChipHtml('K', parts.suitKey, { showSuitColor: true })}`;
        badge.setAttribute('aria-label', `Completed King of ${parts.suitKey || parts.suit}`);
        doneGroup.append(badge);
      }
      sc.riverRow.append(doneGroup);
    }

    sc.riverRow.scrollLeft = prevScroll;
  }

  if (!myBoard) {
    animateRiverReflow();
    bindRootClear(root, () => false);
    return;
  }

  // Helper to attach Brand's continuous-edge Play tab + upward swipe when a card has a foundation move
  const wireNertsCardInput = (cardEl, card, source, isSelected, hasMove, commitMove, onClickFallback) => {
    if (!hasMove) return;
    cardEl.classList.add('nerts-has-move');
    if (commitMove) {
      cardEl.classList.add('has-play-tab');
      if (!cardEl.querySelector('.fch-play-tab')) {
        const tab = document.createElement('span');
        tab.className = 'fch-play-tab';
        tab.setAttribute('aria-hidden', 'true');
        tab.innerHTML = playTabMarkup();
        cardEl.prepend(tab);
      }
      if (commitMove.kind === 'foundation') {
        cardEl.classList.add('fch-swipeable');
        cardEl.onclick = null;
        attachCardInteractions(cardEl, {
          card,
          getSelectedId: () => (sameSource(source, nState.latest.selectedSource) ? card.id : null),
          onSelect: (_id, opts) => {
            if (opts?.preview) return;
            if (opts?.cancelled) {
              nState.latest.flushDeferred();
              return;
            }
            nState.latest.choose(source);
          },
          onCommit: (_c, liftedBtn) => nState.latest.commitFoundation(source, liftedBtn),
          isLocked: () => isSendLocked(),
        });
      } else if (onClickFallback) {
        cardEl.onclick = onClickFallback;
      }
    } else if (onClickFallback) {
      cardEl.onclick = onClickFallback;
    }
    cardEl.setAttribute('aria-pressed', String(Boolean(isSelected)));
  };

  // Personal Tableau: rebuild ONLY when myBoard or legal moves change (never on local selection or mid-swipe!)
  if (sc.lastTableauSig !== tableauSig) {
    if (sc.split.querySelector('.pulling')) {
      nState.deferredRerender = true;
    } else {
      sc.lastTableauSig = tableauSig;
      sc.split.replaceChildren();
      sc.split.classList.add('nerts-hand-focus');

      const nertsCol = document.createElement('div');
      nertsCol.className = 'nerts-work-col nerts-pile-col';
      const pileLbl = document.createElement('span');
      pileLbl.className = 'muted nerts-pile-label' + (myBoard.nerts_count <= 3 ? ' is-low' : '');
      pileLbl.innerHTML = `Nerts <strong>${myBoard.nerts_count}</strong>`;
      nertsCol.append(pileLbl);

      if (myBoard.nerts_top) {
        const isSel = selectedSource === 'nerts';
        const hasMove = hasAnyLegalMove('nerts', legal);
        const commitMove = unambiguousCommitMove('nerts', legal, true);
        const nerts = document.createElement('div');
        nerts.className = 'nerts-pile';
        if (myBoard.nerts_count > 1) nerts.innerHTML = nertsBack(myBoard.deck_index);
        const nCard = renderCardEl(myBoard.nerts_top, {
          compact: true,
          playable: hasMove,
          selected: isSel,
          onClick: hasMove ? () => nState.latest.choose('nerts') : null,
        });
        nCard.dataset.nertsSource = 'nerts';
        nCard.dataset.hasMove = hasMove ? '1' : '0';
        nCard.dataset.baseLabel = nCard.getAttribute('aria-label') || '';
        wireNertsCardInput(nCard, myBoard.nerts_top, 'nerts', isSel, hasMove, commitMove, () => nState.latest.choose('nerts'));
        nerts.append(nCard);
        nertsCol.append(nerts);
      } else if (legal.can_call_nerts) {
        const callBtn = document.createElement('button');
        callBtn.type = 'button';
        callBtn.className = 'btn primary nerts-call-btn';
        callBtn.textContent = 'NERTS!';
        callBtn.onclick = () => {
          lockActionButtons(callBtn);
          nState.latest.ctx.sendAction({ action: 'call_nerts' });
        };
        nertsCol.append(callBtn);
      }
      sc.split.append(nertsCol);

      const workGrid = document.createElement('div');
      workGrid.className = 'nerts-work-grid';
      (myBoard.work_piles || []).slice(0, 4).forEach((pile, colIdx) => {
        const col = document.createElement('div');
        col.className = 'nerts-work-col';

        const drop = latest.workDropFor(colIdx);
        const canEverDrop = Boolean(legal.work_moves?.some((option) => option.dest_col === colIdx));
        if (!pile.length) {
          const empty = document.createElement('button');
          empty.type = 'button';
          empty.dataset.emptyWorkCol = String(colIdx);
          empty.className = 'fch-card cascade-top nerts-empty-work'
            + (drop ? ' playable accepts-card' : '');
          empty.disabled = !drop;
          empty.textContent = drop ? 'Here' : '';
          empty.setAttribute(
            'aria-label',
            drop
              ? `Place selected card in empty work column ${colIdx + 1}`
              : `Empty work column ${colIdx + 1}`,
          );
          empty.onclick = () => {
            const curDrop = nState.latest.workDropFor(colIdx);
            if (curDrop) nState.latest.move(curDrop);
          };
          col.append(empty);
        } else {
          const stack = document.createElement('div');
          stack.dataset.workCol = String(colIdx);
          stack.className = 'nerts-work-stack' + (drop ? ' accepts-drop-col nerts-work-accepts' : '');
          stack.onclick = (e) => {
            if (e.target.closest('button:not(:disabled)')) return;
            const curDrop = nState.latest.workDropFor(colIdx);
            if (curDrop) nState.latest.move(curDrop);
          };
          pile.forEach((card, cardIdx) => {
            const countFromHere = pile.length - cardIdx;
            const isBottom = countFromHere === 1;
            const isSel = typeof selectedSource === 'object'
              && selectedSource?.work === colIdx
              && cardIdx >= pile.length - (selectedSource.count || 1);
            const source = { work: colIdx, count: countFromHere };
            const hasMove = hasAnyLegalMove(source, legal);
            const commitMove = isBottom ? unambiguousCommitMove(source, legal, true) : null;
            const isDropTarget = Boolean(drop);
            const needButton = hasMove || (isBottom && canEverDrop);
            const cardEl = renderCardEl(card, {
              displayMode: 'cascadeTop',
              playable: (isDropTarget && isBottom) || (!isDropTarget && hasMove),
              selected: !isDropTarget && isSel,
              onClick: needButton
                ? () => {
                    const curDrop = nState.latest.workDropFor(colIdx);
                    if (curDrop) nState.latest.move(curDrop);
                    else if (hasMove) nState.latest.choose(source);
                  }
                : null,
            });
            cardEl.dataset.workCol = String(colIdx);
            cardEl.dataset.workCount = String(countFromHere);
            cardEl.dataset.isBottom = isBottom ? '1' : '0';
            cardEl.dataset.hasMove = hasMove ? '1' : '0';
            cardEl.dataset.baseLabel = cardEl.getAttribute('aria-label') || '';
            if (cardEl.tagName === 'BUTTON') {
              cardEl.disabled = !(hasMove || (isBottom && isDropTarget));
            }
            wireNertsCardInput(cardEl, card, source, !isDropTarget && isSel, hasMove, commitMove, () => {
              const curDrop = nState.latest.workDropFor(colIdx);
              if (curDrop) nState.latest.move(curDrop);
              else nState.latest.choose(source);
            });
            if (isDropTarget && isBottom) {
              cardEl.classList.remove('nerts-has-move');
              cardEl.classList.add('nerts-work-accepts', 'accepts-card');
            }
            stack.append(cardEl);
          });
          col.append(stack);
        }
        workGrid.append(col);
      });
      sc.split.append(workGrid);
    }
  }

  // Stock + Waste controls — exclude local waste selection so selection never tears down swGroup!
  const wasteCommit = unambiguousCommitMove('waste', legal, true);
  const swSig = JSON.stringify([
    myBoard.stock_count,
    myBoard.waste_count,
    myBoard.waste_fan?.map((c) => c.id),
    myBoard.waste_top?.id ?? null,
    myBoard.stuck_voted,
    stuckVotes,
    players.length,
    Boolean(legal.can_flip_stock),
    Boolean(legal.can_vote_stuck),
    hasAnyLegalMove('waste', legal),
    wasteCommit?.kind ?? 'none',
    wasteCommit?.option?.foundation_index ?? wasteCommit?.option?.dest_col ?? 'none',
  ]);

  if (sc.lastSwSig !== swSig) {
    if (sc.swGroup.querySelector('.pulling')) {
      nState.deferredRerender = true;
    } else {
      sc.lastSwSig = swSig;
      sc.swGroup.replaceChildren();
      sc.swGroup.classList.add('nerts-hand-focus');

      const stockWrap = document.createElement('div');
      stockWrap.className = 'fch-trick-slot nerts-sw-slot';
      const bothEmpty = myBoard.stock_count === 0 && myBoard.waste_count === 0;
      const stLbl = document.createElement('span');
      stLbl.className = 'muted nerts-sw-label';
      stLbl.textContent = myBoard.stock_count > 0
        ? `Stock ${myBoard.stock_count}`
        : (bothEmpty ? 'Empty' : 'Recycle');
      stockWrap.append(stLbl);
      if (myBoard.stock_count > 0) {
        stockWrap.append(renderCardEl(null, {
          back: true,
          compact: true,
          deckIndex: myBoard.deck_index,
          playable: Boolean(legal.can_flip_stock),
          onClick: legal.can_flip_stock ? () => nState.latest.flipStock() : null,
        }));
      } else {
        const rec = document.createElement('button');
        rec.type = 'button';
        rec.className = 'fch-card compact nerts-recycle-slot';
        rec.disabled = bothEmpty || !legal.can_flip_stock;
        rec.textContent = bothEmpty ? '—' : '↻';
        rec.title = bothEmpty ? 'Stock and waste are empty' : 'Recycle waste to stock';
        rec.setAttribute('aria-label', bothEmpty ? 'Stock empty' : 'Recycle waste to stock');
        rec.onclick = (!bothEmpty && legal.can_flip_stock) ? () => nState.latest.flipStock() : null;
        stockWrap.append(rec);
      }
      sc.swGroup.append(stockWrap);

      const wasteWrap = document.createElement('div');
      wasteWrap.className = 'fch-trick-slot nerts-sw-slot';
      const wLbl = document.createElement('span');
      wLbl.className = 'muted nerts-sw-label';
      wLbl.textContent = `Waste ${myBoard.waste_count}`;
      wasteWrap.append(wLbl);

      const fan = document.createElement('div');
      fan.className = 'nerts-waste-fan';
      const wasteCards = myBoard.waste_fan?.length ? myBoard.waste_fan : (myBoard.waste_top ? [myBoard.waste_top] : []);
      if (!wasteCards.length) {
        const empty = document.createElement('div');
        empty.className = 'fch-card compact nerts-empty-waste';
        fan.append(empty);
      } else {
        const wasteHasMove = hasAnyLegalMove('waste', legal);
        wasteCards.forEach((card, idx) => {
          const isTop = idx === wasteCards.length - 1;
          const isSel = isTop && selectedSource === 'waste';
          const el = renderCardEl(card, {
            compact: true,
            playable: isTop && wasteHasMove,
            selected: isSel,
            onClick: isTop && wasteHasMove ? () => nState.latest.choose('waste') : null,
          });
          if (isTop) {
            el.dataset.nertsSource = 'waste';
            el.dataset.hasMove = wasteHasMove ? '1' : '0';
            el.dataset.baseLabel = el.getAttribute('aria-label') || '';
            wireNertsCardInput(el, card, 'waste', isSel, wasteHasMove, wasteCommit, () => nState.latest.choose('waste'));
          }
          fan.append(el);
        });
      }
      wasteWrap.append(fan);
      sc.swGroup.append(wasteWrap);
    }
  }

  // Patch local selection classes & drop targets in place across riverRow, split, and swGroup
  const syncSelectionInPlace = () => {
    const cur = nState.latest;
    const sel = cur.selectedSource;

    const newAceBtn = sc.riverRow.querySelector('[data-new-ace="1"]');
    const ace = cur.foundationMove(null);
    if (newAceBtn) {
      newAceBtn.className = ace ? 'btn primary nerts-new-ace is-ready' : 'btn subtle nerts-new-ace';
      newAceBtn.disabled = !ace;
    }
    for (const fCard of sc.riverRow.querySelectorAll('[data-foundation-index]')) {
      const fIdx = Number(fCard.dataset.foundationIndex);
      const opt = cur.foundationMove(fIdx);
      fCard.classList.toggle('playable', Boolean(opt));
      fCard.classList.toggle('accepts-card', Boolean(opt));
      if (fCard.tagName === 'BUTTON') fCard.disabled = !opt;
    }
    // Peers can play at speed without moving a target under the local pointer.
    // Bring a distant destination into reach only when this player selects a card.
    if (sel && !sameSource(sc.focusSource, sel)) {
      const target = ace ? newAceBtn : sc.riverRow.querySelector('.accepts-card');
      if (target) {
        const row = sc.riverRow.getBoundingClientRect();
        const box = target.getBoundingClientRect();
        if (box.left < row.left) sc.riverRow.scrollLeft += box.left - row.left - 4;
        else if (box.right > row.right) sc.riverRow.scrollLeft += box.right - row.right + 4;
      }
    }
    sc.focusSource = sel;

    const nertsCard = sc.split.querySelector('[data-nerts-source="nerts"]');
    if (nertsCard) {
      const isSel = sel === 'nerts';
      const isPrimed = isSel && nertsCard.classList.contains('has-play-tab');
      nertsCard.classList.toggle('selected', isSel);
      nertsCard.classList.toggle('is-play-primed', isPrimed);
      if (nertsCard.dataset.hasMove === '1') nertsCard.setAttribute('aria-pressed', String(isSel));
      const baseLabel = nertsCard.dataset.baseLabel || '';
      if (baseLabel) {
        nertsCard.setAttribute('aria-label', isPrimed ? `Play ${baseLabel}` : baseLabel);
      }
    }

    for (const emptyBtn of sc.split.querySelectorAll('[data-empty-work-col]')) {
      const colIdx = Number(emptyBtn.dataset.emptyWorkCol);
      const drop = cur.workDropFor(colIdx);
      const hasDrop = Boolean(drop);
      emptyBtn.disabled = !hasDrop;
      emptyBtn.classList.toggle('playable', hasDrop);
      emptyBtn.classList.toggle('accepts-card', hasDrop);
      emptyBtn.textContent = hasDrop ? 'Here' : '';
      emptyBtn.setAttribute(
        'aria-label',
        hasDrop
          ? `Place selected card in empty work column ${colIdx + 1}`
          : `Empty work column ${colIdx + 1}`,
      );
    }

    for (const stack of sc.split.querySelectorAll('.nerts-work-stack[data-work-col]')) {
      const colIdx = Number(stack.dataset.workCol);
      const drop = cur.workDropFor(colIdx);
      const isDropTarget = Boolean(drop);
      stack.classList.toggle('accepts-drop-col', isDropTarget);
      stack.classList.toggle('nerts-work-accepts', isDropTarget);
      for (const cardEl of stack.querySelectorAll('.fch-card[data-work-col]')) {
        const countFromHere = Number(cardEl.dataset.workCount);
        const isBottom = cardEl.dataset.isBottom === '1';
        const hasMove = cardEl.dataset.hasMove === '1';
        const isExactSel = typeof sel === 'object'
          && sel?.work === colIdx
          && countFromHere === (sel.count || 1);
        const isRunSel = typeof sel === 'object'
          && sel?.work === colIdx
          && countFromHere <= (sel.count || 1);
        const isPrimed = !isDropTarget && isExactSel && cardEl.classList.contains('has-play-tab');
        cardEl.classList.toggle('selected', !isDropTarget && isRunSel);
        cardEl.classList.toggle('is-play-primed', isPrimed);
        cardEl.classList.toggle('nerts-has-move', hasMove && !(isDropTarget && isBottom));
        cardEl.classList.toggle('nerts-work-accepts', isDropTarget && isBottom);
        cardEl.classList.toggle('accepts-card', isDropTarget && isBottom);
        cardEl.classList.toggle('playable', (isDropTarget && isBottom) || (!isDropTarget && hasMove));
        if (cardEl.tagName === 'BUTTON') {
          cardEl.disabled = !(hasMove || (isDropTarget && isBottom));
        }
        if (hasMove) cardEl.setAttribute('aria-pressed', String(!isDropTarget && isRunSel));
        const baseLabel = cardEl.dataset.baseLabel || '';
        if (baseLabel) {
          cardEl.setAttribute(
            'aria-label',
            isDropTarget && isBottom
              ? `${baseLabel}, place selected card here`
              : (isPrimed ? `Play ${baseLabel}` : baseLabel),
          );
        }
      }
    }

    const wasteCard = sc.swGroup.querySelector('[data-nerts-source="waste"]');
    if (wasteCard) {
      const isSel = sel === 'waste';
      const isPrimed = isSel && wasteCard.classList.contains('has-play-tab');
      wasteCard.classList.toggle('selected', isSel);
      wasteCard.classList.toggle('is-play-primed', isPrimed);
      if (wasteCard.dataset.hasMove === '1') wasteCard.setAttribute('aria-pressed', String(isSel));
      const baseLabel = wasteCard.dataset.baseLabel || '';
      if (baseLabel) {
        wasteCard.setAttribute('aria-label', isPrimed ? `Play ${baseLabel}` : baseLabel);
      }
    }
  };
  latest.syncSelection = syncSelectionInPlace;
  syncSelectionInPlace();

  animateRiverReflow();
  if (needsSplitRebuild && prevPositions.size > 0) {
    animateHandReflow(sc.split, prevPositions, { duration: 220 });
  }

  if (lostRaceToAnimate) {
    notifyRaceLost(root, sc, nState, lostRaceToAnimate);
  }

  bindRootClear(root, () => {
    if (!nState.pick) return false;
    nState.pick = null;
    if (nState.latest) {
      nState.latest.selectedSource = null;
      nState.latest.syncSelection?.();
    }
    return true;
  });
}
