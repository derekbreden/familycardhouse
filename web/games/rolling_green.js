import { back } from './pitch-deck.js';
import {
  orderRollingGreenHand,
  cardName,
  renderCardEl,
  renderHeldFan,
  renderParlorTable,
  renderPlayerDock,
  seatsClockwiseFrom,
  seatName,
  cleanSeatLabel,
  renderPaperScorePad,
  renderPeekingScoreEdge,
  openPaperPadOverlay,
  replayOnTable,
} from './common.js';

let handSortMode = 'bySuit';
let selectedCardIds = new Set();
let confirmEndRound = false;
let lastRoundKey = '';
const washes = new WeakMap();

// Every push brings another view. Update the same cards in place to preserve
// the overlapping pile, pointer capture and any movement still in progress.
function washArena(signature, circle, legal, sendAction) {
  const arena = document.createElement('div');
  arena.className = 'wash-arena';
  arena.setAttribute('role', 'img');
  arena.setAttribute('aria-label', `${circle.length} cards face down`);
  arena.style.setProperty('--wash-print', `url("data:image/svg+xml,${encodeURIComponent(back)}")`);
  const cards = new Map();
  const wash = {
    signature, arena, sendAction,
    move(next) {
      for (const c of next) {
        let card = cards.get(c.id);
        if (!card) {
          const node = document.createElement('div');
          node.className = 'wash-card';
          arena.append(node);
          card = { node, angle: c.angle };
          cards.set(c.id, card);
        }
        const delta = c.angle - card.angle;
        card.angle += Math.atan2(Math.sin(delta), Math.cos(delta));
        const style = card.node.style;
        style.left = `${50 + c.x * 43}%`;
        style.top = `${50 + c.y * 43}%`;
        style.rotate = `${card.angle}rad`;
        style.zIndex = c.z_order;
      }
    },
  };
  wash.move(circle);
  if (legal.push_wash) {
    arena.classList.add('can-wash');
    const position = e => {
      const r = arena.getBoundingClientRect();
      return { x: ((e.clientX - r.left) / r.width - .5) / .43,
        y: ((e.clientY - r.top) / r.height - .5) / .43 };
    };
    let start;
    arena.onpointerdown = e => {
      if (!e.isPrimary || e.button !== 0) return;
      arena.setPointerCapture(e.pointerId);
      start = position(e);
    };
    arena.onpointermove = e => {
      if (!start || !arena.hasPointerCapture(e.pointerId)) return;
      const pt = position(e);
      const dx = pt.x - start.x, dy = pt.y - start.y;
      if (Math.hypot(dx, dy) <= .06) return;
      if (Math.hypot(start.x, start.y) <= 1.32) {
        wash.sendAction({ action: 'push_wash', ...start, dx, dy, radius: .32 });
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
  const orderedHand = orderRollingGreenHand(handRaw, handSortMode);
  const centerCards = st.center_cards || st.table_cards || [];
  const melds = st.melds || [];
  const players = st.players || [];
  const legal = view.legal_actions || {};
  const orderedSeats = players.length ? players.map((p) => p.seat_id) : seats.map((s) => s.id);
  const activeSeats = view.active_seats || [];
  const usesTurnBeacon = view.phase === 'play' && Boolean(st.rules?.turn_based_play);
  const myTurn = usesTurnBeacon && activeSeats.includes(me);

  const roundKey = `${me}:${st.round || 1}:${view.phase}`;
  if (ctx.newGame || roundKey !== lastRoundKey) {
    lastRoundKey = roundKey;
    selectedCardIds.clear();
    confirmEndRound = false;
  }
  const handIds = new Set(handRaw.map((c) => c.id));
  for (const id of [...selectedCardIds]) {
    if (!handIds.has(id)) selectedCardIds.delete(id);
  }

  const playerMap = new Map(players.map((p) => [p.seat_id, p]));

  const history = (st.round_history && st.round_history.length)
    ? st.round_history
    : (st.last_round_summary ? [st.last_round_summary] : []);
  const scoring = view.phase !== 'wash' && view.phase !== 'play';

  const buildRGPad = () => {
    const maxScore = Math.max(...players.map((p) => p.score ?? 0), 0);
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
        cells[p.seat_id] = {
          cumulative: r.cumulative_scores?.[p.seat_id] ?? p.score ?? 0,
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && winnerSet.has(p.seat_id),
        };
      }
      return { cells };
    });
    return renderPaperScorePad({ columns, rows });
  };
  const openScore = () => openPaperPadOverlay(buildRGPad());
  ctx.setScoreSheet?.(openScore);

  let wash;
  if (view.phase === 'wash') {
    const signature = JSON.stringify([roundKey, seats, onlineSeatIds, legal, prefs, circle.length,
      orderedSeats.map(id => [id, playerMap.get(id)?.score, video?.getSeatMediaState?.(id)])]);
    const prior = washes.get(root);
    if (!ctx.newGame && prior?.signature === signature && root.contains(prior.arena)) {
      prior.sendAction = sendAction;
      prior.move(circle);
      return;
    }
    wash = washArena(signature, circle, legal, sendAction);
    washes.set(root, wash);
  } else {
    washes.delete(root);
  }
  root.replaceChildren();

  // Peeking-Edge Score Sheet (hidden when full score sheet is already visible!)
  if (!scoring) {
    const priorsFor = (sid) => history
      .map((r) => r.cumulative_scores?.[sid])
      .filter((v) => v != null)
      .slice(0, -1)
      .slice(-2);
    const { opponents } = seatsClockwiseFrom(seats, orderedSeats, me);
    const nextOpp = opponents[0];
    root.append(renderPeekingScoreEdge({
      mode: 'individual',
      myLabel: cleanSeatLabel(seats, me, me),
      myScore: playerMap.get(me)?.score ?? view.scores?.[me] ?? 0,
      myPriorScores: priorsFor(me),
      nextLabel: nextOpp ? cleanSeatLabel(seats, nextOpp.id, me) : '',
      nextScore: nextOpp ? (playerMap.get(nextOpp.id)?.score ?? view.scores?.[nextOpp.id] ?? 0) : null,
      nextPriorScores: nextOpp ? priorsFor(nextOpp.id) : [],
      onClick: openScore,
    }));
  }

  // Move End Round into Table Menu (boolean confirm survives real-time version updates!)
  if (view.phase === 'play' && legal.end_round && ctx.setTableMenuContent) {
    const endBtn = document.createElement('button');
    endBtn.type = 'button';
    endBtn.className = confirmEndRound ? 'btn danger menu-row-btn' : 'btn subtle menu-row-btn';
    endBtn.textContent = confirmEndRound ? 'Confirm End Round' : 'End Round';
    endBtn.onclick = () => {
      if (!confirmEndRound) {
        confirmEndRound = true;
        rerender();
        return;
      }
      confirmEndRound = false;
      ctx.closeTableMenu?.();
      sendAction({ action: 'end_round' });
    };
    ctx.setTableMenuContent('This Round', [endBtn]);
  }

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
    deal.textContent = 'Deal Hands';
    deal.onclick = () => wash.sendAction({ action: 'start_deal' });

    washControls.append(quick, deal);
    centerEl.append(washControls);
  } else if (view.phase === 'play') {
    const tableRow = document.createElement('div');
    tableRow.className = 'fch-row';
    tableRow.style.justifyContent = 'center';
    tableRow.style.gap = '20px';

    const drawSlot = document.createElement('div');
    drawSlot.className = 'fch-trick-slot';
    const circlePile = document.createElement('div');
    circlePile.className = 'fch-pile-stack' + (circle.length > 1 ? ' is-stacked' : '');
    circlePile.append(renderCardEl(null, {
      back: true,
      compact: true,
      playable: Boolean(legal.draw_from_circle) && circle.length > 0,
      onClick: legal.draw_from_circle && circle.length > 0
        ? () => sendAction({ action: 'draw_from_circle', card_id: null })
        : null,
    }));
    drawSlot.append(circlePile);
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
      centerPile.append(renderCardEl(centerCards[centerCards.length - 1].card, { compact: true }));
      centerSlot.append(centerPile);
      if (legal.claim_center) {
        const claim = document.createElement('button');
        claim.type = 'button';
        claim.className = 'btn primary';
        claim.style.padding = '4px 10px';
        claim.style.fontSize = '.8rem';
        claim.textContent = `Claim (${centerCards.length})`;
        claim.onclick = () => sendAction({ action: 'claim_center' });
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
        onClick: legal.draw_from_discard ? () => sendAction({ action: 'draw_from_discard' }) : null,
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
        const fan = document.createElement('div');
        fan.className = 'rg-meld-fan';
        for (const c of m.cards || []) {
          fan.append(renderCardEl(c, { compact: true }));
        }
        mRow.append(fan);
      }
      centerEl.append(mRow);
    }

    // Compact action strip (tapping Circle draws directly; End Round lives in Table Menu)
    const actRow = document.createElement('div');
    actRow.className = 'fch-row';
    actRow.style.justifyContent = 'center';
    const selList = [...selectedCardIds];
    const chosen = handRaw.find(c => c.id === selList[0]);
    if (legal.play_to_center && selList.length === 1) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.textContent = `Center ${cardName(chosen)}`;
      b.onclick = () => { sendAction({ action: 'play_to_center', card_id: selList[0] }); selectedCardIds.clear(); };
      actRow.append(b);
    }
    if (legal.play_meld && selList.length >= 3) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.textContent = `Lay Meld (${selList.length})`;
      b.onclick = () => { sendAction({ action: 'play_meld', card_ids: selList, shared: false }); selectedCardIds.clear(); };
      actRow.append(b);
    }
    if (legal.discard && selList.length === 1) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn';
      b.textContent = `Discard ${cardName(chosen)}`;
      b.onclick = () => { sendAction({ action: 'discard', card_id: selList[0] }); selectedCardIds.clear(); };
      actRow.append(b);
    }
    if (actRow.childNodes.length) centerEl.append(actRow);
  } else {
    const wrap = document.createElement('div');
    wrap.style.width = 'min(560px, 100%)';
    wrap.style.display = 'grid';
    wrap.style.gap = '12px';
    wrap.append(buildRGPad());
    if (legal.next_wash) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary';
      next.style.width = '100%';
      next.textContent = 'Wash Next Round';
      next.onclick = () => sendAction({ action: 'next_wash' });
      wrap.append(next);
    }
    replayOnTable(wrap, view, ctx);
    centerEl.append(wrap);
  }

  const table = renderParlorTable({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
    centerEl,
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
  root.append(table);

  // Ceramic-Ivory `Suit | Rank` Sort Toggle Pill beside the Jumbo Hand Fan!
  let sortPill = null;
  if (orderedHand.length) {
    sortPill = document.createElement('div');
    sortPill.className = 'sort-pill-group';
    for (const [modeKey, label] of [['bySuit', 'Suit'], ['byRank', 'Rank']]) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'sort-pill-btn' + (handSortMode === modeKey ? ' active' : '');
      b.textContent = label;
      b.onclick = () => { handSortMode = modeKey; rerender(); };
      sortPill.append(b);
    }
  }

  const fanEl = orderedHand.length
    ? renderHeldFan(orderedHand, {
        prefs,
        playableIds: new Set(handRaw.map((c) => c.id)),
        selectedIds: selectedCardIds,
        onCardClick: (card) => {
          confirmEndRound = false;
          if (selectedCardIds.has(card.id)) selectedCardIds.delete(card.id);
          else selectedCardIds.add(card.id);
          rerender();
        },
      })
    : null;

  const myP = playerMap.get(me);
  root.append(renderPlayerDock({
    mySeatId: me,
    myName: seatName(seats, me),
    video,
    isTurn: myTurn,
    turnLabel: 'YOUR TURN',
    statText: `${myP?.score ?? view.scores?.[me] ?? 0} pts`,
    fanEl,
    utilityEl: sortPill,
    prefs,
  }));
}
