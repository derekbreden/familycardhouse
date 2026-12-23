import { pip } from './pitch-deck.js';
import {
  SUIT_IS_RED,
  SUIT_SYMBOLS,
  actionCardHtml,
  cardAccessibleName,
  cardName,
  cardParts,
  formatCardText,
  renderCardEl,
} from './cards.js';
import { escapeHtml, lockActionButtons } from './table.js';

export function prefersReducedMotion() {
  return typeof window !== 'undefined'
    && typeof window.matchMedia === 'function'
    && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

export function captureCardPositions(root, selector = '[data-card]') {
  const map = new Map();
  if (!root) return map;
  for (const node of root.querySelectorAll(selector)) {
    const key = node.dataset.card;
    if (key == null) continue;
    const rect = node.getBoundingClientRect();
    if (rect.width > 0 && rect.height > 0) map.set(String(key), rect);
  }
  return map;
}

function computedRotationDeg(el) {
  if (!el || typeof getComputedStyle !== 'function') return 0;
  const cs = getComputedStyle(el);
  if (cs.rotate && cs.rotate !== 'none') {
    const deg = parseFloat(cs.rotate);
    if (!Number.isNaN(deg)) return deg;
  }
  const m = cs.transform;
  if (!m || m === 'none') return 0;
  const match = m.match(/matrix\(([^)]+)\)/);
  if (!match) return 0;
  const [a, b] = match[1].split(',').map(Number);
  return Math.atan2(b, a) * (180 / Math.PI);
}

export function animateCardFlight(node, fromRect, {
  duration = 360,
  easing = 'cubic-bezier(.22,.64,.27,1)',
  delay = 0,
} = {}) {
  if (!node || !fromRect?.width || prefersReducedMotion() || typeof node.animate !== 'function') return null;
  const toRect = node.getBoundingClientRect();
  if (!toRect.width || !toRect.height) return null;
  const screenDx = (fromRect.left + fromRect.width / 2) - (toRect.left + toRect.width / 2);
  const screenDy = (fromRect.top + fromRect.height / 2) - (toRect.top + toRect.height / 2);
  const scale = fromRect.width / toRect.width;
  if (Math.hypot(screenDx, screenDy) < 1 && Math.abs(scale - 1) < 0.02) return null;
  const parentRad = computedRotationDeg(node.parentElement) * (Math.PI / 180);
  const cos = Math.cos(-parentRad);
  const sin = Math.sin(-parentRad);
  const dx = screenDx * cos - screenDy * sin;
  const dy = screenDx * sin + screenDy * cos;
  const cs = getComputedStyle(node);
  const baseTransform = cs.transform && cs.transform !== 'none' ? cs.transform : '';
  const fromTransform = `translate(${dx}px, ${dy}px) scale(${scale})${baseTransform ? ' ' + baseTransform : ''}`;
  const toTransform = baseTransform || 'none';
  const prevTransition = node.style.transition;
  node.style.transition = 'none';
  const anim = node.animate(
    [
      { transform: fromTransform },
      { transform: toTransform },
    ],
    { duration, delay, easing, fill: delay > 0 ? 'backwards' : 'none' },
  );
  anim.finished.catch(() => {}).finally(() => {
    if (node.style.transition === 'none') node.style.transition = prevTransition;
  });
  return anim;
}

export function animateHandReflow(container, prevPositions, {
  selector = '[data-card]',
  duration = 260,
  easing = 'cubic-bezier(.22,.64,.27,1)',
} = {}) {
  if (!container || !prevPositions?.size || prefersReducedMotion()) return [];
  const anims = [];
  for (const node of container.querySelectorAll(selector)) {
    const prev = prevPositions.get(String(node.dataset.card));
    if (!prev) continue;
    const anim = animateCardFlight(node, prev, { duration, easing });
    if (anim) anims.push(anim);
  }
  return anims;
}

function playTabMarkup(card, equalJokers = false, playLabel = null) {
  if (typeof playLabel === 'function') return playLabel(card, equalJokers);
  return actionCardHtml('Play', card, { equalJokers });
}

// Multi-generation card input: slow click-click, fast double-click, and upward swipe
// with primary-pointer tracking, lostpointercapture cleanup, and upward-only jitter gating.
const cardInteractionCleanups = new WeakMap();

export function attachCardInteractions(button, {
  card,
  getSelectedId,
  onSelect,
  onCommit,
  isLocked = () => false,
  swipeThreshold = 44,
} = {}) {
  if (!button || !card) return () => {};
  cardInteractionCleanups.get(button)?.();
  button.classList.add('fch-swipeable');
  button.draggable = false;

  let drag = null;
  let lifted = false;
  let dragged = false;
  let resetDraggedTimer = null;

  const locked = () => isLocked() || Boolean(button.closest?.('[data-submitting="true"], [inert]'));

  function scheduleDraggedReset() {
    if (resetDraggedTimer != null) clearTimeout(resetDraggedTimer);
    resetDraggedTimer = setTimeout(() => {
      dragged = false;
      resetDraggedTimer = null;
    }, 0);
  }

  function release() {
    if (!drag) return;
    const { maxMove, t } = drag;
    const elapsed = performance.now() - t;
    drag = null;
    const wasLifted = lifted;
    lifted = false;
    button.classList.remove('ready', 'pulling');
    button.closest('.fch-fan-slot')?.classList.remove('is-pulling');
    button.style.translate = '';
    if (wasLifted) {
      if (maxMove > 28 || elapsed > 300) {
        dragged = true;
        scheduleDraggedReset();
      }
      onSelect?.(getSelectedId?.() ?? null, { preview: false, cancelled: true });
    }
  }

  function onDragStart(e) {
    e.preventDefault();
  }

  function onPointerDown(e) {
    if (locked() || !e.isPrimary || e.button !== 0) return;
    if (resetDraggedTimer != null) {
      clearTimeout(resetDraggedTimer);
      resetDraggedTimer = null;
    }
    drag = { id: e.pointerId, x: e.clientX, y: e.clientY, t: performance.now(), maxMove: 0, ready: false };
    lifted = false;
    dragged = false;
    button.setPointerCapture?.(e.pointerId);
  }

  function onPointerMove(e) {
    if (drag?.id !== e.pointerId) return;
    const dx = e.clientX - drag.x;
    const dy = e.clientY - drag.y;
    drag.maxMove = Math.max(drag.maxMove, Math.hypot(dx, dy));
    // Upward-only jitter gate: horizontal, downward, or brief elder tremor never swallows clicks.
    if (!lifted && dy < -18 && -dy > Math.abs(dx) * 0.6) {
      lifted = true;
      button.classList.add('pulling');
      button.closest('.fch-fan-slot')?.classList.add('is-pulling');
      onSelect?.(card.id, { preview: true });
    }
    if (lifted) {
      drag.ready = dy < -swipeThreshold && -dy > Math.abs(dx);
      button.classList.toggle('ready', drag.ready);
      button.style.translate = `0 ${Math.min(0, dy)}px`;
    }
  }

  function onPointerUp(e) {
    if (drag?.id !== e.pointerId) return;
    onPointerMove(e);
    if (!drag.ready) {
      release();
      return;
    }
    drag = null;
    lifted = false;
    dragged = true;
    scheduleDraggedReset();
    button.classList.remove('ready');
    onCommit?.(card, button);
  }

  function onClick(e) {
    if (locked() || !button.isConnected) return;
    if (dragged && e.detail) {
      dragged = false;
      if (resetDraggedTimer != null) {
        clearTimeout(resetDraggedTimer);
        resetDraggedTimer = null;
      }
      return;
    }
    dragged = false;
    if (getSelectedId?.() === card.id) onCommit?.(card, null);
    else onSelect?.(card.id, { preview: false });
  }

  button.addEventListener('dragstart', onDragStart);
  button.addEventListener('pointerdown', onPointerDown);
  button.addEventListener('pointermove', onPointerMove);
  button.addEventListener('pointerup', onPointerUp);
  button.addEventListener('pointercancel', release);
  button.addEventListener('lostpointercapture', release);
  button.addEventListener('click', onClick);

  const cleanup = () => {
    if (resetDraggedTimer != null) {
      clearTimeout(resetDraggedTimer);
      resetDraggedTimer = null;
    }
    button.removeEventListener('dragstart', onDragStart);
    button.removeEventListener('pointerdown', onPointerDown);
    button.removeEventListener('pointermove', onPointerMove);
    button.removeEventListener('pointerup', onPointerUp);
    button.removeEventListener('pointercancel', release);
    button.removeEventListener('lostpointercapture', release);
    button.removeEventListener('click', onClick);
    if (cardInteractionCleanups.get(button) === cleanup) {
      cardInteractionCleanups.delete(button);
    }
  };
  cardInteractionCleanups.set(button, cleanup);
  return cleanup;
}

// Single module-level document pointerdown & Escape selection clear manager (zero container click handlers or leaks).
const CLEAR_IGNORE_SELECTOR = [
  '.fch-card.playable',
  '.fch-play-tab',
  '.fch-play-card',
  '.pc-held:enabled',
  'button:enabled',
  'a',
  'dialog',
  '.tiles-cell:enabled',
  '.tile-piece:enabled',
  '.rg-meld-fan.is-targetable',
  '.nerts-empty-work.accepts-card',
  '.accepts-card',
  '.nerts-work-accepts',
].join(', ');

let activeRootClear = null;
let docClearInstalled = false;

function ensureDocClearListeners() {
  if (docClearInstalled || typeof document === 'undefined') return;
  docClearInstalled = true;
  document.addEventListener('pointerdown', (e) => {
    if (!activeRootClear) return;
    const { root, clear } = activeRootClear;
    if (!root?.isConnected) {
      activeRootClear = null;
      return;
    }
    if (document.querySelector('dialog[open]')) return;
    if (e.target?.closest?.(CLEAR_IGNORE_SELECTOR)) return;
    clear?.();
  });
  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape' || !activeRootClear) return;
    if (document.querySelector('dialog[open]')) return;
    const { root, clear } = activeRootClear;
    if (!root?.isConnected) {
      activeRootClear = null;
      return;
    }
    clear?.();
  });
}

export function bindRootClear(root, clearFn) {
  if (!root) return;
  ensureDocClearListeners();
  activeRootClear = { root, clear: clearFn };
}

export function clearActiveSelection() {
  if (!activeRootClear) return false;
  const { root, clear } = activeRootClear;
  if (!root?.isConnected) {
    activeRootClear = null;
    return false;
  }
  return Boolean(clear?.());
}

const raisedCards = new WeakMap();

export function createCardChoice(root, view, ctx, cards, playableIds, {
  actionBuilder = (card) => ({ action: 'play_card', card_id: card.id }),
  playLabel = null,
  equalJokers = null,
  showFallbackButton = false,
  useCardPlayTab = true,
  onSelectionChange = null,
} = {}) {
  const st = view.state || {};
  const playable = playableIds instanceof Set ? playableIds : new Set(playableIds || []);
  const eqJokers = equalJokers ?? (view.kind === 'pitch' && (st.rules?.first_joker_high ?? true));
  const trickSig = Array.isArray(st.current_trick)
    ? st.current_trick.map((p) => p?.card?.id ?? p?.id ?? p).join(',')
    : '';
  const key = JSON.stringify([
    view.kind,
    view.seat,
    view.phase,
    st.hand_number ?? st.deal_number ?? null,
    st.trick_number ?? null,
    trickSig,
    st.from_seat ?? null,
  ]);
  const previous = ctx.newGame ? null : raisedCards.get(root);
  const prevId = previous?.key === key && previous.version <= view.version ? previous.id : null;
  const cardById = new Map((cards || []).map((c) => [c.id, c]));
  const initialSelected = prevId != null && playable.has(prevId) ? cardById.get(prevId) : null;
  const choice = {
    key,
    version: view.version,
    id: initialSelected?.id ?? null,
    locked: false,
    fanEl: null,
    dummyEl: null,
    liveEl: null,
    unlockLock: null,
  };
  raisedCards.set(root, choice);

  let button = null;
  if (playable.size) {
    button = document.createElement('button');
    button.type = 'button';
    button.className = 'btn primary fch-play-card';
    button.onclick = () => {
      const cur = choice.id != null ? cardById.get(choice.id) : null;
      if (!cur || !playable.has(cur.id)) return;
      commit(cur, null);
    };
  }

  function syncButton() {
    if (!button) return;
    const cur = choice.id != null ? cardById.get(choice.id) : null;
    const ready = Boolean(cur && playable.has(cur.id) && !choice.locked);
    button.disabled = !ready;
    button.textContent = ready ? `Play ${formatCardText(cur, eqJokers)}` : 'Play';
    if (choice.fanEl && !showFallbackButton) button.hidden = true;
  }

  function announce(text) {
    if (choice.liveEl) choice.liveEl.textContent = text;
  }

  function syncContainer(container, activeId) {
    if (!container) return;
    for (const node of container.querySelectorAll('.fch-card.playable[data-card]')) {
      const cid = Number(node.dataset.card);
      const card = cardById.get(cid);
      const picked = activeId != null && cid === activeId;
      node.classList.toggle('selected', picked);
      node.closest('.fch-fan-slot')?.classList.toggle('is-selected', picked);
      node.setAttribute('aria-pressed', String(picked));
      if (card) {
        const spoken = cardAccessibleName(card, eqJokers);
        node.setAttribute('aria-label', (picked ? 'Play ' : 'Select ') + spoken);
      }
    }
  }

  function select(id, { preview = false, cancelled = false } = {}) {
    if (raisedCards.get(root) !== choice || choice.locked) return;
    if (cancelled) {
      syncContainer(choice.fanEl, choice.id);
      syncContainer(choice.dummyEl, choice.id);
      return;
    }
    const nextId = id != null && playable.has(id) ? id : null;
    if (!preview) {
      const changed = choice.id !== nextId;
      choice.id = nextId;
      syncContainer(choice.fanEl, nextId);
      syncContainer(choice.dummyEl, nextId);
      syncButton();
      if (changed) {
        const card = nextId != null ? cardById.get(nextId) : null;
        announce(card ? `${cardAccessibleName(card, eqJokers)} selected. Activate again to play.` : 'Selection cleared.');
        onSelectionChange?.(nextId, card);
      }
    } else {
      syncContainer(choice.fanEl, nextId);
      syncContainer(choice.dummyEl, nextId);
    }
  }

  function clear() {
    if (choice.id == null) return false;
    select(null);
    return true;
  }

  function commit(card, liftedBtn = null) {
    if (!card || choice.locked || !playable.has(card.id) || raisedCards.get(root) !== choice) return;
    choice.locked = true;
    choice.id = null;
    syncContainer(choice.fanEl, null);
    syncContainer(choice.dummyEl, null);
    syncButton();
    if (choice.fanEl) choice.fanEl.dataset.submitting = 'true';
    if (choice.dummyEl) choice.dummyEl.dataset.submitting = 'true';
    const lockTarget = choice.fanEl || choice.dummyEl || button;
    choice.unlockLock?.();
    choice.unlockLock = lockActionButtons(lockTarget, {
      timeout: 1500,
      onUnlock: () => {
        if (raisedCards.get(root) !== choice) return;
        choice.locked = false;
        if (choice.fanEl) delete choice.fanEl.dataset.submitting;
        if (choice.dummyEl) delete choice.dummyEl.dataset.submitting;
        if (liftedBtn?.isConnected) {
          liftedBtn.style.translate = '';
          liftedBtn.classList.remove('pulling', 'ready');
          liftedBtn.closest('.fch-fan-slot')?.classList.remove('is-pulling');
        }
        syncButton();
      },
    });
    ctx.sendAction(actionBuilder(card));
  }

  function ensureLiveRegion(container) {
    if (!container) return;
    if (!choice.liveEl || !choice.liveEl.isConnected) {
      const live = document.createElement('span');
      live.className = 'fch-announce';
      live.setAttribute('role', 'status');
      live.setAttribute('aria-live', 'polite');
      container.prepend(live);
      choice.liveEl = live;
    }
  }

  function wirePlayableCards(container) {
    for (const node of container.querySelectorAll('.fch-card.playable[data-card]')) {
      const cid = Number(node.dataset.card);
      const card = cardById.get(cid);
      if (!card || !playable.has(cid)) continue;
      if (useCardPlayTab) {
        node.classList.add('has-play-tab');
        if (!node.querySelector('.fch-play-tab')) {
          const tab = document.createElement('span');
          tab.className = 'fch-play-tab';
          tab.setAttribute('aria-hidden', 'true');
          tab.innerHTML = playTabMarkup(card, eqJokers, playLabel);
          node.prepend(tab);
        }
      } else {
        node.classList.remove('has-play-tab');
        node.querySelector('.fch-play-tab')?.remove();
      }
      node.onclick = null;
      attachCardInteractions(node, {
        card,
        getSelectedId: () => choice.id,
        onSelect: (id, opts) => select(id, opts),
        onCommit: (c, lifted) => commit(c, lifted),
        isLocked: () => choice.locked || container.inert || container.dataset.submitting === 'true',
      });
    }
  }

  function attachFan(fanEl) {
    choice.fanEl = fanEl;
    if (!fanEl) return;
    fanEl.classList.add('fch-hand-focus', 'has-choice');
    ensureLiveRegion(fanEl);
    wirePlayableCards(fanEl);
    syncContainer(fanEl, choice.id);
    syncButton();
    bindRootClear(root, clear);
  }

  function attachDummy(dummyEl) {
    choice.dummyEl = dummyEl;
    if (!dummyEl) return;
    dummyEl.classList.add('fch-hand-focus', 'has-choice');
    ensureLiveRegion(dummyEl);
    wirePlayableCards(dummyEl);
    syncContainer(dummyEl, choice.id);
    syncButton();
    bindRootClear(root, clear);
  }

  function onCardClick(card) {
    if (!card || raisedCards.get(root) !== choice || choice.locked) return;
    if (!playable.has(card.id)) return;
    if (choice.id === card.id) commit(card, null);
    else if (choice.fanEl || choice.dummyEl) select(card.id);
    else {
      choice.id = card.id;
      ctx.rerender();
    }
  }

  const api = {
    button,
    playableIds: playable,
    get selectedIds() {
      return new Set(choice.id != null ? [choice.id] : []);
    },
    getSelectedId: () => choice.id,
    isLocked: () => choice.locked,
    onCardClick,
    select,
    clear,
    commit,
    attachFan,
    attachDummy,
  };
  onCardClick._choice = api;
  syncButton();
  return api;
}

export function cardChoice(root, view, ctx, cards, playableIds, opts) {
  return createCardChoice(root, view, ctx, cards, playableIds, opts);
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
    allowPreselect = false,
    compactTier = false,
    handFocus = null,
    choice = null,
    onCardClick = null,
  } = {},
) {
  const boundChoice = choice || onCardClick?._choice || null;
  const effectivePlayable = playableIds ?? (boundChoice ? boundChoice.playableIds : null);
  const useHandFocus = handFocus ?? Boolean(boundChoice);
  const fan = document.createElement('div');
  const count = orderedItems.length;
  const isLeft = prefs?.handedness === 'left';
  let cls = 'fch-fan';
  if (useHandFocus) cls += ' fch-hand-focus';
  if (compactTier) cls += ' compact-tier';
  if (count >= 10) cls += ' count-13';
  else if (count >= 7) cls += ' count-9';
  else cls += ' count-6';
  fan.className = cls;

  const maxTilt = count <= 4 ? 2.5 : 6;
  const archDrop = count <= 4 ? 1 : 8;
  fan.style.setProperty('--full-intervals', Math.max(1, count - 1));
  fan.style.setProperty('--half-intervals', Math.max(1, Math.ceil(count / 2) - 1));
  const gaps = orderedItems.reduce((n, item) => n + (item.gapBefore === 'trump' ? 2 : item.gapBefore === 'suit' ? 1 : 0), 0);
  fan.style.setProperty('--gaps', gaps);
  if (count <= 4) fan.classList.add('short-hand');

  // Paint left to right on every line. CSS can then wrap without the upper row covering the lower one.
  const row = isLeft ? [...orderedItems].reverse() : orderedItems;
  row.forEach((item, idx) => {
    const card = item.card || item;
    const t = count > 1 ? (idx / (count - 1)) * 2 - 1 : 0;
    const isSel = selectedIds?.has?.(card.id) || false;
    const isDisc = markedDiscardIds?.has?.(card.id) || false;
    const isPlay = effectivePlayable ? effectivePlayable.has(card.id) : Boolean(onCardClick);
    const canChoose = Boolean(onCardClick || boundChoice) && (isPlay || allowPreselect);
    const isDim = dimNonPlayable && (!effectivePlayable || !isPlay);
    const angle = t * maxTilt;
    const yDrop = t * t * archDrop;

    const slot = document.createElement('div');
    slot.className = 'fch-fan-slot';
    if (idx > 0) {
      const gapKey = (isLeft ? row[idx - 1] : item).gapBefore;
      if (gapKey === 'trump') slot.classList.add('gap-trump');
      else if (gapKey === 'suit') slot.classList.add('gap-suit');
    }
    if (isSel) slot.classList.add('is-selected');
    if (isDisc) slot.classList.add('is-discard');
    slot.style.setProperty('--fan-angle', `${angle.toFixed(2)}deg`);
    slot.style.setProperty('--fan-drop', `${yDrop.toFixed(1)}px`);
    slot.style.zIndex = String(idx + 1);

    const node = renderCardEl(card, {
      displayMode: 'fanSide',
      equalJokers,
      pitchRole: item.pitchRole,
      trumpSuitForAccent,
      isMandatoryKeeper: mandatoryKeeperIds?.has?.(card.id) || false,
      isMarkedDiscard: isDisc,
      playable: canChoose,
      selected: isSel,
      dimmed: isDim,
      onClick: !boundChoice && canChoose && onCardClick ? () => onCardClick(card) : null,
    });
    if (canChoose) node.setAttribute('aria-pressed', String(isSel || isDisc));
    if (isDisc) node.setAttribute('aria-label', node.getAttribute('aria-label') + ', marked for discard');
    slot.append(node);
    fan.append(slot);
  });

  if (boundChoice && boundChoice.playableIds.size > 0) {
    boundChoice.attachFan(fan);
  }

  return fan;
}

// MARK: - 4-Column Vertical Exposed Bridge Dummy (`.cascade-top`)

export function renderBridgeDummyColumns(
  columns,
  {
    playableIds = null,
    isDeclarerTurn = false,
    selectedIds = null,
    choice = null,
    onCardClick = null,
  } = {},
) {
  const boundChoice = choice || onCardClick?._choice || null;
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
      const node = renderCardEl(card, {
        displayMode: 'cascadeTop',
        playable: canPlay,
        selected: canPlay && selectedIds?.has(card.id),
        dimmed,
        onClick: !boundChoice && canPlay && onCardClick ? () => onCardClick(card) : null,
      });
      if (canPlay) node.setAttribute('aria-pressed', String(selectedIds?.has(card.id) ?? false));
      node.style.setProperty('--stack-idx', String(idx));
      stack.append(node);
    });
    colEl.append(stack);
    wrap.append(colEl);
  }
  if (boundChoice && isDeclarerTurn && boundChoice.playableIds.size > 0) {
    boundChoice.attachDummy(wrap);
  }
  return wrap;
}
