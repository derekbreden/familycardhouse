// Heirloom Brushed Antique Brass Parlor Medallion, 3D Card Peel/Sweep FX,
// Buoyant Score Chips & Connected Stage 0-5 Choreography for Pitch.

import { pip, roadBack } from './pitch-deck.js';
import {
  SUIT_NAMES,
  suitChipHtml,
  withTextPresentation,
} from './cards.js';
import { prefersReducedMotion } from './hand.js';
import { applyPlayerNameSizing, playerNameSpan } from '../player-name.js';
import { isKeyboardModality } from '../settings.js';
import { cleanSeatLabel, element, escapeHtml, lockActionButtons } from './table.js';
import { createShuffleDeck, unlockShuffleAudio } from './between.js';

export const MEDALLION_EASE = {
  glide: 'cubic-bezier(0.38, 0.04, 0.22, 1.0)',
  cardPlay: 'cubic-bezier(0.22, 0.06, 0.18, 1.0)',
  reveal: 'cubic-bezier(0.28, 0.08, 0.20, 1.0)',
  sweep: 'cubic-bezier(0.45, 0.05, 0.30, 1.0)',
  float: 'cubic-bezier(0.32, 0.04, 0.28, 1.0)',
  verdict: 'cubic-bezier(0.34, 1.18, 0.42, 1.0)',
};

const COMPASS_HTML = `
  <div class="pc-medallion-compass" aria-hidden="true">
    <span class="pc-cp p-n">${pip('spades')}</span>
    <span class="pc-cp p-e">${pip('hearts')}</span>
    <span class="pc-cp p-s">${pip('clubs')}</span>
    <span class="pc-cp p-w">${pip('diamonds')}</span>
  </div>
`;

const signedPoints = (n) => (n < 0 ? '−' + Math.abs(n) : '+' + n);
const countPoints = (n) => n + (n === 1 ? ' point' : ' points');

// ============================================================================
// SHARED CIRCULAR DEAL MEDALLION (Live Lobby #btn-start-game & Game Win .deal-again)
// ============================================================================

export function renderDealMedallionContent(btn, {
  word = 'Deal',
  sub = '',
  ariaLabel = '',
  dealLabel = '',
} = {}) {
  const key = `${word}|${sub}|${ariaLabel}`;
  if (btn.dataset.medallionKey !== key) {
    btn.dataset.medallionKey = key;
    btn.replaceChildren();

    const bezel = element('span', 'pc-medallion-bezel');
    bezel.setAttribute('aria-hidden', 'true');
    const sheen = element('span', 'pc-medallion-sheen');
    sheen.setAttribute('aria-hidden', 'true');
    const enamel = element('span', 'pc-medallion-enamel');
    enamel.innerHTML = COMPASS_HTML;

    const body = element('span', 'pc-deal-medallion-body');
    body.append(element('span', 'pc-deal-word', word));
    if (sub) body.append(element('span', 'pc-deal-sub', sub));
    enamel.append(body);

    btn.append(bezel, sheen, enamel);
  }
  if (ariaLabel) btn.setAttribute('aria-label', ariaLabel);
  if (dealLabel || ariaLabel) btn.dataset.dealLabel = dealLabel || ariaLabel;
}

export function createDealMedallionButton({
  word = 'Deal',
  sub = 'Play again',
  ariaLabel = 'Play again',
  className = 'deal-again',
  reducedMotion = false,
  onClick = null,
} = {}) {
  const btn = document.createElement('button');
  btn.type = 'button';
  btn.className = ('pc-deal-medallion ' + className).trim();
  renderDealMedallionContent(btn, { word, sub, ariaLabel });
  if (onClick) btn.onclick = onClick;
  if (!reducedMotion && !prefersReducedMotion()) {
    requestAnimationFrame(() => {
      if (!btn.isConnected) return;
      btn.classList.add('is-sheening');
      window.setTimeout(() => btn.classList.remove('is-sheening'), 1150);
    });
  }
  return btn;
}

// ============================================================================
// PERSISTENT PER-ROOT PARLOR MEDALLION STATE
// ============================================================================

const medallionStates = new WeakMap();

function getMedallionState(root) {
  let st = medallionStates.get(root);
  if (!st) {
    const el = document.createElement('div');
    el.className = 'pc-medallion is-hidden';
    el.dataset.pose = 'bidding';

    const bezel = element('div', 'pc-medallion-bezel');
    bezel.setAttribute('aria-hidden', 'true');
    const sheen = element('div', 'pc-medallion-sheen');
    sheen.setAttribute('aria-hidden', 'true');
    const enamel = element('div', 'pc-medallion-enamel');

    // Face 1: Dealing Ring (Live House Deck + Gold Pulse Caption)
    const faceDealing = element('div', 'pc-m-face pc-m-face-dealing');
    const deckHost = element('div', 'pc-m-deck-host');
    const dealingCap = element('div', 'pc-m-dealing-caption');
    const pulseDot = element('span', 'pc-m-pulse');
    pulseDot.setAttribute('aria-hidden', 'true');
    const dealingText = element('span', 'pc-m-dealing-text', 'Shuffling…');
    dealingCap.append(pulseDot, dealingText);
    faceDealing.append(deckHost, dealingCap);

    // Face 2: Bidding Auction / Choose Trump
    const faceBidding = element('div', 'pc-m-face pc-m-face-bidding');
    const bidKicker = element('span', 'pc-m-kicker', 'Bidding');
    const bidMain = element('div', 'pc-m-bid-main');
    const bidValue = element('span', 'pc-m-bid-value', 'Open bid');
    const bidHolder = element('span', 'pc-m-bid-holder', '');
    bidMain.append(bidValue, bidHolder);
    const bidDots = element('div', 'pc-m-bid-dots');
    bidDots.setAttribute('aria-hidden', 'true');
    faceBidding.append(bidKicker, bidMain, bidDots);

    // Face 3: Docked Contract Coin (carries .pc-slip & .fch-card-token)
    const faceContract = element('div', 'pc-m-face pc-m-face-contract');

    // Face 4: Scoring Verdict Morph
    const faceVerdict = element('div', 'pc-m-face pc-m-face-verdict');
    const verdictLead = element('span', 'pc-m-v-lead', '');
    const verdictPill = element('span', 'pc-m-v-pill', '');
    faceVerdict.append(verdictLead, verdictPill);

    enamel.append(faceDealing, faceBidding, faceContract, faceVerdict);
    el.append(bezel, sheen, enamel);

    st = {
      el,
      faces: {
        dealing: faceDealing,
        bidding: faceBidding,
        contract: faceContract,
        verdict: faceVerdict,
      },
      nodes: {
        deckHost,
        dealingText,
        bidKicker,
        bidValue,
        bidHolder,
        bidDots,
        verdictLead,
        verdictPill,
      },
      riffleDeck: null,
      pose: null,
      phase: null,
      handId: null,
      prevRect: null,
      prevPose: null,
      prevPhase: null,
      prevHandId: null,
      lastWonPileRect: null,
      runId: 0,
      timers: new Set(),
      rafs: new Set(),
      animations: new Set(),
      cleanupListeners: [],
    };
    medallionStates.set(root, st);
  }
  return st;
}

function clearTimersAndFx(st) {
  st.runId += 1;
  for (const id of st.timers) clearTimeout(id);
  st.timers.clear();
  for (const id of st.rafs) cancelAnimationFrame(id);
  st.rafs.clear();
  for (const fn of st.cleanupListeners) {
    try { fn(); } catch {}
  }
  st.cleanupListeners.length = 0;
  for (const anim of st.animations) {
    try { anim.cancel(); } catch {}
  }
  st.animations.clear();
  if (st.riffleDeck) {
    st.riffleDeck.destroy();
    st.riffleDeck = null;
  }
  st.nodes.deckHost.replaceChildren();
}

function scheduleFor(st, fn, delayMs, expectedRunId) {
  const id = window.setTimeout(() => {
    st.timers.delete(id);
    if (expectedRunId !== st.runId) return;
    fn();
  }, Math.max(0, delayMs));
  st.timers.add(id);
  return id;
}

function unionRect(nodes) {
  let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
  for (const node of nodes) {
    const r = node.getBoundingClientRect();
    if (!r.width || !r.height) continue;
    left = Math.min(left, r.left);
    top = Math.min(top, r.top);
    right = Math.max(right, r.right);
    bottom = Math.max(bottom, r.bottom);
  }
  if (!Number.isFinite(left)) return null;
  return { left, top, right, bottom, width: right - left, height: bottom - top };
}

export function captureMedallionSnapshot(root) {
  const st = medallionStates.get(root);
  if (!st) return;
  const tableEl = root.querySelector('.pitch-surface');
  const tr = tableEl?.getBoundingClientRect();
  st.prevTableW = tr?.width || 0;
  st.prevTableH = tr?.height || 0;
  if (st.el.isConnected && !st.el.classList.contains('is-hidden')) {
    const r = st.el.getBoundingClientRect();
    if (r.width > 0 && r.height > 0) {
      st.prevRect = { left: r.left, top: r.top, width: r.width, height: r.height };
    }
  }
  st.prevPose = st.pose;
  st.prevPhase = st.phase;
  st.prevHandId = st.handId;

  const collected = root.querySelector('.pc-trick.pc-collected');
  if (collected) {
    const wonSpot = collected.querySelector('.pt-won');
    const r = wonSpot ? wonSpot.getBoundingClientRect() : unionRect(collected.querySelectorAll('.pt-spot'));
    if (r && r.width > 0 && r.height > 0) {
      st.lastWonPileRect = { left: r.left, top: r.top, width: r.width, height: r.height };
    }
  }
  clearTimersAndFx(st);
}

export function captureWonPileRect(root, table) {
  const st = medallionStates.get(root);
  if (!st || !table) return;
  const collected = table.querySelector('.pc-trick.pc-collected');
  if (collected) {
    const wonSpot = collected.querySelector('.pt-won');
    const r = wonSpot ? wonSpot.getBoundingClientRect() : unionRect(collected.querySelectorAll('.pt-spot'));
    if (r && r.width > 0 && r.height > 0) {
      st.lastWonPileRect = { left: r.left, top: r.top, width: r.width, height: r.height };
    }
  }
}

export function cleanupMedallion(root) {
  const st = medallionStates.get(root);
  if (!st) return;
  clearTimersAndFx(st);
  st.el.classList.remove('is-lifted', 'is-sheening', 'is-verdict-bloom');
}

function setActiveFace(st, key) {
  for (const [k, node] of Object.entries(st.faces)) {
    node.classList.toggle('is-active', k === key);
  }
}

function ensureRiffleDeck(st) {
  if (!st.riffleDeck) {
    st.riffleDeck = createShuffleDeck({
      deckMode: 'house',
      interactive: false,
      ariaLabel: 'House Deck riffling',
    });
    st.nodes.deckHost.replaceChildren(st.riffleDeck.el);
  }
  return st.riffleDeck;
}

function buildContractSlip(s, ctx, me) {
  const a = s.auction || {};
  const slip = element('div', 'pc-slip');

  const bidderId = a.high_bidder;
  if (bidderId) {
    const whoName = cleanSeatLabel(ctx.seats, bidderId, me);
    const whoWrap = element('span', 'pc-c-who-cell');
    const whoEl = element('span', 'pc-c-who', whoName);
    applyPlayerNameSizing(whoEl, whoName);
    whoWrap.append(whoEl);
    slip.append(whoWrap);
  }

  const bidWrap = element('span', 'pc-c-bid-cell');
  const bidB = element('b', 'pc-c-bid');
  bidB.append(element('span', 'pc-c-bid-num', a.high_bid_moon ? 'Moon' : String(a.high_bid ?? '')));
  if (s.trump) {
    bidB.insertAdjacentHTML('beforeend', pip(s.trump));
    bidB.setAttribute('role', 'img');
    bidB.setAttribute('aria-label', `${a.high_bid_moon ? 'Moon' : 'Bid ' + a.high_bid} ${SUIT_NAMES[s.trump] || s.trump}`);
  }
  bidWrap.append(bidB);
  slip.append(bidWrap);

  if (s.going_alone) {
    const aloneWrap = element('span', 'pc-c-call');
    aloneWrap.append(element('b', '', 'Alone'));
    slip.append(aloneWrap);
  } else if (s.partner_revealed && s.partner_seat) {
    const partner = cleanSeatLabel(ctx.seats, s.partner_seat, me);
    const wrap = element('span', 'pc-c-partner');
    const b = element('b', '', partner);
    applyPlayerNameSizing(b, partner);
    wrap.append(b);
    slip.append(wrap);
  } else if (s.partner_revealed && s.bidding_team?.length > 2) {
    const others = s.bidding_team
      .filter((id) => id !== bidderId)
      .map((id) => cleanSeatLabel(ctx.seats, id, me));
    if (others.length) {
      const wrap = element('span', 'pc-c-partner');
      const partnerText = others.join(' & ');
      const b = element('b', '', partnerText);
      applyPlayerNameSizing(b, partnerText);
      wrap.append(b);
      slip.append(wrap);
    }
  } else if (s.called_partner_label) {
    const lbl = s.called_partner_label;
    const suitMatch = lbl.match(/^([A-Z0-9]+)\s*([♠♥♦♣])\uFE0E?(.*)$/);
    if (suitMatch) {
      const [, rankStr, sym, rest] = suitMatch;
      const suitKey = sym === '♥' ? 'hearts' : sym === '♦' ? 'diamonds' : sym === '♣' ? 'clubs' : 'spades';
      const suitCls = suitKey === 'hearts' ? 'red hearts' : suitKey === 'diamonds' ? 'red diamonds' : suitKey;
      const wrap = element('span', 'pc-c-call ' + suitCls);
      const b = element('b', '');
      const cleanRest = rest ? rest.trim() : '';
      b.innerHTML = suitChipHtml(rankStr, suitKey)
        + (cleanRest ? `<span class="pc-call-note">${escapeHtml(withTextPresentation(cleanRest))}</span>` : '');
      wrap.append(b);
      slip.append(wrap);
    } else {
      const suitCls = lbl.includes('♥') ? 'red hearts'
        : lbl.includes('♦') ? 'red diamonds'
        : lbl.includes('♣') ? 'clubs'
        : lbl.includes('♠') ? 'spades' : '';
      const wrap = element('span', 'pc-c-call ' + suitCls);
      wrap.append(element('b', '', withTextPresentation(lbl)));
      slip.append(wrap);
    }
  }
  return slip;
}

function animateFlipGlide(st, el, fromRect, toRect, {
  durationMs = 1500,
  liftMs = 0,
  easing = MEDALLION_EASE.glide,
  sheen = false,
  reduced = false,
  onDone = null,
} = {}) {
  if (reduced || prefersReducedMotion() || !fromRect || !toRect || !fromRect.width || !toRect.width) {
    onDone?.();
    return null;
  }
  const fromCx = fromRect.left + fromRect.width / 2;
  const fromCy = fromRect.top + fromRect.height / 2;
  const toCx = toRect.left + toRect.width / 2;
  const toCy = toRect.top + toRect.height / 2;
  const dx = fromCx - toCx;
  const dy = fromCy - toCy;
  const rawSx = fromRect.width / toRect.width;
  const rawSy = fromRect.height / toRect.height;

  if (Math.hypot(dx, dy) < 6 && Math.abs(rawSx - 1) < 0.05 && Math.abs(rawSy - 1) < 0.05) {
    onDone?.();
    return null;
  }

  // Avoid extreme aspect-ratio squashing or >1.45x magnification during circle <-> pill morphs.
  let sx = rawSx;
  let sy = rawSy;
  const ratio = Math.max(rawSx / rawSy, rawSy / rawSx);
  if (ratio > 1.65) {
    const u = Math.sqrt(rawSx * rawSy);
    sx = Math.max(u * 0.76, Math.min(u * 1.32, rawSx));
    sy = Math.max(u * 0.76, Math.min(u * 1.32, rawSy));
  }
  sx = Math.max(0.58, Math.min(1.45, sx));
  sy = Math.max(0.58, Math.min(1.45, sy));

  // Preserve any resting CSS transform (e.g., rotate(-2.5deg) on Won tricks) so finish never snaps.
  const baseTransform = getComputedStyle(el).transform;
  const hasRest = Boolean(baseTransform && baseTransform !== 'none');
  const restSuffix = hasRest ? ` ${baseTransform}` : '';
  const restFrame = hasRest ? baseTransform : 'translate(0px, 0px) scale(1, 1)';

  const runId = st.runId;
  const totalMs = liftMs + durationMs;
  const liftOffset = liftMs > 0 ? Math.min(0.25, liftMs / totalMs) : 0;

  if (sheen) triggerMedallionSheenInternal(st, reduced);
  if (liftMs > 0) el.classList.add('is-lifted');
  const prevTransition = el.style.transition;
  el.style.transition = 'none';

  // Per WAAPI spec, easing on a keyframe controls the segment starting AT that keyframe.
  const keyframes = liftMs > 0
    ? [
        {
          transform: `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px) scale(${sx.toFixed(4)}, ${sy.toFixed(4)})${restSuffix}`,
          easing: MEDALLION_EASE.cardPlay,
        },
        {
          transform: `translate(${dx.toFixed(1)}px, ${(dy - 5).toFixed(1)}px) scale(${(sx * 1.045).toFixed(4)}, ${(sy * 1.045).toFixed(4)})${restSuffix}`,
          offset: liftOffset,
          easing,
        },
        {
          transform: restFrame,
          offset: 1,
        },
      ]
    : [
        { transform: `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px) scale(${sx.toFixed(4)}, ${sy.toFixed(4)})${restSuffix}` },
        { transform: restFrame },
      ];

  const anim = el.animate(keyframes, {
    duration: totalMs,
    easing: liftMs > 0 ? 'linear' : easing,
    fill: 'none',
  });
  st.animations.add(anim);
  if (liftMs > 0) {
    scheduleFor(st, () => el.classList.remove('is-lifted'), Math.max(0, totalMs - 140), runId);
  }
  const finish = () => {
    st.animations.delete(anim);
    el.style.transition = prevTransition;
    if (runId !== st.runId) return;
    el.classList.remove('is-lifted');
    onDone?.();
  };
  anim.finished.then(finish, finish);
  return anim;
}

function triggerMedallionSheenInternal(st, reduced = false) {
  if (reduced || prefersReducedMotion()) return;
  const runId = st.runId;
  st.el.classList.remove('is-sheening');
  void st.el.offsetWidth;
  st.el.classList.add('is-sheening');
  scheduleFor(st, () => st.el.classList.remove('is-sheening'), 1150, runId);
}

function buildVerdictLeadHtml(bidderName, contract, trump) {
  const suitSvg = trump ? pip(trump) : '';
  const nameWrap = document.createElement('span');
  nameWrap.className = 'pc-m-v-who';
  nameWrap.append(playerNameSpan(bidderName));
  return `${nameWrap.outerHTML}<span class="pc-m-v-sep" aria-hidden="true">·</span><span class="pc-m-v-contract"><span class="pc-m-v-label">Bid</span><span class="pc-m-v-num">${escapeHtml(String(contract))}</span>${suitSvg}</span>`;
}

function buildVerdictOutcomeHtml(contract, trump, statusWord, { check = false, prefixBid = false } = {}) {
  const suitSvg = trump ? pip(trump) : '';
  const bidPart = prefixBid
    ? `<span class="pc-m-v-label">Bid</span><span class="pc-m-v-num">${escapeHtml(String(contract))}</span>${suitSvg}`
    : `<span class="pc-m-v-num">${escapeHtml(String(contract))}</span>${suitSvg}`;
  const statusPart = statusWord
    ? `<span class="pc-m-v-status">${check ? '<span class="pc-m-v-check" aria-hidden="true">✓\uFE0E</span>' : ''}<span>${escapeHtml(statusWord)}</span></span>`
    : '';
  return `<span class="pc-m-v-contract">${bidPart}</span>${statusPart}`;
}

export function mountParlorMedallion(root, table, {
  view,
  ctx,
  me,
  holding = false,
  partnerStep = false,
  chosenSuit = null,
  motion = true,
  newGame = false,
} = {}) {
  const st = getMedallionState(root);
  const s = view.state || {};
  const phase = view.phase;
  const scoring = phase === 'hand_summary' || phase === 'game_over';
  const a = s.auction || {};
  const seats = s.seats || [];
  const active = view.active_seats || [];
  const myTurn = !scoring && active.includes(me);
  const handId = `${me}:${s.hand_number || 1}:${s.dealer || ''}`;

  // Attach persistent medallion + FX layer directly inside .pitch-surface
  const fxLayer = element('div', 'pc-fx-layer');
  fxLayer.setAttribute('aria-hidden', 'true');
  table.append(st.el, fxLayer);

  const effectiveMotion = Boolean(motion) && !prefersReducedMotion() && !ctx.prefs?.reduced_motion;

  if (newGame) {
    st.prevRect = null;
    st.prevPose = null;
    st.prevPhase = null;
    st.prevHandId = null;
    st.lastWonPileRect = null;
  } else if (st.prevHandId && st.prevHandId !== handId) {
    st.lastWonPileRect = null;
  }

  st.el.classList.remove('is-lifted', 'is-sheening', 'is-verdict-bloom', 'is-compact');
  st.el.removeAttribute('data-verdict');

  let targetPose = 'hidden';
  if (phase === 'cut') {
    targetPose = 'hidden';
  } else if (phase === 'auction') {
    targetPose = 'bidding';
  } else if (phase === 'choose_trump' || phase === 'choose_trump_and_partner') {
    targetPose = myTurn ? 'choosing-me' : 'choosing-wait';
  } else if (phase === 'kitty' || phase === 'exchange' || phase === 'play' || holding) {
    targetPose = 'playing';
  } else if (scoring) {
    targetPose = 'scoring';
  }

  st.pose = targetPose;
  st.phase = phase;
  st.handId = handId;

  function renderBiddingFace() {
    setActiveFace(st, 'bidding');
    st.faces.contract.replaceChildren();
    const { bidKicker, bidValue, bidHolder, bidDots } = st.nodes;
    const isChoose = phase === 'choose_trump' || phase === 'choose_trump_and_partner';
    if (isChoose) {
      const bidderId = a.high_bidder || active[0];
      const bidderName = bidderId ? cleanSeatLabel(ctx.seats, bidderId, me) : '';
      const bidTxt = a.high_bid_moon ? 'Moon' : `Bid ${a.high_bid ?? ''}`;
      bidKicker.textContent = partnerStep ? 'Call' : 'Trump';
      bidValue.innerHTML = chosenSuit
        ? `<span class="pc-m-bid-txt">${escapeHtml(bidTxt)}</span>${pip(chosenSuit)}`
        : escapeHtml(bidTxt);
      bidHolder.replaceChildren();
      if (!myTurn && bidderName) {
        const sep = element('span', 'pc-m-bid-sep', '·');
        sep.setAttribute('aria-hidden', 'true');
        bidHolder.append(sep, playerNameSpan(bidderName));
      }
      bidDots.replaceChildren();
      return;
    }

    bidKicker.textContent = 'Bidding';
    bidHolder.replaceChildren();
    if (a.high_bidder) {
      const holderName = cleanSeatLabel(ctx.seats, a.high_bidder, me);
      bidValue.textContent = a.high_bid_moon ? 'Moon' : `High ${a.high_bid}`;
      const sep = element('span', 'pc-m-bid-sep', '·');
      sep.setAttribute('aria-hidden', 'true');
      bidHolder.append(sep, playerNameSpan(holderName));
    } else {
      bidValue.textContent = 'Open bid';
      if (s.stock_count) {
        const sep = element('span', 'pc-m-bid-sep', '·');
        sep.setAttribute('aria-hidden', 'true');
        bidHolder.append(sep, element('span', 'pc-m-bid-meta', `${s.stock_count} in kitty`));
      }
    }

    // Clockwise auction dots starting left of dealer
    bidDots.replaceChildren();
    const dealerIdx = seats.indexOf(s.dealer);
    const order = dealerIdx >= 0
      ? [...seats.slice(dealerIdx + 1), ...seats.slice(0, dealerIdx + 1)]
      : seats;
    const acted = new Set((a.history || []).map((e) => e.seat || e.seat_id));
    const curSeat = active[0];
    for (const sid of order) {
      const dot = element('span', 'pc-m-bid-dot');
      if (sid === curSeat) dot.classList.add('is-now');
      else if (acted.has(sid)) dot.classList.add('is-done');
      bidDots.append(dot);
    }
  }

  function renderContractFace() {
    setActiveFace(st, 'contract');
    st.faces.contract.replaceChildren(buildContractSlip(s, ctx, me));
  }

  function renderVerdictFace() {
    setActiveFace(st, 'verdict');
    st.faces.contract.replaceChildren();
    const ledger = s.last_ledger;
    if (!ledger) return;
    const bidderName = cleanSeatLabel(ctx.seats, ledger.high_bidder, me);
    const contract = ledger.bid_moon ? 'Moon' : String(ledger.bid_amount);
    const delta = ledger.score_deltas?.[ledger.high_bidder] ?? 0;
    st.nodes.verdictLead.innerHTML = buildVerdictLeadHtml(bidderName, contract, ledger.trump);
    st.nodes.verdictPill.textContent = (ledger.bid_made ? 'Made ' : 'Set ') + signedPoints(delta);
    st.el.dataset.verdict = ledger.bid_made ? 'made' : 'set';
  }

  if (targetPose === 'hidden') {
    st.el.classList.add('is-hidden');
    st.faces.contract.replaceChildren();
  } else {
    st.el.classList.remove('is-hidden');
    st.el.dataset.pose = targetPose;
    if (targetPose === 'bidding' || targetPose === 'choosing-wait' || targetPose === 'choosing-me') {
      renderBiddingFace();
    } else if (targetPose === 'playing') {
      renderContractFace();
    } else if (targetPose === 'scoring') {
      renderVerdictFace();
    }
  }

  let currentBox = null;
  let hasRunGlide = false;
  let isDealingRing = false;

  function placeRect(box, { pose = st.pose, compact = false } = {}) {
    if (!box) return;
    currentBox = box;
    st.el.dataset.pose = pose;
    st.el.classList.toggle('is-compact', Boolean(compact));
    st.el.style.left = `${box.left.toFixed(1)}px`;
    st.el.style.top = `${box.top.toFixed(1)}px`;
    st.el.style.width = `${Math.round(box.width)}px`;
    st.el.style.height = `${Math.round(box.height)}px`;
    st.el.style.borderRadius = box.radius || '999px';
  }

  function measureContractSize(maxW = 246) {
    const slip = st.faces.contract.querySelector('.pc-slip');
    if (!slip) return { width: 140, height: 36 };
    // scrollWidth reads intrinsic unscaled layout width, immune to WAAPI scale() and absolute-face sizing.
    const rawW = slip.scrollWidth || slip.offsetWidth || 100;
    const width = Math.max(108, Math.min(maxW, Math.ceil(rawW + 28)));
    return { width, height: 36 };
  }

  function startDealing(seatCount, dealMs) {
    isDealingRing = true;
    st.pose = 'dealing';
    st.el.classList.remove('is-hidden', 'is-compact');
    st.el.dataset.pose = 'dealing';
    setActiveFace(st, 'dealing');
    st.nodes.dealingText.textContent = 'Shuffling…';
    const deck = ensureRiffleDeck(st);
    const runId = st.runId;

    const field = table.querySelector('.pc-field') || table;
    const fr = field.getBoundingClientRect();
    const tr = table.getBoundingClientRect();
    const trayTop = parseFloat(getComputedStyle(table).getPropertyValue('--tray-top')) || 110;
    const trayBottom = parseFloat(getComputedStyle(table).getPropertyValue('--tray-bottom')) || 42;
    const laneH = Math.max(108, fr.height - trayTop - trayBottom - 4);
    const ringSize = Math.round(Math.max(116, Math.min(176, fr.width * 0.42, laneH * 0.98)));
    const centerMidY = trayTop + laneH / 2 + 2;
    placeRect({
      left: fr.left - tr.left + (fr.width - ringSize) / 2,
      top: fr.top - tr.top + Math.max(trayTop + 2, centerMidY - ringSize / 2),
      width: ringSize,
      height: ringSize,
      radius: '999px',
    }, { pose: 'dealing' });

    // Size inner riffle deck proportionally in layout (avoid transform:scale leaving oversized dead margins)
    const deckH = Math.round(Math.max(38, Math.min(72, ringSize * 0.38)));
    const deckW = Math.round(deckH * (56 / 78));
    st.el.style.setProperty('--ring-deck-w', `${deckW}px`);
    st.el.style.setProperty('--ring-deck-h', `${deckH}px`);
    st.el.classList.toggle('is-small-ring', ringSize < 146);
    st.nodes.deckHost.style.transform = '';

    triggerMedallionSheenInternal(st, !effectiveMotion);
    if (effectiveMotion) {
      deck.triggerShuffle({ passes: 1, durationMs: Math.min(680, Math.round(dealMs * 0.34)) });
    }
    scheduleFor(st, () => {
      st.nodes.dealingText.textContent = `Dealing ${seatCount} hands`;
    }, Math.min(480, Math.round(dealMs * 0.24)), runId);
  }

  function finishDealing(repositionToBidding, { instant = false } = {}) {
    if (!isDealingRing) return;
    isDealingRing = false;
    const fromRect = st.el.getBoundingClientRect();
    if (st.riffleDeck) {
      st.riffleDeck.destroy();
      st.riffleDeck = null;
    }
    st.nodes.deckHost.replaceChildren();
    st.nodes.deckHost.style.transform = '';
    st.pose = targetPose;
    if (targetPose === 'bidding' || targetPose === 'choosing-wait' || targetPose === 'choosing-me') {
      renderBiddingFace();
    } else if (targetPose === 'playing') {
      renderContractFace();
    }
    repositionToBidding?.();
    if (!instant && effectiveMotion && fromRect.width > 0) {
      const toRect = st.el.getBoundingClientRect();
      animateFlipGlide(st, st.el, fromRect, toRect, {
        durationMs: 820,
        easing: MEDALLION_EASE.glide,
        sheen: true,
        reduced: !effectiveMotion,
      });
    }
  }

  function getDeckCenter() {
    const deckStack = st.nodes.deckHost.querySelector('.fch-deck-stack');
    const r = (deckStack && deckStack.getBoundingClientRect().width > 0)
      ? deckStack.getBoundingClientRect()
      : st.el.getBoundingClientRect();
    return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
  }

  function runPendingGlide() {
    if (hasRunGlide || isDealingRing || !effectiveMotion || newGame || targetPose === 'hidden' || targetPose === 'scoring') return;
    hasRunGlide = true;
    const tr = table.getBoundingClientRect();
    const sameViewport = st.prevTableW > 0 && Math.abs(st.prevTableW - tr.width) < 4 && Math.abs(st.prevTableH - tr.height) < 4;
    const sameHand = st.prevHandId === handId;
    if (!sameViewport || !sameHand || !st.prevRect || !st.prevPose) return;

    const toRect = st.el.getBoundingClientRect();
    if (!toRect.width || !toRect.height) return;

    const wasAuctionOrChoose = st.prevPose === 'bidding' || st.prevPose === 'choosing-wait' || st.prevPose === 'choosing-me';
    const isNowPlaying = targetPose === 'playing';
    if (wasAuctionOrChoose && isNowPlaying) {
      // Stage 2 -> Stage 3: 200ms lift + brass sheen -> 1650ms slow connected glide to winning bidder's chair!
      animateFlipGlide(st, st.el, st.prevRect, toRect, {
        liftMs: 200,
        durationMs: 1650,
        easing: MEDALLION_EASE.glide,
        sheen: true,
        reduced: !effectiveMotion,
      });
      return;
    }

    if (st.prevPose !== targetPose) {
      animateFlipGlide(st, st.el, st.prevRect, toRect, {
        durationMs: 560,
        easing: MEDALLION_EASE.glide,
        sheen: true,
        reduced: !effectiveMotion,
      });
      return;
    }

    // Same pose (e.g., playing medallion smoothly sliding when tight/dock changes on resize)
    const dist = Math.hypot(
      (st.prevRect.left + st.prevRect.width / 2) - (toRect.left + toRect.width / 2),
      (st.prevRect.top + st.prevRect.height / 2) - (toRect.top + toRect.height / 2),
    );
    if (dist > 16) {
      animateFlipGlide(st, st.el, st.prevRect, toRect, {
        durationMs: 360,
        easing: MEDALLION_EASE.glide,
        reduced: !effectiveMotion,
      });
    }
  }

  return {
    el: st.el,
    fxLayer,
    state: st,
    get isDealing() { return isDealingRing; },
    get pose() { return isDealingRing ? 'dealing' : (st.pose || targetPose); },
    placeRect,
    measureContractSize,
    startDealing,
    finishDealing,
    getDeckCenter,
    runPendingGlide,
    triggerSheen: () => triggerMedallionSheenInternal(st, !effectiveMotion),
    updateSuitPreview(nextSuit) {
      chosenSuit = nextSuit;
      if (targetPose === 'choosing-me') renderBiddingFace();
    },
    setScoringPreview(bidderName, contract, trump, text) {
      st.pose = 'scoring';
      st.el.dataset.pose = 'scoring';
      st.el.classList.remove('is-hidden', 'is-compact');
      setActiveFace(st, 'verdict');
      st.el.removeAttribute('data-verdict');
      st.nodes.verdictLead.innerHTML = buildVerdictLeadHtml(bidderName, contract, trump);
      st.nodes.verdictPill.textContent = text;
    },
    setVerdict(verdict, leadHtml, pillText, { bloom = false } = {}) {
      st.pose = 'scoring';
      st.el.dataset.pose = 'scoring';
      st.el.classList.remove('is-hidden', 'is-compact');
      setActiveFace(st, 'verdict');
      if (verdict) st.el.dataset.verdict = verdict;
      else st.el.removeAttribute('data-verdict');
      if (leadHtml != null) st.nodes.verdictLead.innerHTML = leadHtml;
      if (pillText != null) st.nodes.verdictPill.textContent = pillText;
      if (bloom && effectiveMotion) {
        const runId = st.runId;
        st.el.classList.remove('is-verdict-bloom');
        void st.el.offsetWidth;
        st.el.classList.add('is-verdict-bloom');
        triggerMedallionSheenInternal(st, !effectiveMotion);
        scheduleFor(st, () => st.el.classList.remove('is-verdict-bloom'), 680, runId);
      }
    },
    enterDealerRingForNextHand(nextHandNum, quick, onRiffleDone) {
      isDealingRing = true;
      const runId = st.runId;
      const fromRect = st.el.getBoundingClientRect();
      st.el.removeAttribute('data-verdict');
      st.el.classList.remove('is-compact');
      st.pose = 'dealing';
      st.el.dataset.pose = 'dealing';
      setActiveFace(st, 'dealing');
      st.nodes.dealingText.textContent = `Shuffling · Hand ${nextHandNum}`;
      const deck = ensureRiffleDeck(st);

      const field = table.querySelector('.pc-field') || table;
      const fr = field.getBoundingClientRect();
      const tr = table.getBoundingClientRect();
      const trayTop = parseFloat(getComputedStyle(table).getPropertyValue('--tray-top')) || 110;
      const trayBottom = parseFloat(getComputedStyle(table).getPropertyValue('--tray-bottom')) || 28;
      const laneH = Math.max(108, fr.height - trayTop - trayBottom - 4);
      const ringSize = Math.round(Math.max(116, Math.min(176, fr.width * 0.42, laneH * 0.98)));
      const centerMidY = trayTop + laneH / 2 + 2;
      placeRect({
        left: fr.left - tr.left + (fr.width - ringSize) / 2,
        top: fr.top - tr.top + Math.max(trayTop + 4, centerMidY - ringSize / 2),
        width: ringSize,
        height: ringSize,
        radius: '999px',
      }, { pose: 'dealing' });

      const deckH = Math.round(Math.max(38, Math.min(72, ringSize * 0.38)));
      const deckW = Math.round(deckH * (56 / 78));
      st.el.style.setProperty('--ring-deck-w', `${deckW}px`);
      st.el.style.setProperty('--ring-deck-h', `${deckH}px`);
      st.el.classList.toggle('is-small-ring', ringSize < 146);
      st.nodes.deckHost.style.transform = '';

      if (!effectiveMotion) {
        st.nodes.dealingText.textContent = `Dealing Hand ${nextHandNum}`;
        scheduleFor(st, () => onRiffleDone?.(), 140, runId);
        return;
      }

      const toRect = st.el.getBoundingClientRect();
      const glideDur = quick ? 560 : 880;
      const riffleDur = quick ? 620 : 940;
      animateFlipGlide(st, st.el, fromRect, toRect, {
        liftMs: 140,
        durationMs: glideDur,
        easing: MEDALLION_EASE.glide,
        sheen: true,
        reduced: !effectiveMotion,
      });

      scheduleFor(st, () => {
        if (!table.isConnected || runId !== st.runId) return;
        deck.triggerShuffle({
          passes: 1,
          durationMs: riffleDur,
          onComplete: () => {
            if (runId !== st.runId || !table.isConnected) return;
            st.nodes.dealingText.textContent = `Dealing Hand ${nextHandNum}`;
            scheduleFor(st, () => onRiffleDone?.(), 140, runId);
          },
        });
      }, Math.round(glideDur * 0.62), runId);
    },
  };
}

// ============================================================================
// WON TRICKS PACKET + STAGE 4/5 BUOYANT CHIPS & 3D CARD FLIGHTS
// ============================================================================

export function createWonTricksPile({
  interactive = false,
  caption = 'Won tricks',
  ariaLabel = 'Won tricks',
  showProgress = false,
  extraClass = '',
  onTap = null,
} = {}) {
  const wrap = element('div', 'pc-won-pile-wrap' + (interactive ? ' is-interactive' : ''));
  const pile = document.createElement(interactive ? 'button' : 'div');
  if (interactive) pile.type = 'button';
  else pile.setAttribute('role', 'img');
  pile.className = ('pc-won-pile ' + extraClass).trim();
  pile.setAttribute('aria-label', ariaLabel);

  for (let i = 0; i < 3; i++) {
    const c = element('span', 'pc-won-pile-card');
    c.setAttribute('aria-hidden', 'true');
    c.innerHTML = roadBack;
    pile.append(c);
  }
  if (interactive && onTap) {
    pile.onclick = () => {
      if (pile.disabled || pile.dataset.pending === 'true') return;
      unlockShuffleAudio();
      onTap(pile);
    };
  }

  const capEl = element('span', 'pc-won-pile-caption', caption);
  if (interactive) {
    capEl.addEventListener('click', () => {
      if (!pile.disabled && pile.dataset.pending !== 'true') pile.click();
    });
  }
  wrap.append(pile, capEl);

  let fillEl = null;
  if (showProgress) {
    const track = element('div', 'pc-won-pile-progress');
    track.setAttribute('aria-hidden', 'true');
    fillEl = element('div', 'pc-won-pile-progress-fill');
    track.append(fillEl);
    wrap.append(track);
  }
  return { wrap, pile, capEl, fillEl };
}

export function tickChairScore(table, seatId, nextValue, delta, { isWinner = false, reduced = false } = {}) {
  if (!table || !seatId) return;
  const badge = table.querySelector(`.pc-chair-score[data-score-seat="${CSS.escape(seatId)}"]`);
  if (!badge) return;
  badge.textContent = String(nextValue);
  badge.setAttribute('aria-label', 'Score ' + nextValue);
  if (isWinner) badge.classList.add('is-winner');
  const chair = badge.closest('.pc-chair');
  if (delta !== 0) {
    chair?.classList.remove('is-score-gain', 'is-score-set');
    chair?.classList.add(delta > 0 ? 'is-score-gain' : 'is-score-set');
    if (!reduced && !prefersReducedMotion()) {
      const cls = delta > 0 ? 'tick-up' : 'tick-down';
      badge.classList.remove('tick-up', 'tick-down');
      void badge.offsetWidth;
      badge.classList.add(cls);
      window.setTimeout(() => {
        badge.classList.remove('tick-up', 'tick-down');
      }, 520);
    }
  }
}

function flyCard3D(st, fxLayer, table, {
  frontNode = null,
  fromRect,
  toRect,
  flipFrom = 180,
  flipTo = 0,
  durationMs = 620,
  easing = MEDALLION_EASE.reveal,
  reduced = false,
  onArrive = null,
} = {}) {
  if (!fromRect || !toRect || !fromRect.width || !toRect.width || reduced || prefersReducedMotion()) {
    onArrive?.();
    return null;
  }
  const runId = st.runId;
  const tr = table.getBoundingClientRect();
  const w = Math.max(28, toRect.width);
  const h = Math.max(40, toRect.height);

  const card = element('div', 'pc-phys-card');
  card.style.width = `${w}px`;
  card.style.height = `${h}px`;
  card.style.left = `${(toRect.left - tr.left).toFixed(1)}px`;
  card.style.top = `${(toRect.top - tr.top).toFixed(1)}px`;

  const flipper = element('div', 'pc-phys-flipper');
  const frontSide = element('div', 'pc-phys-side is-front');
  if (frontNode) frontSide.append(frontNode.cloneNode(true));
  else frontSide.innerHTML = roadBack;
  const backSide = element('div', 'pc-phys-side is-back');
  backSide.innerHTML = roadBack;
  flipper.append(frontSide, backSide);
  card.append(flipper);
  fxLayer.append(card);

  const fromCx = fromRect.left + fromRect.width / 2;
  const fromCy = fromRect.top + fromRect.height / 2;
  const toCx = toRect.left + toRect.width / 2;
  const toCy = toRect.top + toRect.height / 2;
  const dx = fromCx - toCx;
  const dy = fromCy - toCy;
  const sx = fromRect.width / w;
  const sy = fromRect.height / h;

  const moveAnim = card.animate(
    [
      { transform: `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px) rotate(-4deg) scale(${sx.toFixed(3)}, ${sy.toFixed(3)})` },
      { transform: `translate(${(dx * 0.45).toFixed(1)}px, ${(dy * 0.45 - 18).toFixed(1)}px) rotate(1deg) scale(${((sx + 1) * 0.52).toFixed(3)}, ${((sy + 1) * 0.52).toFixed(3)})`, offset: 0.48 },
      { transform: 'translate(0px, 0px) rotate(0deg) scale(1, 1)' },
    ],
    { duration: durationMs, easing, fill: 'forwards' },
  );

  const flipAnim = flipper.animate(
    [
      { transform: `rotateY(${flipFrom}deg)` },
      { transform: `rotateY(${flipFrom}deg)`, offset: 0.16 },
      { transform: `rotateY(${flipTo}deg)`, offset: 0.78 },
      { transform: `rotateY(${flipTo}deg)` },
    ],
    { duration: durationMs, easing: 'ease-in-out', fill: 'forwards' },
  );

  st.animations.add(moveAnim);
  st.animations.add(flipAnim);

  const finish = () => {
    st.animations.delete(moveAnim);
    st.animations.delete(flipAnim);
    card.remove();
    if (runId !== st.runId) return;
    onArrive?.();
  };
  moveAnim.finished.then(finish, finish);
  return moveAnim;
}

function launchScoreChips(st, fxLayer, table, {
  fromEl,
  seatIds,
  text,
  variant = 'plus1',
  delta = 0,
  runningScores,
  winnerSeats,
  durationMs = 1500,
  staggerMs = 90,
  reduced = false,
} = {}) {
  if (!fromEl || !seatIds?.length || !table.isConnected) return;
  const runId = st.runId;
  const isReduced = reduced || prefersReducedMotion();

  if (isReduced) {
    if (delta !== 0) {
      for (const sid of seatIds) {
        runningScores[sid] = (runningScores[sid] ?? 0) + delta;
        tickChairScore(table, sid, runningScores[sid], delta, { isWinner: winnerSeats.has(sid), reduced: true });
      }
    }
    return;
  }

  const tr = table.getBoundingClientRect();
  const originRect = fromEl.getBoundingClientRect();
  if (!originRect.width) return;
  const ox = originRect.left - tr.left + originRect.width / 2;
  const oy = originRect.top - tr.top + originRect.height / 2;

  seatIds.forEach((sid, idx) => {
    scheduleFor(st, () => {
      if (!table.isConnected || runId !== st.runId) return;
      const badge = table.querySelector(`.pc-chair-score[data-score-seat="${CSS.escape(sid)}"]`);
      if (!badge) return;
      const br = badge.getBoundingClientRect();
      const rawDx = br.left - tr.left + br.width / 2;
      const dx = Math.max(46, Math.min(tr.width - 46, rawDx));
      const dy = Math.max(24, br.top - tr.top + br.height / 2);

      const chip = element('span', `pc-float-chip is-${variant}`, text);
      fxLayer.append(chip);

      // Gentle buoyant arc: glide horizontally across open felt before rising cleanly into target score pill
      const midX = ox + (dx - ox) * 0.58;
      const midY = oy + (dy - oy) * 0.34;
      const endY = dy - 18;

      const anim = chip.animate(
        [
          { transform: `translate3d(${ox.toFixed(1)}px, ${oy.toFixed(1)}px, 0) translate(-50%, -50%) scale(0.76)`, opacity: 0 },
          { transform: `translate3d(${(ox + (dx - ox) * 0.12).toFixed(1)}px, ${(oy + (dy - oy) * 0.06).toFixed(1)}px, 0) translate(-50%, -50%) scale(1.06)`, opacity: 1, offset: 0.12 },
          { transform: `translate3d(${midX.toFixed(1)}px, ${midY.toFixed(1)}px, 0) translate(-50%, -50%) scale(1.04)`, opacity: 1, offset: 0.52 },
          { transform: `translate3d(${dx.toFixed(1)}px, ${dy.toFixed(1)}px, 0) translate(-50%, -50%) scale(1.04)`, opacity: 1, offset: 0.78 },
          { transform: `translate3d(${dx.toFixed(1)}px, ${endY.toFixed(1)}px, 0) translate(-50%, -50%) scale(0.86)`, opacity: 0, offset: 1 },
        ],
        { duration: durationMs, easing: MEDALLION_EASE.float, fill: 'forwards' },
      );
      st.animations.add(anim);

      if (delta !== 0) {
        scheduleFor(st, () => {
          if (!table.isConnected || runId !== st.runId) return;
          runningScores[sid] = (runningScores[sid] ?? 0) + delta;
          tickChairScore(table, sid, runningScores[sid], delta, { isWinner: winnerSeats.has(sid) });
        }, Math.round(durationMs * 0.74), runId);
      }

      const done = () => {
        st.animations.delete(anim);
        chip.remove();
      };
      anim.finished.then(done, done);
    }, idx * staggerMs, runId);
  });
}

// ============================================================================
// STAGE 4 SCORING CONVERGENCE, COUNT-ALONG, VERDICT & STAGE 5 AUTO-ADVANCE
// ============================================================================

export function runScoringSequence(root, table, {
  view,
  ctx,
  me,
  medallion,
  summaryStack,
  scoringMat,
  wonPileCtrl,
  sides,
  countStartDelayMs = null,
  fresh = false,
  handsDown = false,
  canNextHand = false,
  nextHandNum = 2,
  nextLabel = '',
  shouldLeadAdvance = true,
  onAdvance = null,
} = {}) {
  const st = medallion.state;
  const fxLayer = medallion.fxLayer;
  const runId = st.runId;
  const motion = !prefersReducedMotion() && !ctx.prefs?.reduced_motion;
  const s = view.state || {};
  const ledger = s.last_ledger;
  if (!ledger) return;

  const syncSlot = () => {
    if (!table.isConnected || !scoringMat.isConnected || medallion.isDealing) return;
    const slot = scoringMat.querySelector('.pc-medallion-slot[data-slot="scoring"]');
    if (!slot || !slot.offsetWidth) return;
    const tr = table.getBoundingClientRect();
    const sr = slot.getBoundingClientRect();
    medallion.placeRect({
      left: sr.left - tr.left,
      top: sr.top - tr.top,
      width: sr.width,
      height: sr.height,
      radius: '999px',
    }, { pose: 'scoring' });
  };
  syncSlot();
  if (typeof ResizeObserver === 'function') {
    const ro = new ResizeObserver(syncSlot);
    ro.observe(scoringMat);
    st.cleanupListeners.push(() => ro.disconnect());
  }
  const scrollHost = scoringMat.closest('.pc-center');
  if (scrollHost) {
    scrollHost.addEventListener('scroll', syncSlot, { passive: true });
    st.cleanupListeners.push(() => scrollHost.removeEventListener('scroll', syncSlot));
  }

  const bidder = ledger.high_bidder;
  const bidderName = cleanSeatLabel(ctx.seats, bidder, me);
  const contract = ledger.bid_moon ? 'Moon' : String(ledger.bid_amount);
  const bidDelta = ledger.score_deltas?.[bidder] ?? 0;
  const bidMade = Boolean(ledger.bid_made);
  const seatList = s.seats || [];
  const winnerSeats = new Set();
  if (s.winner) {
    const fixed = seatList.length === 4 || seatList.length === 6;
    const pairs = seatList.length === 6 && s.rules?.six_player_teams === '2v2v2';
    const wIdx = seatList.indexOf(s.winner);
    if (fixed && wIdx >= 0) {
      const mod = pairs ? 3 : 2;
      seatList.forEach((sid, idx) => {
        if (idx % mod === wIdx % mod) winnerSeats.add(sid);
      });
    } else {
      winnerSeats.add(s.winner);
    }
  }

  // Final settled scores and pre-hand scores for live chair ticking
  const finalScores = {};
  const preScores = {};
  for (const sid of seatList) {
    const cum = ledger.cumulative_scores?.[sid] ?? view.scores?.[sid] ?? 0;
    const d = ledger.score_deltas?.[sid] ?? 0;
    finalScores[sid] = cum;
    preScores[sid] = cum - d;
  }

  const allGroups = [...scoringMat.querySelectorAll('.pitch-felt-group')];
  const groupData = allGroups.map((groupEl, idx) => ({
    el: groupEl,
    side: sides[idx],
    labelEl: groupEl.querySelector('.pitch-felt-line b'),
    settledLabel: groupEl.querySelector('.pitch-felt-line b')?.textContent || '',
    chips: [...groupEl.querySelectorAll('.pitch-point-chip')],
  }));

  const runningMarks = [...scoringMat.querySelectorAll('.pitch-point-chip[data-running]')];
  const shouldAnimateCount = motion && countStartDelayMs != null && runningMarks.length > 0;

  let settleStartAfterMs = 0;

  if (shouldAnimateCount) {
    // Initialize chair badges to pre-hand totals so buoyant chips tick them live!
    const liveScores = { ...preScores };
    for (const sid of seatList) {
      const badge = table.querySelector(`.pc-chair-score[data-score-seat="${CSS.escape(sid)}"]`);
      if (badge) {
        badge.textContent = String(preScores[sid]);
        badge.setAttribute('aria-label', 'Score ' + preScores[sid]);
        badge.classList.remove('is-winner');
      }
    }

    // Set initial medallion counter ("0 / 7")
    const bidTargetLabel = ledger.bid_moon ? 'Moon' : String(ledger.bid_amount);
    medallion.setScoringPreview(bidderName, contract, ledger.trump, `0 / ${bidTargetLabel}`);

    // Dual Convergence: Medallion (from docked chair) + Won tricks (from swept trick) lift & glide together!
    const tr = table.getBoundingClientRect();
    const sameViewport = st.prevTableW > 0 && Math.abs(st.prevTableW - tr.width) < 4 && Math.abs(st.prevTableH - tr.height) < 4;
    const convergeDur = handsDown ? 920 : 1480;
    const liftMs = handsDown ? 120 : 200;
    if (sameViewport && st.prevRect && (st.prevPose === 'playing' || st.prevPose === 'bidding')) {
      const toMed = medallion.el.getBoundingClientRect();
      animateFlipGlide(st, medallion.el, st.prevRect, toMed, {
        liftMs,
        durationMs: convergeDur,
        easing: MEDALLION_EASE.glide,
        sheen: true,
        reduced: !motion,
      });
    }
    if (sameViewport && wonPileCtrl?.pile && st.lastWonPileRect) {
      const toPile = wonPileCtrl.pile.getBoundingClientRect();
      animateFlipGlide(st, wonPileCtrl.pile, st.lastWonPileRect, toPile, {
        liftMs,
        durationMs: convergeDur,
        easing: MEDALLION_EASE.glide,
        reduced: !motion,
      });
    }

    // Peel point cards face-up directly OUT OF converged Won tricks (when !handsDown so declare:true stays immediate!)
    const allChips = groupData.flatMap((g) => g.chips);
    const baseDelay = Math.max(0, countStartDelayMs);
    const interval = 820;

    if (!handsDown && wonPileCtrl?.pile && allChips.length > 0) {
      const peelStart = Math.min(baseDelay - 520, liftMs + convergeDur - 120);
      if (peelStart >= 120) {
        const peelStagger = Math.min(115, Math.max(55, Math.floor((baseDelay - peelStart - 420) / Math.max(1, allChips.length))));
        const peelDur = Math.min(620, Math.max(380, baseDelay - peelStart - (allChips.length - 1) * peelStagger - 60));
        allChips.forEach((chip, i) => {
          chip.style.visibility = 'hidden';
          scheduleFor(st, () => {
            if (!table.isConnected || runId !== st.runId) return;
            const pileRect = wonPileCtrl.pile.getBoundingClientRect();
            const destRect = chip.querySelector('.pitch-mark-face')?.getBoundingClientRect() || chip.getBoundingClientRect();
            const faceNode = chip.querySelector('.pitch-mark-face');
            flyCard3D(st, fxLayer, table, {
              frontNode: faceNode,
              fromRect: pileRect,
              toRect: destRect,
              flipFrom: 180,
              flipTo: 0,
              durationMs: peelDur,
              easing: MEDALLION_EASE.reveal,
              reduced: !motion,
              onArrive: () => {
                chip.style.visibility = '';
              },
            });
          }, peelStart + i * peelStagger, runId);
        });
      }
    }

    // Build sequential timeline across all sides while preserving WAAPI translate + filter:none on every [data-running] face!
    let stepIndex = 0;
    let runningBidPts = 0;

    for (let gIdx = 0; gIdx < groupData.length; gIdx++) {
      const g = groupData[gIdx];
      const isBiddingSide = gIdx === 0;
      const sideChips = g.chips.filter((c) => c.dataset.running != null);
      if (!sideChips.length) continue;

      if (g.labelEl) {
        g.labelEl.setAttribute('aria-label', g.settledLabel);
        g.labelEl.textContent = '…';
      }

      sideChips.forEach((chip, localIdx) => {
        const delay = baseDelay + stepIndex * interval;
        const faceEl = chip.querySelector('.pitch-mark-face');
        const pts = Number(chip.dataset.points || 1);
        const runningTotal = Number(chip.dataset.running || pts);

        if (faceEl) {
          // Waiting cards rest in gentle shade; shade ends strictly BEFORE the moving slide starts so filter === 'none'!
          if (delay > 24) {
            const shadeAnim = faceEl.animate(
              [{ filter: 'brightness(.72)' }, { filter: 'brightness(.72)' }],
              { duration: Math.max(1, delay - 12) },
            );
            st.animations.add(shadeAnim);
            const dropShade = () => st.animations.delete(shadeAnim);
            shadeAnim.finished.then(dropShade, dropShade);
          }
          const slideAnim = faceEl.animate(
            [{ translate: '0 6px' }, { translate: '0 0' }],
            { delay, duration: 340, easing: MEDALLION_EASE.cardPlay, fill: 'backwards' },
          );
          st.animations.add(slideAnim);
          const dropSlide = () => st.animations.delete(slideAnim);
          slideAnim.finished.then(dropSlide, dropSlide);
        }

        scheduleFor(st, () => {
          if (!table.isConnected || runId !== st.runId) return;
          for (const other of allChips) other.classList.remove('is-counting');
          chip.style.visibility = '';
          chip.classList.add('is-counting');

          if (g.labelEl) {
            g.labelEl.textContent = localIdx >= sideChips.length - 1 ? g.settledLabel : countPoints(runningTotal);
          }

          if (isBiddingSide) {
            runningBidPts += pts;
            medallion.setScoringPreview(bidderName, contract, ledger.trump, `${runningBidPts} / ${bidTargetLabel}`);
          }

          // Launch buoyant chips for defenders always, and for bidders when they made their bid!
          // (On a Set, bidders count up on the medallion, then receive the crimson −N deduction on verdict.)
          const shouldTickSide = !isBiddingSide || bidMade;
          if (shouldTickSide && g.side?.members?.length) {
            launchScoreChips(st, fxLayer, table, {
              fromEl: chip,
              seatIds: g.side.members,
              text: `+${pts}`,
              variant: pts >= 3 ? 'plus3' : 'plus1',
              delta: pts,
              runningScores: liveScores,
              winnerSeats,
              durationMs: 1450,
              staggerMs: 85,
              reduced: !motion,
            });
          }
        }, delay, runId);

        stepIndex += 1;
      });
    }

    const afterCountMs = baseDelay + stepIndex * interval + 360;

    if (bidMade) {
      scheduleFor(st, () => {
        if (!table.isConnected || runId !== st.runId) return;
        for (const c of allChips) c.classList.remove('is-counting');
        medallion.setVerdict(
          'made',
          buildVerdictOutcomeHtml(contract, ledger.trump, 'Made', { check: true }),
          signedPoints(bidDelta),
          { bloom: true },
        );
        // Ensure exact final scores settle cleanly (handles moon / bonus edge cases)
        for (const sid of seatList) {
          if (liveScores[sid] !== finalScores[sid]) {
            liveScores[sid] = finalScores[sid];
            tickChairScore(table, sid, finalScores[sid], 0, { isWinner: winnerSeats.has(sid), reduced: !motion });
          } else if (winnerSeats.has(sid)) {
            tickChairScore(table, sid, finalScores[sid], 0, { isWinner: true, reduced: !motion });
          }
        }
        const bidMembers = sides[0]?.members || [bidder];
        launchScoreChips(st, fxLayer, table, {
          fromEl: medallion.el,
          seatIds: bidMembers,
          text: `Made ${signedPoints(bidDelta)}`,
          variant: 'celebrate',
          delta: 0,
          runningScores: liveScores,
          winnerSeats,
          durationMs: 1500,
          staggerMs: 100,
          reduced: !motion,
        });
      }, afterCountMs, runId);
      settleStartAfterMs = afterCountMs + 950;
    } else {
      // SET: 900ms warning amber pause ("Bid N · Only X") while bidders' cards mute -> crimson enamel + crimson −N chips!
      const bidGot = ledger.bidding_team_points ?? 0;
      scheduleFor(st, () => {
        if (!table.isConnected || runId !== st.runId) return;
        for (const c of allChips) c.classList.remove('is-counting');
        const bidChips = groupData[0]?.chips || [];
        for (const c of bidChips) c.classList.add('is-muted-set');
        medallion.setVerdict(
          'short',
          buildVerdictOutcomeHtml(contract, ledger.trump, '', { prefixBid: true }),
          `Only ${bidGot}`,
          { bloom: false },
        );
      }, afterCountMs, runId);

      const tSet = afterCountMs + 920;
      scheduleFor(st, () => {
        if (!table.isConnected || runId !== st.runId) return;
        medallion.setVerdict(
          'set',
          buildVerdictOutcomeHtml(contract, ledger.trump, 'Set'),
          signedPoints(bidDelta),
          { bloom: true },
        );
        const bidMembers = sides[0]?.members || [bidder];
        launchScoreChips(st, fxLayer, table, {
          fromEl: medallion.el,
          seatIds: bidMembers,
          text: signedPoints(bidDelta),
          variant: 'minus',
          delta: bidDelta,
          runningScores: liveScores,
          winnerSeats,
          durationMs: 1550,
          staggerMs: 110,
          reduced: !motion,
        });
        // Guarantee exact final defender/bidder totals after the last chip lands (even in 6p 3v3)
        const setSyncMs = Math.max(1250, (bidMembers.length - 1) * 110 + Math.round(1550 * 0.74) + 160);
        scheduleFor(st, () => {
          for (const sid of seatList) {
            tickChairScore(table, sid, finalScores[sid], 0, { isWinner: winnerSeats.has(sid), reduced: !motion });
          }
        }, setSyncMs, runId);
      }, tSet, runId);
      settleStartAfterMs = tSet + 1200;
    }
  } else {
    // Rejoin, reduced motion, or zero point cards: settle cleanly immediately
    if (bidMade) {
      medallion.setVerdict(
        'made',
        buildVerdictOutcomeHtml(contract, ledger.trump, 'Made', { check: true }),
        signedPoints(bidDelta),
      );
    } else {
      const bidChips = groupData[0]?.chips || [];
      for (const c of bidChips) c.classList.add('is-muted-set');
      medallion.setVerdict(
        'set',
        buildVerdictOutcomeHtml(contract, ledger.trump, 'Set'),
        signedPoints(bidDelta),
      );
    }
    for (const sid of seatList) {
      tickChairScore(table, sid, finalScores[sid], 0, { isWinner: winnerSeats.has(sid), reduced: !motion });
    }
    settleStartAfterMs = 200;
  }

  // Stage 5 · Between-Hands Auto-Advance (Progress hairline on Won tricks -> Sweep Back -> Dealer Ring Riffle -> next_hand)
  if (!view.finished && canNextHand && wonPileCtrl && typeof onAdvance === 'function') {
    const baseSettleMs = motion ? 4800 : 2800;
    const totalSettleMs = baseSettleMs + (shouldLeadAdvance ? 0 : 950);
    let stage = 'waiting'; // 'waiting' | 'settle' | 'sweeping' | 'done'
    let elapsedMs = 0;
    let lastNow = performance.now();
    let hoverReading = false;
    let touchReading = false;
    let focusReading = false;
    let activeRaf = null;
    let committed = false;

    const triggerStage5Sweep = ({ quick = false } = {}) => {
      if (committed || stage === 'sweeping' || stage === 'done' || runId !== st.runId || !table.isConnected) return;
      stage = 'sweeping';
      // Cancel all pending Stage 4 count-along, verdict, peel, and chip timers/animations so early clicks cannot resurrect cards or flip the Dealer Ring back to verdict!
      clearTimersAndFx(st);
      const sweepRunId = st.runId;
      for (const sid of seatList) {
        tickChairScore(table, sid, finalScores[sid], 0, { isWinner: winnerSeats.has(sid), reduced: !motion });
      }
      lockActionButtons(wonPileCtrl.pile, { timeout: 0 });
      wonPileCtrl.pile.disabled = true;
      if (wonPileCtrl.fillEl) wonPileCtrl.fillEl.style.transform = 'scaleX(1)';
      wonPileCtrl.capEl.textContent = `Hand ${nextHandNum}`;

      const fireOnce = () => {
        if (committed || sweepRunId !== st.runId || !table.isConnected) return;
        committed = true;
        stage = 'done';
        onAdvance();
      };

      if (!motion) {
        scoringMat.inert = true;
        scoringMat.classList.add('is-clearing');
        fireOnce();
        return;
      }

      // Beat 5a: Point cards turn face-down and sweep cleanly back into Won tricks!
      const chips = [...scoringMat.querySelectorAll('.pitch-point-chip')]
        .filter((chip) => chip.style.visibility !== 'hidden');
      const pileRect = wonPileCtrl.pile.getBoundingClientRect();
      const sweepDur = quick ? 480 : 680;
      const sweepStag = quick ? 30 : 48;

      chips.forEach((chip, i) => {
        const faceNode = chip.querySelector('.pitch-mark-face');
        scheduleFor(st, () => {
          if (!table.isConnected || sweepRunId !== st.runId) return;
          const fromRect = faceNode?.getBoundingClientRect() || chip.getBoundingClientRect();
          chip.style.visibility = 'hidden';
          flyCard3D(st, fxLayer, table, {
            frontNode: faceNode,
            fromRect,
            toRect: pileRect,
            flipFrom: 0,
            flipTo: 180,
            durationMs: sweepDur,
            easing: MEDALLION_EASE.sweep,
            reduced: !motion,
          });
        }, i * sweepStag, sweepRunId);
      });

      // Beat 5b: Mat softens & becomes inert while Won tricks gathers, then Medallion widens into Dealer Ring riffling Hand N!
      const tGather = chips.length > 0
        ? (chips.length - 1) * sweepStag + Math.round(sweepDur * 0.72)
        : 60;
      scheduleFor(st, () => {
        if (!table.isConnected || sweepRunId !== st.runId) return;
        scoringMat.inert = true;
        scoringMat.classList.add('is-clearing');
        medallion.enterDealerRingForNextHand(nextHandNum, quick, fireOnce);
      }, tGather, sweepRunId);
    };

    // Clicking Won tricks (.pitch-next-hand-btn) skips dwell straight to Stage 5 sweep & shuffle!
    wonPileCtrl.pile.onclick = () => {
      if (wonPileCtrl.pile.disabled || wonPileCtrl.pile.dataset.pending === 'true') return;
      unlockShuffleAudio();
      triggerStage5Sweep({ quick: true });
    };

    // Pause dwell when hovering, touch-holding, or navigating scoring mat by keyboard
    const syncPauseClass = () => {
      wonPileCtrl.wrap.classList.toggle('is-paused', hoverReading || touchReading || focusReading);
    };
    const onEnter = (e) => {
      if (e.pointerType === 'mouse') {
        hoverReading = true;
        syncPauseClass();
      }
    };
    const onLeave = (e) => {
      if (e.pointerType === 'mouse') {
        hoverReading = false;
        syncPauseClass();
      }
    };
    const onDown = (e) => {
      if (e.pointerType !== 'mouse' && !e.target?.closest?.('button')) {
        touchReading = true;
        syncPauseClass();
      }
    };
    const onUp = (e) => {
      if (e.pointerType !== 'mouse' && touchReading) {
        touchReading = false;
        syncPauseClass();
      }
    };
    const onFocusIn = () => {
      if (isKeyboardModality()) {
        focusReading = true;
        syncPauseClass();
      }
    };
    const onFocusOut = (e) => {
      if (focusReading && !scoringMat.contains(e.relatedTarget)) {
        focusReading = false;
        syncPauseClass();
      }
    };
    scoringMat.addEventListener('pointerenter', onEnter);
    scoringMat.addEventListener('pointerleave', onLeave);
    scoringMat.addEventListener('pointerdown', onDown);
    scoringMat.addEventListener('focusin', onFocusIn);
    scoringMat.addEventListener('focusout', onFocusOut);
    window.addEventListener('pointerup', onUp);
    window.addEventListener('pointercancel', onUp);
    st.cleanupListeners.push(() => {
      scoringMat.removeEventListener('pointerenter', onEnter);
      scoringMat.removeEventListener('pointerleave', onLeave);
      scoringMat.removeEventListener('pointerdown', onDown);
      scoringMat.removeEventListener('focusin', onFocusIn);
      scoringMat.removeEventListener('focusout', onFocusOut);
      window.removeEventListener('pointerup', onUp);
      window.removeEventListener('pointercancel', onUp);
    });

    const isPaused = () =>
      hoverReading
      || touchReading
      || focusReading
      || document.hidden
      || Boolean(document.querySelector('dialog[open], .paper-pad-backdrop'));

    const tickSettle = (now) => {
      if (activeRaf != null) {
        st.rafs.delete(activeRaf);
        activeRaf = null;
      }
      if (runId !== st.runId || !table.isConnected || stage !== 'settle') return;
      const dt = Math.min(120, Math.max(0, now - lastNow));
      lastNow = now;
      const paused = isPaused();
      wonPileCtrl.wrap.classList.toggle('is-paused', paused);
      if (!paused) {
        elapsedMs += dt;
        const pct = Math.min(1, elapsedMs / totalSettleMs);
        if (wonPileCtrl.fillEl) wonPileCtrl.fillEl.style.transform = `scaleX(${pct.toFixed(4)})`;
        if (elapsedMs >= totalSettleMs) {
          triggerStage5Sweep({ quick: false });
          return;
        }
      }
      activeRaf = requestAnimationFrame(tickSettle);
      st.rafs.add(activeRaf);
    };

    scheduleFor(st, () => {
      if (runId !== st.runId || !table.isConnected || stage !== 'waiting') return;
      stage = 'settle';
      if (nextLabel) {
        wonPileCtrl.capEl.textContent = nextLabel;
        syncSlot();
      }
      lastNow = performance.now();
      activeRaf = requestAnimationFrame(tickSettle);
      st.rafs.add(activeRaf);
    }, settleStartAfterMs, runId);
  }
}
