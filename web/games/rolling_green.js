import { confirmChoice } from '../settings.js';
import { nertsBack, pip } from './pitch-deck.js';
import {
  cardParts,
  orderRollingGreenHand,
  cardName,
  renderCardEl,
} from './cards.js';
import { renderHeldFan, attachCardInteractions, bindRootClear } from './hand.js';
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
} from './table.js';

const washPrintCache = new Map();

function deckPrintUrl(deckIndex) {
  const idx = ((Number(deckIndex) || 0) % 8 + 8) % 8;
  if (!washPrintCache.has(idx)) {
    washPrintCache.set(idx, `url("data:image/svg+xml,${encodeURIComponent(nertsBack(idx))}")`);
  }
  return washPrintCache.get(idx);
}

function rgStateFor(root) {
  return getRootState(root, () => ({
    handSortMode: 'bySuit',
    selectedCardIds: new Set(),
    pendingMeldCardIds: null,
    lastRoundKey: '',
    deferredRerender: false,
    submittingVersion: -1,
    unlockSingleSubmit: null,
  }), 'rolling_green');
}

function signedPoints(n) {
  if (n == null) return '';
  if (n < 0) return `−${Math.abs(n)}`;
  if (n > 0) return `+${n}`;
  return '0';
}

// Every push brings another view. Update the same cards in place to preserve
// the overlapping pile, pointer capture, distinct deck backs, and movement in progress.
function washArena(signature, circle, legal, sendAction) {
  const arena = document.createElement('div');
  arena.className = 'wash-arena';
  arena.setAttribute('role', 'img');
  arena.setAttribute('aria-label', `${circle.length} cards face down`);
  const cards = new Map();
  const wash = {
    signature,
    arena,
    sendAction,
    quickBtn: null,
    dealBtn: null,
    move(next) {
      const nextIds = new Set();
      for (const c of next) {
        nextIds.add(c.id);
        let card = cards.get(c.id);
        if (!card) {
          const node = document.createElement('div');
          node.className = 'wash-card';
          node.style.setProperty('--wash-print', deckPrintUrl(c.deck_index));
          arena.append(node);
          card = { node, angle: c.angle, deckIndex: c.deck_index };
          cards.set(c.id, card);
        } else if (card.deckIndex !== c.deck_index) {
          card.deckIndex = c.deck_index;
          card.node.style.setProperty('--wash-print', deckPrintUrl(c.deck_index));
        }
        const delta = c.angle - card.angle;
        card.angle += Math.atan2(Math.sin(delta), Math.cos(delta));
        const style = card.node.style;
        style.left = `${50 + c.x * 43}%`;
        style.top = `${50 + c.y * 43}%`;
        style.rotate = `${card.angle}rad`;
        style.zIndex = c.z_order;
      }
      // Prune removed cards from the DOM and map
      for (const [id, entry] of cards) {
        if (!nextIds.has(id)) {
          entry.node.remove();
          cards.delete(id);
        }
      }
      arena.setAttribute('aria-label', `${next.length} cards face down`);
    },
  };
  wash.move(circle);
  if (legal.push_wash) {
    arena.classList.add('can-wash');
    const position = (e) => {
      const r = arena.getBoundingClientRect();
      return {
        x: ((e.clientX - r.left) / r.width - 0.5) / 0.43,
        y: ((e.clientY - r.top) / r.height - 0.5) / 0.43,
      };
    };
    let start;
    arena.onpointerdown = (e) => {
      if (!e.isPrimary || e.button !== 0) return;
      arena.setPointerCapture(e.pointerId);
      start = position(e);
    };
    arena.onpointermove = (e) => {
      if (!start || !arena.hasPointerCapture(e.pointerId)) return;
      const pt = position(e);
      const dx = pt.x - start.x;
      const dy = pt.y - start.y;
      if (Math.hypot(dx, dy) <= 0.06) return;
      if (Math.hypot(start.x, start.y) <= 1.32) {
        wash.sendAction({ action: 'push_wash', ...start, dx, dy, radius: 0.32 });
      }
      start = pt;
    };
    arena.onlostpointercapture = () => { start = null; };
  }
  return wash;
}

export function renderRollingGreen(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const circle = st.circle || st.wash_circle || [];
  const handRaw = st.your_hand || st.hand || [];
  const rgState = rgStateFor(root);
  const orderedHand = orderRollingGreenHand(handRaw, rgState.handSortMode);
  const centerCards = st.center_cards || st.table_cards || [];
  const melds = st.melds || [];
  const players = st.players || [];
  const legal = view.legal_actions || {};
  const orderedSeats = players.length ? players.map((p) => p.seat_id) : seats.map((s) => s.id);
  const activeSeats = view.active_seats || [];
  const usesTurnBeacon = view.phase === 'play' && Boolean(st.rules?.turn_based_play);
  const myTurn = usesTurnBeacon && activeSeats.includes(me);
  const canActPlay = view.phase === 'play' && !view.finished && (!st.rules?.turn_based_play || activeSeats.includes(me));

  const roundKey = `${me}:${st.round || 1}:${view.phase}`;
  if (ctx.newGame || view.version !== rgState.submittingVersion) {
    rgState.unlockSingleSubmit?.();
    rgState.unlockSingleSubmit = null;
    rgState.submittingVersion = -1;
  }
  if (ctx.newGame || roundKey !== rgState.lastRoundKey) {
    rgState.lastRoundKey = roundKey;
    rgState.selectedCardIds.clear();
    rgState.pendingMeldCardIds = null;
    rgState.deferredRerender = false;
  }
  const handIds = new Set(handRaw.map((c) => c.id));
  if (rgState.pendingMeldCardIds) {
    if (rgState.pendingMeldCardIds.some((id) => !handIds.has(id))) {
      rgState.selectedCardIds.clear();
      rgState.pendingMeldCardIds = null;
    }
  }
  for (const id of [...rgState.selectedCardIds]) {
    if (!handIds.has(id)) rgState.selectedCardIds.delete(id);
  }

  const playerMap = new Map(players.map((p) => [p.seat_id, p]));
  const history = (st.round_history && st.round_history.length)
    ? st.round_history
    : (st.last_round_summary ? [st.last_round_summary] : []);
  const scoring = view.phase !== 'wash' && view.phase !== 'play';

  const sendLocked = (container, payload) => {
    lockActionButtons(container);
    sendAction(payload);
  };

  const buildRGPad = () => {
    const maxScore = players.length
      ? Math.max(...players.map((p) => p.score ?? 0))
      : 0;
    const winnerSet = new Set(view.finished ? players.filter((p) => (p.score ?? 0) === maxScore).map((p) => p.seat_id) : []);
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
          note: delta != null ? signedPoints(delta) : '',
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && winnerSet.has(p.seat_id),
        };
      }
      return { cells };
    });
    return renderPaperScorePad({ columns, rows });
  };
  const openScore = () => openPaperPadOverlay(buildRGPad(), ctx.previousGames);
  ctx.setScoreSheet?.(openScore);

  const rosterKey = JSON.stringify([me, orderedSeats]);
  const sc = mountTableScaffold(root, 'rolling_green', ({ parlor, dock }) => {
    const p = parlor({
      seats,
      orderedSeatIds: orderedSeats,
      mySeatId: me,
      onlineSeatIds,
      video,
    });
    const d = dock({
      mySeatId: me,
      myName: seatName(seats, me),
      video,
      prefs,
    });
    return {
      nodes: [p.table, d.dock],
      anchor: p.table,
      parlor: p,
      dock: d,
      wash: null,
      lastCenterSig: '',
      lastFanSig: '',
      curFanEl: null,
      meldsEntries: [],
      actRowEl: null,
      latest: null,
      syncSelection: null,
    };
  }, { key: rosterKey, reset: Boolean(ctx.newGame) });

  // Peeking-Edge Score Sheet (hidden when full score sheet is already visible)
  if (!scoring) {
    const priorsFor = (sid) => history
      .map((r) => r.cumulative_scores?.[sid])
      .filter((v) => v != null)
      .slice(0, -1)
      .slice(-2);
    const { opponents } = seatsClockwiseFrom(seats, orderedSeats, me);
    const nextOpp = opponents[0];
    sc.syncSlot('scorePeek', renderPeekingScoreEdge({
      mode: 'individual',
      myLabel: cleanSeatLabel(seats, me, me),
      myScore: playerMap.get(me)?.score ?? view.scores?.[me] ?? 0,
      myPriorScores: priorsFor(me),
      nextLabel: nextOpp ? cleanSeatLabel(seats, nextOpp.id, me) : '',
      nextScore: nextOpp ? (playerMap.get(nextOpp.id)?.score ?? view.scores?.[nextOpp.id] ?? 0) : null,
      nextPriorScores: nextOpp ? priorsFor(nextOpp.id) : [],
      onClick: openScore,
    }), sc.parlor.table);
  } else {
    sc.syncSlot('scorePeek', null, sc.parlor.table);
  }

  if (view.phase === 'play' && legal.end_round && ctx.setTableMenuContent) {
    const endBtn = document.createElement('button');
    endBtn.type = 'button';
    endBtn.className = 'danger menu-row-btn';
    endBtn.textContent = 'End round & score';
    endBtn.onclick = async () => {
      if (!await confirmChoice({
        title: 'End this round?',
        action: 'End round & score',
        message: 'Everyone stops playing. Cards left in hand count against each player’s score.',
        danger: true,
      })) return;
      if (!endBtn.isConnected) return;
      ctx.closeTableMenu?.();
      sendLocked(endBtn, { action: 'end_round' });
    };
    ctx.setTableMenuContent('This Round', [endBtn]);
  }

  const canCenter = Boolean(canActPlay && legal.play_to_center);
  const canDiscard = Boolean(canActPlay && legal.discard);
  const unambiguousSingleAction = (canCenter && !canDiscard)
    ? 'play_to_center'
    : (canDiscard && !canCenter ? 'discard' : null);
  const swipeAction = unambiguousSingleAction || (canCenter ? 'play_to_center' : 'discard');

  const commitSingleCard = (cardId, action) => {
    const fan = sc.curFanEl;
    if (fan?.dataset.submitting === 'true' || fan?.inert) return;
    if (fan) fan.dataset.submitting = 'true';
    rgState.submittingVersion = view.version;
    rgState.selectedCardIds.clear();
    rgState.pendingMeldCardIds = null;
    sc.syncSelection?.();
    rgState.unlockSingleSubmit?.();
    const timer = setTimeout(() => {
      if (fan?.isConnected) delete fan.dataset.submitting;
      rgState.submittingVersion = -1;
    }, 1500);
    let observer = null;
    const cleanup = () => {
      clearTimeout(timer);
      observer?.disconnect();
      if (rgState.unlockSingleSubmit === cleanup) rgState.unlockSingleSubmit = null;
    };
    const fb = typeof document !== 'undefined' ? document.getElementById('table-feedback') : null;
    if (fb && typeof MutationObserver !== 'undefined') {
      observer = new MutationObserver(() => {
        if (fb.textContent && fb.textContent.trim()) {
          if (fan?.isConnected) delete fan.dataset.submitting;
          rgState.submittingVersion = -1;
          cleanup();
        }
      });
      observer.observe(fb, { childList: true, characterData: true, subtree: true });
    }
    rgState.unlockSingleSubmit = cleanup;
    sendAction({ action, card_id: cardId });
  };

  sc.latest = {
    ctx,
    canActPlay,
    canCenter,
    canDiscard,
    unambiguousSingleAction,
    swipeAction,
    handRaw,
    legal,
    toggleCard(cardId) {
      const cur = sc.latest;
      if (!cur.canActPlay) return;
      rgState.pendingMeldCardIds = null;
      if (rgState.selectedCardIds.has(cardId)) {
        if (rgState.selectedCardIds.size === 1 && cur.unambiguousSingleAction) {
          commitSingleCard(cardId, cur.unambiguousSingleAction);
          return;
        }
        rgState.selectedCardIds.delete(cardId);
      } else {
        rgState.selectedCardIds.add(cardId);
      }
      sc.syncSelection?.();
    },
    commitSingle(cardId, action) {
      commitSingleCard(cardId, action);
    },
    flushDeferred() {
      if (rgState.deferredRerender) {
        rgState.deferredRerender = false;
        sc.latest?.ctx.rerender();
      }
    },
  };

  let reuseWash = false;
  let wash = null;
  if (view.phase === 'wash') {
    // Keep wash teardown signature strictly independent of peer online/media/score updates so active drags never break
    const washSig = JSON.stringify([roundKey, Boolean(legal.push_wash)]);
    if (!ctx.newGame && sc.wash?.signature === washSig && sc.parlor.arenaCenter.contains(sc.wash.arena)) {
      sc.wash.sendAction = sendAction;
      sc.wash.move(circle);
      if (sc.wash.quickBtn) sc.wash.quickBtn.disabled = !legal.quick_wash;
      if (sc.wash.dealBtn) sc.wash.dealBtn.disabled = !legal.start_deal;
      reuseWash = true;
    } else {
      wash = washArena(washSig, circle, legal, sendAction);
      sc.wash = wash;
    }
  } else {
    sc.wash = null;
  }

  // Structural signature for play/summary center (excludes local selectedCardIds so card toggles never rebuild arenaCenter!)
  const centerSig = view.phase === 'wash'
    ? `wash:${roundKey}:${Boolean(legal.push_wash)}`
    : (view.phase === 'play'
      ? JSON.stringify([
          roundKey,
          canActPlay,
          circle.length,
          circle.length ? circle[circle.length - 1].deck_index : null,
          centerCards.map((c) => c.card?.id),
          st.discard_top?.id ?? null,
          st.discard_count ?? 0,
          melds.map((m) => [m.id, m.owner_seat, Boolean(m.shared), (m.cards || []).map((c) => c.id)]),
          Boolean(legal.draw_from_circle),
          Boolean(legal.claim_center),
          Boolean(legal.draw_from_discard),
          Boolean(legal.play_meld),
          Boolean(legal.play_to_center),
          Boolean(legal.discard),
        ])
      : JSON.stringify([roundKey, view.version, Boolean(view.finished), Boolean(legal.next_wash), Boolean(legal.finish_session)]));

  if (!reuseWash && (view.phase === 'wash' || sc.lastCenterSig !== centerSig || !sc.parlor.arenaCenter.childNodes.length)) {
    sc.lastCenterSig = centerSig;
    sc.meldsEntries = [];
    sc.actRowEl = null;

    const centerEl = document.createElement('div');
    centerEl.style.width = '100%';
    centerEl.style.display = 'flex';
    centerEl.style.flexDirection = 'column';
    centerEl.style.alignItems = 'center';
    centerEl.style.gap = '10px';

    if (view.phase === 'wash') {
      centerEl.append(wash.arena);
      const washControls = document.createElement('div');
      washControls.className = 'fch-row';
      washControls.style.justifyContent = 'center';

      const quick = document.createElement('button');
      quick.type = 'button';
      quick.className = 'btn';
      quick.textContent = 'Swirl Wash';
      quick.disabled = !legal.quick_wash;
      quick.onclick = () => wash.sendAction({ action: 'quick_wash' });

      const deal = document.createElement('button');
      deal.type = 'button';
      deal.className = 'btn primary';
      deal.disabled = !legal.start_deal;
      deal.textContent = 'Practice deal';
      deal.onclick = () => {
        lockActionButtons(deal);
        wash.sendAction({ action: 'start_deal' });
      };

      wash.quickBtn = quick;
      wash.dealBtn = deal;
      washControls.append(quick, deal);
      centerEl.append(washControls);
    } else if (view.phase === 'play') {
      const tableRow = document.createElement('div');
      tableRow.className = 'fch-row';
      tableRow.style.justifyContent = 'center';
      tableRow.style.gap = '20px';

      const drawSlot = document.createElement('div');
      drawSlot.className = 'fch-trick-slot';
      if (circle.length > 0) {
        const circlePile = document.createElement('div');
        circlePile.className = 'fch-pile-stack' + (circle.length > 1 ? ' is-stacked' : '');
        const topCircleDeck = circle[circle.length - 1].deck_index;
        circlePile.append(renderCardEl(null, {
          back: true,
          compact: true,
          deckIndex: topCircleDeck,
          playable: Boolean(legal.draw_from_circle),
          onClick: legal.draw_from_circle
            ? () => sendLocked(circlePile, { action: 'draw_from_circle', card_id: null })
            : null,
        }));
        drawSlot.append(circlePile);
      } else {
        const emptyCircle = document.createElement('div');
        emptyCircle.className = 'fch-card compact dimmed rg-empty-pile';
        emptyCircle.setAttribute('aria-label', 'Circle empty');
        drawSlot.append(emptyCircle);
      }
      const dLbl = document.createElement('span');
      dLbl.className = 'muted';
      dLbl.textContent = `Circle (${circle.length})`;
      drawSlot.append(dLbl);
      tableRow.append(drawSlot);

      if (centerCards.length > 0) {
        const centerSlot = document.createElement('div');
        centerSlot.className = 'fch-trick-slot';
        const centerPile = document.createElement('div');
        centerPile.className = 'fch-pile-stack' + (centerCards.length > 1 ? ' is-stacked' : '');
        const canClaim = Boolean(legal.claim_center);
        const doClaim = () => sendLocked(centerSlot, { action: 'claim_center' });
        centerPile.append(renderCardEl(centerCards[centerCards.length - 1].card, {
          compact: true,
          playable: canClaim,
          onClick: canClaim ? doClaim : null,
        }));
        centerSlot.append(centerPile);
        if (canClaim) {
          const claim = document.createElement('button');
          claim.type = 'button';
          claim.className = 'btn primary';
          claim.style.minHeight = '40px';
          claim.style.padding = '8px 14px';
          claim.style.fontSize = '.86rem';
          claim.textContent = `Claim (${centerCards.length})`;
          claim.onclick = doClaim;
          centerSlot.append(claim);
        } else {
          const cLbl = document.createElement('span');
          cLbl.className = 'muted';
          cLbl.textContent = `Center (${centerCards.length})`;
          centerSlot.append(cLbl);
        }
        tableRow.append(centerSlot);
      }

      const discSlot = document.createElement('div');
      discSlot.className = 'fch-trick-slot';
      if (st.discard_top) {
        const discPile = document.createElement('div');
        discPile.className = 'fch-pile-stack' + ((st.discard_count || 0) > 1 ? ' is-stacked' : '');
        discPile.append(renderCardEl(st.discard_top, {
          compact: true,
          playable: Boolean(legal.draw_from_discard),
          onClick: legal.draw_from_discard ? () => sendLocked(discPile, { action: 'draw_from_discard' }) : null,
        }));
        discSlot.append(discPile);
      } else {
        const empty = document.createElement('div');
        empty.className = 'fch-card compact dimmed rg-empty-pile';
        discSlot.append(empty);
      }
      const discLbl = document.createElement('span');
      discLbl.className = 'muted';
      discLbl.textContent = legal.draw_from_discard
        ? 'Draw discard'
        : ((st.discard_count || 0) > 0 ? `Discard (${st.discard_count})` : 'Discard');
      discSlot.append(discLbl);
      tableRow.append(discSlot);
      centerEl.append(tableRow);

      if (melds.length) {
        const mRow = document.createElement('div');
        mRow.className = 'fch-row rg-melds-row';
        for (const m of melds) {
          const canOwnOrShared = Boolean(m.shared || m.owner_seat === me);
          const fan = document.createElement('div');
          fan.className = 'rg-meld-fan';
          for (const c of m.cards || []) {
            fan.append(renderCardEl(c, { compact: true }));
          }
          const submitExtend = () => {
            const ids = [...rgState.selectedCardIds];
            if (!ids.length) return;
            rgState.pendingMeldCardIds = ids;
            sendLocked(mRow, { action: 'play_meld', card_ids: ids, target_meld_id: m.id, shared: Boolean(m.shared) });
          };
          const addBtn = document.createElement('button');
          addBtn.type = 'button';
          addBtn.className = 'rg-meld-add-chip';
          addBtn.style.border = '0';
          addBtn.style.cursor = 'pointer';
          addBtn.style.minHeight = '32px';
          addBtn.hidden = true;
          addBtn.onclick = submitExtend;
          fan.append(addBtn);
          sc.meldsEntries.push({ fan, addBtn, canOwnOrShared, submitExtend });
          mRow.append(fan);
        }
        centerEl.append(mRow);
      }

      const actRow = document.createElement('div');
      actRow.className = 'fch-row rg-action-row';
      actRow.hidden = true;
      sc.actRowEl = actRow;
      centerEl.append(actRow);
    } else {
      const wrap = document.createElement('div');
      wrap.className = 'rg-summary-wrap';

      // Show revealed hands from round end for transparent family verification
      if (st.revealed_hands && typeof st.revealed_hands === 'object') {
        const entries = orderedSeats
          .filter((sid) => Object.prototype.hasOwnProperty.call(st.revealed_hands, sid))
          .map((sid) => [sid, st.revealed_hands[sid] || []]);
        if (entries.length) {
          const revBox = document.createElement('div');
          revBox.className = 'rg-revealed-hands';
          for (const [sid, cards] of entries) {
            const row = document.createElement('div');
            row.className = 'rg-revealed-row';
            const lbl = document.createElement('span');
            lbl.className = 'rg-revealed-name';
            lbl.textContent = cleanSeatLabel(seats, sid, me);
            row.append(lbl);
            if (!cards.length) {
              const out = document.createElement('span');
              out.className = 'rg-revealed-out';
              out.textContent = 'Out!';
              row.append(out);
            } else {
              const fan = document.createElement('div');
              fan.className = 'rg-meld-fan rg-revealed-fan';
              for (const item of orderRollingGreenHand(cards, 'bySuit')) {
                fan.append(renderCardEl(item.card, { compact: true }));
              }
              row.append(fan);
            }
            revBox.append(row);
          }
          wrap.append(revBox);
        }
      }

      wrap.append(buildRGPad());

      if (legal.next_wash || legal.finish_session) {
        const btnRow = document.createElement('div');
        btnRow.className = 'fch-row rg-summary-actions';
        if (legal.next_wash) {
          const next = document.createElement('button');
          next.type = 'button';
          next.className = 'btn primary';
          next.textContent = 'Wash Next Round';
          next.onclick = () => sendLocked(btnRow, { action: 'next_wash' });
          btnRow.append(next);
        }
        if (legal.finish_session) {
          const fin = document.createElement('button');
          fin.type = 'button';
          fin.className = 'btn subtle';
          fin.textContent = 'Finish Session';
          fin.onclick = () => sendLocked(btnRow, { action: 'finish_session' });
          btnRow.append(fin);
        }
        wrap.append(btnRow);
      }
      replayOnTable(wrap, view, ctx);
      centerEl.append(wrap);
    }

    sc.parlor.arenaCenter.replaceChildren(centerEl);
  }

  sc.parlor.patchOpponents({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
    seatProps: (seat) => {
      const p = playerMap.get(seat.id);
      const isTurn = usesTurnBeacon && activeSeats.includes(seat.id);
      return {
        isTurn,
        turnLabel: 'PLAYING',
        statText: `${p?.score ?? view.scores?.[seat.id] ?? 0} pts`,
        cardCount: view.phase === 'wash' ? null : (p?.hand_count ?? 0),
      };
    },
  });

  // Ceramic-Ivory `Suit | Rank` Sort Toggle Pill beside the Jumbo Hand Fan
  let sortPill = null;
  if (orderedHand.length && view.phase === 'play') {
    sortPill = document.createElement('div');
    sortPill.className = 'sort-pill-group';
    for (const [modeKey, label] of [['bySuit', 'Suit'], ['byRank', 'Rank']]) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'sort-pill-btn' + (rgState.handSortMode === modeKey ? ' active' : '');
      b.textContent = label;
      b.onclick = () => { rgState.handSortMode = modeKey; rerender(); };
      sortPill.append(b);
    }
  }

  // Structural fan signature excludes local selectedCardIds so card toggles patch smoothly in place!
  const fanSig = JSON.stringify([
    roundKey,
    rgState.handSortMode,
    canActPlay,
    canCenter,
    canDiscard,
    unambiguousSingleAction,
    prefs?.handedness || 'right',
    prefs?.index_size || 'large',
    Boolean(prefs?.high_contrast),
    orderedHand.map((x) => x.card.id),
  ]);

  let fanEl = sc.curFanEl;
  const activeSwipe = Boolean(sc.dock.fanWrap.querySelector('.pulling'));
  if (!orderedHand.length) {
    sc.lastFanSig = '';
    sc.curFanEl = null;
    fanEl = null;
  } else if (sc.lastFanSig !== fanSig || !sc.curFanEl || !sc.dock.fanWrap.contains(sc.curFanEl)) {
    if (activeSwipe && sc.curFanEl && sc.dock.fanWrap.contains(sc.curFanEl)) {
      rgState.deferredRerender = true;
      fanEl = sc.curFanEl;
    } else {
      sc.lastFanSig = fanSig;
      fanEl = renderHeldFan(orderedHand, {
        prefs,
        playableIds: canActPlay ? new Set(handRaw.map((c) => c.id)) : new Set(),
        selectedIds: canActPlay ? rgState.selectedCardIds : new Set(),
        dimNonPlayable: false,
        handFocus: true,
        onCardClick: canActPlay ? (card) => sc.latest.toggleCard(card.id) : null,
      });

      // Wire upward swipe quick-play & stationary blue tab when center/discard play is available
      if (fanEl && canActPlay && (canCenter || canDiscard)) {
        const handById = new Map(handRaw.map((c) => [c.id, c]));
        if (unambiguousSingleAction) fanEl.classList.add('has-choice');
        for (const el of fanEl.querySelectorAll('.fch-card.playable[data-card]')) {
          const cid = Number(el.dataset.card);
          const card = handById.get(cid);
          if (!card) continue;
          el.classList.add('fch-swipeable');
          if (unambiguousSingleAction) {
            el.classList.add('has-play-tab');
            if (!el.querySelector('.fch-play-tab')) {
              const p = cardParts(card);
              const verb = unambiguousSingleAction === 'discard' ? 'Discard' : 'Center';
              const tab = document.createElement('span');
              tab.className = 'fch-play-tab';
              tab.setAttribute('aria-hidden', 'true');
              tab.innerHTML = p.isJoker
                ? `<span class="fch-play-tab-text">${verb} Joker</span>`
                : `<span class="fch-play-tab-text">${verb} ${escapeHtml(p.label)}</span>${pip(p.suitKey)}`;
              el.prepend(tab);
            }
          }
          el.onclick = null;
          attachCardInteractions(el, {
            card,
            getSelectedId: () => (
              sc.latest.unambiguousSingleAction
              && rgState.selectedCardIds.size === 1
              && rgState.selectedCardIds.has(card.id)
                ? card.id
                : null
            ),
            onSelect: (_id, opts) => {
              if (opts?.preview) return;
              if (opts?.cancelled) {
                sc.latest.flushDeferred();
                return;
              }
              sc.latest.toggleCard(card.id);
            },
            onCommit: (c) => sc.latest.commitSingle(c.id, sc.latest.swipeAction),
            isLocked: () => Boolean(fanEl.inert || fanEl.dataset.submitting === 'true'),
          });
        }
      }
      sc.curFanEl = fanEl;
    }
  } else if (fanEl && rgState.submittingVersion !== view.version) {
    delete fanEl.dataset.submitting;
  }

  // Patch hand selection, meld targets, and action strip cleanly in place (zero DOM teardown!)
  const syncSelectionInPlace = () => {
    const cur = sc.latest;
    const selList = cur.canActPlay ? [...rgState.selectedCardIds] : [];
    const showSingleTab = Boolean(cur.unambiguousSingleAction && selList.length <= 1);

    if (sc.curFanEl) {
      for (const el of sc.curFanEl.querySelectorAll('.fch-card[data-card]')) {
        const cid = Number(el.dataset.card);
        const picked = cur.canActPlay && rgState.selectedCardIds.has(cid);
        el.classList.toggle('selected', picked);
        el.closest('.fch-fan-slot')?.classList.toggle('is-selected', picked);
        if (cur.canActPlay) el.setAttribute('aria-pressed', String(picked));
        if (cur.unambiguousSingleAction && el.classList.contains('playable')) {
          el.classList.toggle('has-play-tab', showSingleTab);
        }
      }
    }

    const canLayOffAny = Boolean(cur.canActPlay && cur.legal.play_meld && selList.length >= 1);
    for (const entry of sc.meldsEntries || []) {
      const canTarget = canLayOffAny && entry.canOwnOrShared;
      const wholeFanTarget = canTarget && selList.length < 3;
      entry.fan.classList.toggle('is-targetable', wholeFanTarget);
      entry.fan.onclick = wholeFanTarget
        ? (e) => {
            if (e.target.closest('button')) return;
            entry.submitExtend();
          }
        : null;
      entry.addBtn.hidden = !canTarget;
      if (canTarget) {
        entry.addBtn.textContent = `+ Add ${selList.length}`;
        entry.addBtn.setAttribute(
          'aria-label',
          `Add ${selList.length} selected ${selList.length === 1 ? 'card' : 'cards'} to meld`,
        );
      }
    }

    if (sc.actRowEl) {
      const actRow = sc.actRowEl;
      actRow.replaceChildren();
      const chosen = cur.handRaw.find((c) => c.id === selList[0]);
      if (cur.canCenter && selList.length === 1 && chosen) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'btn primary';
        b.textContent = `Center ${cardName(chosen)}`;
        b.onclick = () => {
          const id = selList[0];
          rgState.selectedCardIds.clear();
          rgState.pendingMeldCardIds = null;
          sendLocked(actRow, { action: 'play_to_center', card_id: id });
        };
        actRow.append(b);
      }
      if (cur.canActPlay && cur.legal.play_meld && selList.length >= 3) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'btn primary';
        b.textContent = `Lay Meld (${selList.length})`;
        b.onclick = () => {
          const ids = [...rgState.selectedCardIds];
          rgState.pendingMeldCardIds = ids;
          sendLocked(actRow, { action: 'play_meld', card_ids: ids, shared: false });
        };
        actRow.append(b);
      }
      if (cur.canDiscard && selList.length === 1 && chosen) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'btn';
        b.textContent = `Discard ${cardName(chosen)}`;
        b.onclick = () => {
          const id = selList[0];
          rgState.selectedCardIds.clear();
          rgState.pendingMeldCardIds = null;
          sendLocked(actRow, { action: 'discard', card_id: id });
        };
        actRow.append(b);
      }
      if (cur.canActPlay && selList.length === 2) {
        const hint = document.createElement('span');
        hint.className = 'rg-selection-hint';
        hint.textContent = 'Pick 1 more card for a meld, or keep 1 card to play/discard';
        actRow.append(hint);
      }
      if (cur.canActPlay && selList.length >= 2) {
        const clr = document.createElement('button');
        clr.type = 'button';
        clr.className = 'btn subtle';
        clr.textContent = 'Clear';
        clr.onclick = () => {
          rgState.selectedCardIds.clear();
          rgState.pendingMeldCardIds = null;
          sc.syncSelection?.();
        };
        actRow.append(clr);
      }
      actRow.hidden = actRow.childNodes.length === 0;
    }
  };
  sc.syncSelection = syncSelectionInPlace;
  syncSelectionInPlace();

  bindRootClear(root, () => {
    if (view.phase !== 'play' || !rgState.selectedCardIds.size) return false;
    rgState.selectedCardIds.clear();
    rgState.pendingMeldCardIds = null;
    sc.syncSelection?.();
    return true;
  });

  const myP = playerMap.get(me);
  sc.dock.patchDock({
    mySeatId: me,
    myName: seatName(seats, me),
    video,
    isTurn: myTurn,
    turnLabel: 'YOUR TURN',
    statText: `${myP?.score ?? view.scores?.[me] ?? 0} pts`,
    fanEl,
    utilityEl: sortPill,
    prefs,
  });
}
