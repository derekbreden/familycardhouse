import { nertsBack } from './pitch-deck.js';
import { applyPlayerNameSizing } from '../player-name.js';

const rootStates = new WeakMap();

export function getRootState(root, init = () => ({}), scope = 'default') {
  if (!root || (typeof root !== 'object' && typeof root !== 'function')) {
    return typeof init === 'function' ? init() : init;
  }
  let bucket = rootStates.get(root);
  if (!bucket) {
    bucket = new Map();
    rootStates.set(root, bucket);
  }
  if (!bucket.has(scope)) {
    bucket.set(scope, typeof init === 'function' ? init() : init);
  }
  return bucket.get(scope);
}

export function lockActionButtons(container, { timeout = 1500, feedbackEl = null, onUnlock = null } = {}) {
  if (!container) return () => {};
  const targets = container.matches?.('button')
    ? (container.disabled || container.dataset?.pending === 'true' ? [] : [container])
    : [...container.querySelectorAll('button:not(:disabled)')].filter((b) => b.dataset?.pending !== 'true');
  container.setAttribute?.('aria-busy', 'true');
  if (container.dataset) container.dataset.pending = 'true';
  for (const btn of targets) {
    btn.dataset.pending = 'true';
    btn.setAttribute('aria-busy', 'true');
  }
  const blockerRoot = (container.matches?.('button') && container.parentNode) ? container.parentNode : container;
  let done = false;
  let timer = null;
  let slowTimer = null;
  let observer = null;
  const blockInteraction = (e) => {
    if (!container.isConnected) {
      unlock();
      return;
    }
    if (e.target && container.contains(e.target)) {
      e.preventDefault();
      e.stopImmediatePropagation();
    }
  };
  blockerRoot.addEventListener?.('click', blockInteraction, true);
  blockerRoot.addEventListener?.('dblclick', blockInteraction, true);

  function unlock() {
    if (done) return;
    done = true;
    if (timer != null) clearTimeout(timer);
    if (slowTimer != null) clearTimeout(slowTimer);
    observer?.disconnect();
    blockerRoot.removeEventListener?.('click', blockInteraction, true);
    blockerRoot.removeEventListener?.('dblclick', blockInteraction, true);
    container.removeAttribute?.('aria-busy');
    if (container.dataset) {
      delete container.dataset.pending;
      delete container.dataset.pendingSlow;
    }
    for (const btn of targets) {
      delete btn.dataset.pending;
      delete btn.dataset.pendingSlow;
      btn.removeAttribute('aria-busy');
    }
    if (container.isConnected) {
      onUnlock?.();
    }
  }

  slowTimer = setTimeout(() => {
    slowTimer = null;
    if (done) return;
    if (!container.isConnected) {
      unlock();
      return;
    }
    if (container.dataset) container.dataset.pendingSlow = 'true';
    for (const btn of targets) {
      if (btn.isConnected) btn.dataset.pendingSlow = 'true';
    }
  }, 250);

  if (timeout > 0) timer = setTimeout(unlock, timeout);
  const fb = feedbackEl || (typeof document !== 'undefined' ? document.getElementById('table-feedback') : null);
  if (fb && typeof MutationObserver !== 'undefined') {
    observer = new MutationObserver(() => {
      if (!container.isConnected || (fb.textContent && fb.textContent.trim())) unlock();
    });
    observer.observe(fb, { childList: true, characterData: true, subtree: true });
  }
  return unlock;
}

export function element(tag, cls = '', text = null) {
  const node = document.createElement(tag);
  if (cls) node.className = cls;
  if (text != null) node.textContent = text;
  return node;
}

export const el = element;

export function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

export function seatName(seats, id) {
  if (!id) return '';
  const found = (seats || []).find((s) => s.id === id);
  return found ? found.name : id;
}

export function cleanSeatLabel(seats, seatId, mySeatId = null) {
  const raw = seatName(seats, seatId);
  if (seatId === mySeatId && raw.trim().toLowerCase() === 'you') return 'You';
  return raw;
}

export function possessive(name) {
  const s = String(name || '');
  return s + (/[sS]$/.test(s) ? '’' : '’s');
}

export function possessiveSeatLabel(seats, seatId, mySeatId, noun) {
  const clean = cleanSeatLabel(seats, seatId, mySeatId);
  if (seatId === mySeatId && clean.toLowerCase() === 'you') return `Your ${noun}`;
  return `${possessive(clean)} ${noun}`;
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

export const TRICK_TILTS = [-2.2, 1.6, -1.4, 2.0, -1.6, 1.4];

export function applyTrickCascadeSlot(slotEl, playIdx) {
  slotEl.style.setProperty('--play-idx', String(playIdx));
  slotEl.style.setProperty('--card-tilt', `${TRICK_TILTS[playIdx % TRICK_TILTS.length]}deg`);
  slotEl.classList.add(playIdx % 2 === 0 ? 'is-even' : 'is-odd');
}

// MARK: - Symmetric 4:3 Seat Chairs (Opponents AND You!) & In-Place Patching

const CAM_OFF_SVG = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10.66 6H14a2 2 0 0 1 2 2v2.34l1 1L22 8v8"/><path d="M16 16a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h2"/><line x1="2" y1="2" x2="22" y2="22"/></svg>';
const MIC_ON_SVG = '<svg width="11" height="11" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="9" y="2" width="6" height="12" rx="3"/><path d="M5 10a7 7 0 0 0 14 0"/><line x1="12" y1="17" x2="12" y2="22"/></svg>';
const PHONE_SVG = '<svg width="11" height="11" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72c.12.96.36 1.9.7 2.81a2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45c.91.34 1.85.58 2.81.7A2 2 0 0 1 22 16.92z"/></svg>';
const OFFLINE_SVG = '<svg width="11" height="11" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><line x1="2" y1="2" x2="22" y2="22"/><path d="M8.5 16.5a5 5 0 0 1 7 0"/><path d="M2 8.82a15 15 0 0 1 4.17-2.65"/><path d="M10.66 5c4.01-.36 8.14.9 11.34 3.76"/><path d="M16.85 11.25a10 10 0 0 1 2.22 1.68"/><path d="M5 13a10 10 0 0 1 5.24-2.76"/><line x1="12" y1="20" x2="12.01" y2="20"/></svg>';

function syncMediaBadge(badge, isOnline, mediaState) {
  if (!badge) return;
  let key;
  let cls;
  let title;
  let html = null;
  let text = null;
  let ariaLabel = null;
  if (!isOnline) {
    key = 'away';
    cls = 'fch-seat-media-badge away';
    title = 'Away · video unavailable';
    ariaLabel = 'Away, video unavailable';
    html = OFFLINE_SVG;
  } else if (mediaState?.in_external_call) {
    key = 'phone';
    cls = 'fch-seat-media-badge phone';
    title = 'On another call · video unavailable';
    ariaLabel = 'On another call, video unavailable';
    html = PHONE_SVG;
  } else if (mediaState?.video_enabled) {
    key = mediaState.audio_enabled ? 'live-av' : 'live-v';
    cls = 'fch-seat-media-badge live';
    title = mediaState.audio_enabled ? 'Camera & mic live' : 'Camera live (muted)';
    text = mediaState.audio_enabled ? 'Live' : 'Muted';
  } else if (mediaState?.audio_enabled) {
    key = 'voice';
    cls = 'fch-seat-media-badge voice';
    title = 'Camera off · microphone on';
    ariaLabel = 'Camera off, microphone on';
    html = CAM_OFF_SVG + '<span class="fch-mic-dot">' + MIC_ON_SVG + '</span>';
  } else {
    key = 'cam-off';
    cls = 'fch-seat-media-badge cam-off';
    title = 'Camera off';
    ariaLabel = 'Camera off';
    html = CAM_OFF_SVG;
  }
  if (badge.dataset.mediaKey === key) return;
  badge.dataset.mediaKey = key;
  badge.className = cls;
  badge.title = title;
  if (ariaLabel) badge.setAttribute('aria-label', ariaLabel);
  else badge.removeAttribute('aria-label');
  if (text != null) badge.textContent = text;
  else badge.innerHTML = html || CAM_OFF_SVG;
}

// Patch a mounted .fch-seat-pod in place so live WebRTC <video> tiles inside
// .fch-seat-video-inner NEVER detach or lose .has-video / .fch-self-chair!
export function patchSeatPod(pod, opts = {}) {
  if (!pod) return pod;
  const {
    seat,
    name,
    floorName,
    isSelf,
    isTurn,
    turnLabel,
    isDealer,
    isOnline,
    mediaState,
    statText,
    cardCount,
    pegDotColor,
    nertsCount,
    deckIndex,
    calloutText,
    calloutKind,
    calloutSide,
  } = opts;

  if (seat?.id != null && pod.dataset.seat !== seat.id) {
    pod.dataset.seat = seat.id;
  }
  if (isSelf !== undefined) {
    pod.classList.toggle('is-self', Boolean(isSelf));
  }
  const effectiveSelf = isSelf !== undefined ? Boolean(isSelf) : pod.classList.contains('is-self');

  const effectiveOnline = isOnline !== undefined ? Boolean(isOnline) : !pod.classList.contains('is-offline');
  if (isOnline !== undefined) {
    pod.classList.toggle('is-offline', !effectiveOnline);
  }

  const identity = pod.querySelector('.fch-seat-identity');
  const frame = pod.querySelector('.fch-seat-video-frame');
  const nameRow = pod.querySelector('.fch-seat-name');
  const nameText = nameRow?.querySelector('.fch-seat-name-text');

  if (seat || name !== undefined) {
    const rawName = name !== undefined ? String(name) : String(seat?.name || '');
    const basis = floorName !== undefined ? String(floorName) : (seat?.name != null && name === undefined ? String(seat.name) : rawName);
    if (nameText) {
      const cleanSelf = rawName.trim().toLowerCase() === 'you' ? 'You' : rawName;
      const display = effectiveSelf ? cleanSelf : rawName;
      if (nameText.textContent !== display) nameText.textContent = display;
      if (nameRow) applyPlayerNameSizing(nameRow, basis || display);
    }
  }

  const badge = pod.querySelector('.fch-seat-media-badge');
  if (badge && (mediaState !== undefined || isOnline !== undefined || !badge.dataset.mediaKey)) {
    const effectiveMedia = mediaState !== undefined ? mediaState : null;
    if (mediaState !== undefined || !effectiveOnline || !badge.dataset.mediaKey || badge.dataset.mediaKey === 'away') {
      syncMediaBadge(badge, effectiveOnline, effectiveMedia);
    }
  }

  if (isTurn !== undefined && frame) {
    const turnOn = Boolean(isTurn);
    pod.classList.toggle('is-turn', turnOn);
    let beacon = frame.querySelector('.fch-turn-beacon');
    if (turnOn) {
      const label = turnLabel || (effectiveSelf ? 'YOUR TURN' : 'TURN');
      if (!beacon) {
        beacon = element('span', 'fch-turn-beacon', label);
        const nb = frame.querySelector('.fch-nerts-badge');
        if (nb) frame.insertBefore(beacon, nb);
        else frame.append(beacon);
      } else if (beacon.textContent !== label) {
        beacon.textContent = label;
      }
    } else if (beacon) {
      beacon.remove();
    }
  }

  if (nertsCount !== undefined && frame) {
    let nb = frame.querySelector('.fch-nerts-badge');
    if (nertsCount != null) {
      if (!nb) {
        nb = element('span', 'fch-nerts-badge');
        frame.append(nb);
      }
      nb.classList.toggle('urgent', nertsCount <= 3);
      const txt = String(nertsCount);
      if (nb.textContent !== txt) nb.textContent = txt;
    } else if (nb) {
      nb.remove();
    }
  }

  if (frame) {
    if (isDealer !== undefined) {
      let puck = frame.querySelector(':scope > .fch-dealer-puck');
      if (isDealer) {
        if (!puck) {
          puck = element('span', 'fch-dealer-puck', 'D');
          puck.title = 'Dealer';
          frame.append(puck);
        }
      } else if (puck) {
        puck.remove();
      }
    }

    if (pegDotColor !== undefined) {
      let dot = frame.querySelector(':scope > .fch-peg-name-dot');
      if (pegDotColor) {
        if (!dot) {
          dot = element('span', 'fch-peg-name-dot');
          frame.append(dot);
        }
        if (dot.style.background !== pegDotColor) dot.style.background = pegDotColor;
      } else if (dot) {
        dot.remove();
      }
    }

    if (deckIndex !== undefined) {
      let sw = frame.querySelector(':scope > .fch-deck-swatch');
      if (deckIndex != null) {
        if (!sw) {
          sw = element('span', 'fch-deck-swatch');
          frame.append(sw);
        }
        const key = String(deckIndex);
        if (sw.dataset.deckIndex !== key) {
          sw.dataset.deckIndex = key;
          sw.innerHTML = nertsBack(deckIndex);
        }
      } else if (sw) {
        sw.remove();
      }
    }
  }

  if (identity && (statText !== undefined || cardCount !== undefined || nertsCount !== undefined)) {
    const hasNerts = nertsCount !== undefined
      ? nertsCount != null
      : Boolean(frame?.querySelector('.fch-nerts-badge'));
    const statParts = [];
    if (statText) statParts.push(statText);
    if (cardCount != null && cardCount > 0 && !effectiveSelf && !hasNerts) {
      statParts.push(cardCount === 1 ? '1 card' : `${cardCount} cards`);
    }
    let statEl = identity.querySelector('.fch-seat-stat');
    if (statParts.length) {
      const joined = statParts.join(' · ');
      if (!statEl) {
        statEl = element('span', 'fch-seat-stat', joined);
        identity.append(statEl);
      } else if (statEl.textContent !== joined) {
        statEl.textContent = joined;
      }
    } else if (statEl) {
      statEl.remove();
    }
  }

  if (calloutText !== undefined || calloutKind !== undefined || calloutSide !== undefined) {
    const nextText = calloutText ?? '';
    const nextKind = calloutKind ?? 'brass';
    const nextSide = calloutSide ?? pod.dataset.calloutSide ?? 'below';
    pod.dataset.calloutSide = nextSide;
    pod.classList.toggle('callout-right', nextSide === 'right' && Boolean(nextText));
    pod.classList.toggle('callout-left', nextSide === 'left' && Boolean(nextText));
    pod.classList.toggle('callout-above', nextSide === 'above' && Boolean(nextText));
    let chip = pod.querySelector('.fch-callout');
    if (nextText) {
      const isRedSuitChip = nextKind === 'brass' && /[♥♦]/.test(nextText);
      const cls = `fch-callout ${nextKind}${isRedSuitChip ? ' red-suit' : ''}`;
      if (!chip) {
        chip = element('span', cls, nextText);
        pod.append(chip);
      } else {
        if (chip.className !== cls) chip.className = cls;
        if (chip.textContent !== nextText) chip.textContent = nextText;
      }
    } else if (chip) {
      chip.remove();
    }
  }

  return pod;
}

export function renderSeatPod(
  seat,
  {
    floorName,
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
    deckIndex = null,
    calloutText = '',
    calloutKind = 'brass',
    calloutSide = 'below',
  } = {},
) {
  const pod = element('div', 'fch-seat-pod');
  pod.dataset.seat = seat.id;

  const identity = element('div', 'fch-seat-identity');
  const frame = element('div', 'fch-seat-video-frame');
  const inner = element('div', 'fch-seat-video-inner');
  const badge = element('span', 'fch-seat-media-badge');
  const nameRow = element('span', 'fch-seat-name');
  const nameText = element('span', 'fch-seat-name-text');
  nameRow.append(nameText);
  inner.append(badge, nameRow);
  frame.append(inner);
  identity.append(frame);
  pod.append(identity);

  return patchSeatPod(pod, {
    seat,
    floorName,
    isSelf,
    isTurn,
    turnLabel,
    isDealer,
    isOnline,
    mediaState,
    statText,
    cardCount,
    pegDotColor,
    nertsCount,
    deckIndex,
    calloutText,
    calloutKind,
    calloutSide,
  });
}

function partitionOpponents(opponents) {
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
  return { leftSeats, topSeats, rightSeats };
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
  const { leftSeats, topSeats, rightSeats } = partitionOpponents(opponents);

  const makePod = (seat, calloutSide) => {
    const props = seatProps ? seatProps(seat) : {};
    return renderSeatPod(seat, {
      isOnline: onlineSet.has(seat.id),
      mediaState: video?.getSeatMediaState?.(seat.id),
      calloutSide,
      ...props,
    });
  };

  const table = element('div', 'fch-parlor-table' + (extraClass ? ` ${extraClass}` : ''));
  table.style.setProperty('--chairs', Math.max(1, Math.min(4, opponents.length)));

  if (topSeats.length) {
    const topRow = element('div', 'fch-perimeter-top');
    for (const s of topSeats) topRow.append(makePod(s, 'below'));
    table.append(topRow);
  }

  const hasSides = leftSeats.length > 0 || rightSeats.length > 0;
  const middle = element('div', 'fch-perimeter-middle' + (hasSides ? '' : ' no-sides'));

  if (hasSides) {
    const leftCol = element('div', 'fch-side-col');
    for (const s of leftSeats) leftCol.append(makePod(s, 'below'));
    middle.append(leftCol);
  }

  const arena = element('div', 'fch-arena-center');
  if (centerEl) arena.append(centerEl);
  middle.append(arena);

  if (hasSides) {
    const rightCol = element('div', 'fch-side-col');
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
  deckIndex = null,
  selfCompanionEl = null,
  fanEl = null,
  utilityEl = null,
  prefs = null,
}) {
  const dock = element('div', 'fch-player-dock' + (prefs?.handedness === 'left' ? ' left-handed' : ''));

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
      deckIndex,
      calloutText,
      calloutKind,
      calloutSide: 'above',
    },
  );
  selfPod.classList.add('fch-self-chair');

  let selfSlot = selfPod;
  if (selfCompanionEl) {
    const group = element('div', 'fch-self-companion-group fch-self-chair');
    selfPod.classList.remove('fch-self-chair');
    group.append(selfPod, selfCompanionEl);
    selfSlot = group;
  }

  const fanWrap = element('div', 'fch-dock-fan-wrap');
  if (fanEl) fanWrap.append(fanEl);

  const utilWrap = element('div', 'fch-dock-utility');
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

// MARK: - Shared Persistent Keyed Tabletop Scaffold

/**
 * Create or reuse a persistent keyed tabletop scaffold inside `root`.
 *
 * `buildShell(helpers)` runs only on initial mount, when `reset` is true (`ctx.newGame`),
 * when `key` (seated roster signature) changes, or if the mounted anchor was detached.
 * Live WebRTC `<video>` elements inside keyed `.fch-seat-pod`s and persistent sub-region
 * containers (like zoomed boards or wash arenas) remain mounted across every server tick.
 */
export function mountTableScaffold(root, scope, buildShell, { key = '', reset = false } = {}) {
  const bucket = getRootState(root, () => ({ scaffold: null }), `scaffold:${scope}`);
  let sc = bucket.scaffold;
  const needsMount = !sc || reset || sc.key !== key || !sc.anchor || !root.contains(sc.anchor);

  if (needsMount) {
    const pods = new Map();
    const slots = new Map();

    const seatPod = (seat, opts = {}) => {
      const pod = renderSeatPod(seat, opts);
      pods.set(seat.id, pod);
      return pod;
    };

    const parlor = ({
      seats,
      orderedSeatIds,
      mySeatId,
      onlineSeatIds,
      video,
      extraClass = '',
      uniformLayout = null,
    }) => {
      const { opponents } = seatsClockwiseFrom(seats, orderedSeatIds, mySeatId);
      const onlineSet = new Set(onlineSeatIds || (seats || []).map((s) => s.id));

      const makePod = (seat) => seatPod(seat, {
        isOnline: onlineSet.has(seat.id),
        mediaState: video?.getSeatMediaState?.(seat.id),
        calloutSide: 'below',
      });

      const table = element(
        'div',
        'fch-parlor-table'
          + (extraClass ? ` ${extraClass}` : '')
          + (uniformLayout ? ` is-uniform layout-${uniformLayout}` : ''),
      );
      table.style.setProperty('--chairs', Math.max(1, Math.min(4, opponents.length)));

      let seatsGrid = null;
      const arenaCenter = element('div', 'fch-arena-center');

      if (uniformLayout) {
        seatsGrid = element('div', `fch-uniform-seats layout-${uniformLayout}`);
        for (const s of opponents) seatsGrid.append(makePod(s));
        table.append(seatsGrid, arenaCenter);
      } else {
        const { leftSeats, topSeats, rightSeats } = partitionOpponents(opponents);
        if (topSeats.length) {
          const topRow = element('div', 'fch-perimeter-top');
          for (const s of topSeats) topRow.append(makePod(s));
          table.append(topRow);
        }

        const hasSides = leftSeats.length > 0 || rightSeats.length > 0;
        const middle = element('div', 'fch-perimeter-middle' + (hasSides ? '' : ' no-sides'));

        if (hasSides) {
          const leftCol = element('div', 'fch-side-col');
          for (const s of leftSeats) leftCol.append(makePod(s));
          middle.append(leftCol);
        }

        middle.append(arenaCenter);

        if (hasSides) {
          const rightCol = element('div', 'fch-side-col');
          for (const s of rightSeats) rightCol.append(makePod(s));
          middle.append(rightCol);
        }

        table.append(middle);
      }

      const patchOpponents = ({
        seats: nextSeats,
        orderedSeatIds: nextOrdered,
        mySeatId: nextMe,
        onlineSeatIds: nextOnline,
        video: nextVideo,
        seatProps,
      }) => {
        const { opponents: nextOpps } = seatsClockwiseFrom(nextSeats, nextOrdered, nextMe);
        const nextOnlineSet = new Set(nextOnline || (nextSeats || []).map((s) => s.id));
        for (const seat of nextOpps) {
          const pod = pods.get(seat.id);
          if (!pod) continue;
          const props = seatProps ? seatProps(seat) : {};
          patchSeatPod(pod, {
            seat,
            isOnline: nextOnlineSet.has(seat.id),
            mediaState: nextVideo?.getSeatMediaState?.(seat.id) ?? null,
            calloutSide: 'below',
            ...props,
          });
        }
      };

      return { table, arenaCenter, opponents, patchOpponents, seatsGrid };
    };

    const dock = ({
      mySeatId,
      myName,
      myFloorName,
      video = null,
      prefs = null,
      extraClass = '',
      externalSelfSlot = false,
    } = {}) => {
      const dockEl = element(
        'div',
        'fch-player-dock'
          + (extraClass ? ` ${extraClass}` : '')
          + (externalSelfSlot ? ' no-self-slot' : '')
          + (prefs?.handedness === 'left' ? ' left-handed' : ''),
      );
      const selfCalloutSide = externalSelfSlot ? 'below' : 'above';
      const selfPod = seatPod(
        { id: mySeatId || 'me', name: myName || 'You' },
        {
          floorName: myFloorName ?? myName ?? 'You',
          isSelf: true,
          isOnline: true,
          mediaState: video?.getSeatMediaState?.(mySeatId) ?? null,
          calloutSide: selfCalloutSide,
        },
      );
      // Permanent companion group keeps selfPod at a stable parent so adding/removing
      // companion nodes (e.g. Cribbage dealer crib stack) never detaches live <video>.
      const selfSlot = element('div', 'fch-self-companion-group fch-self-chair');
      selfSlot.append(selfPod);
      let companionEl = null;

      const fanWrap = element('div', 'fch-dock-fan-wrap');
      const utilWrap = element('div', 'fch-dock-utility');
      if (externalSelfSlot) {
        dockEl.append(fanWrap, utilWrap);
      } else {
        dockEl.append(selfSlot, fanWrap, utilWrap);
      }

      const patchDock = ({
        mySeatId: nextId = mySeatId,
        myName: nextName = myName,
        myFloorName: nextFloorName,
        video: nextVideo = null,
        prefs: nextPrefs = null,
        isTurn = false,
        turnLabel = 'YOUR TURN',
        isDealer = false,
        statText = '',
        calloutText = '',
        calloutKind = 'brass',
        pegDotColor = null,
        nertsCount = null,
        deckIndex = null,
        selfCompanionEl = null,
        fanEl = null,
        utilityEl = null,
      } = {}) => {
        dockEl.classList.toggle('left-handed', nextPrefs?.handedness === 'left');
        patchSeatPod(selfPod, {
          seat: { id: nextId || 'me', name: nextName || 'You' },
          floorName: nextFloorName ?? myFloorName ?? nextName ?? 'You',
          isSelf: true,
          isOnline: true,
          mediaState: nextVideo?.getSeatMediaState?.(nextId) ?? null,
          isTurn,
          turnLabel,
          isDealer,
          statText,
          pegDotColor,
          nertsCount,
          deckIndex,
          calloutText,
          calloutKind,
          calloutSide: selfCalloutSide,
        });
        if (companionEl && companionEl !== selfCompanionEl) {
          companionEl.remove();
          companionEl = null;
        }
        if (selfCompanionEl && selfCompanionEl !== companionEl) {
          selfSlot.append(selfCompanionEl);
          companionEl = selfCompanionEl;
        }
        if (fanEl) {
          if (fanWrap.firstChild !== fanEl || fanWrap.childNodes.length !== 1) {
            fanWrap.replaceChildren(fanEl);
          }
        } else if (fanWrap.childNodes.length) {
          fanWrap.replaceChildren();
        }
        if (utilityEl) {
          if (utilWrap.firstChild !== utilityEl || utilWrap.childNodes.length !== 1) {
            utilWrap.replaceChildren(utilityEl);
          }
        } else if (utilWrap.childNodes.length) {
          utilWrap.replaceChildren();
        }
      };

      return { dock: dockEl, selfSlot, selfPod, fanWrap, utilWrap, patchDock };
    };

    const built = buildShell({ seatPod, parlor, dock });
    const nodes = (built.nodes || []).filter(Boolean);
    root.replaceChildren(...nodes);

    sc = Object.assign(built, {
      key,
      anchor: built.anchor || nodes[0] || null,
      pods,
      slots,
      mountedFresh: true,
      patchSeat(seatId, opts) {
        const pod = pods.get(seatId);
        return pod ? patchSeatPod(pod, opts) : null;
      },
      getSlot(name) {
        const existing = slots.get(name);
        return existing && existing.parentNode === root ? existing : null;
      },
      syncSlot(name, node, beforeEl = null) {
        const prev = slots.get(name);
        if (!node) {
          if (prev && prev.parentNode === root) prev.remove();
          slots.delete(name);
          return null;
        }
        if (prev && prev !== node && prev.parentNode === root) {
          prev.replaceWith(node);
        } else if (node.parentNode !== root) {
          if (beforeEl && beforeEl.parentNode === root) root.insertBefore(node, beforeEl);
          else root.prepend(node);
        }
        slots.set(name, node);
        return node;
      },
    });
    bucket.scaffold = sc;
  } else {
    sc.mountedFresh = false;
  }

  return sc;
}

// MARK: - Unobtrusive Non-Reflowing Tabletop Toasts

function ensureTableToastEl(root) {
  if (typeof document === 'undefined') return null;
  const host = root?.closest?.('.table-view') || document.body;
  let el = document.getElementById('fch-table-toast');
  if (!el) {
    el = document.createElement('div');
    el.id = 'fch-table-toast';
    el.className = 'fch-table-toast';
    el.setAttribute('role', 'status');
    el.setAttribute('aria-live', 'polite');
    el.setAttribute('aria-atomic', 'true');
    el.hidden = true;
    host.append(el);
  } else if (host && el.parentElement !== host) {
    host.append(el);
  }
  return el;
}

export function clearTableToast(root, { resetKey = false } = {}) {
  const state = getRootState(root, () => ({ lastKey: null, timer: null }), 'toast');
  if (state.timer != null) {
    clearTimeout(state.timer);
    state.timer = null;
  }
  if (resetKey) state.lastKey = null;
  if (typeof document === 'undefined') return;
  const el = document.getElementById('fch-table-toast');
  if (el) {
    el.classList.remove('is-visible');
    el.hidden = true;
    el.replaceChildren();
  }
}

export function showTableToast(root, title, { key = '', detail = '', tone = 'info', duration = 4200 } = {}) {
  if (!title) return;
  const state = getRootState(root, () => ({ lastKey: null, timer: null }), 'toast');
  const dedupeKey = key || `${tone}|${title}|${detail}`;
  if (state.lastKey === dedupeKey) return;
  state.lastKey = dedupeKey;
  const el = ensureTableToastEl(root);
  if (!el) return;
  if (state.timer != null) {
    clearTimeout(state.timer);
    state.timer = null;
  }
  el.dataset.tone = tone;
  el.replaceChildren(element('span', 'fch-toast-title', title));
  if (detail) {
    el.append(element('span', 'fch-toast-sep', '·'), element('span', 'fch-toast-detail', detail));
  }
  el.hidden = false;
  // Trigger opacity transition on next frame when motion is enabled.
  el.classList.remove('is-visible');
  void el.offsetWidth;
  el.classList.add('is-visible');
  if (duration > 0) {
    state.timer = setTimeout(() => {
      state.timer = null;
      el.classList.remove('is-visible');
      setTimeout(() => {
        if (!el.classList.contains('is-visible')) {
          el.hidden = true;
        }
      }, 220);
    }, duration);
  }
}
