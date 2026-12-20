import {
  orderRollingGreenHand,
  cardName,
  renderCardEl,
  renderHeldFan,
  renderParlorTable,
  renderPlayerDock,
  seatName,
  cleanSeatLabel,
  renderPaperScorePad,
  openPaperPadOverlay,
  escapeHtml,
} from './common.js';

let handSortMode = 'bySuit';
let selectedCardIds = new Set();
let confirmEndRound = false;
let lastRoundKey = '';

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
  root.replaceChildren();

  const buildRGPad = () => {
    const maxScore = Math.max(...players.map((p) => p.score ?? 0), 0);
    const winnerSet = new Set(view.finished ? players.filter((p) => (p.score ?? 0) === maxScore).map((p) => p.seat_id) : []);
    const columns = players.map((p) => ({
      id: p.seat_id,
      title: cleanSeatLabel(seats, p.seat_id, me),
      isSelf: p.seat_id === me,
      isWinner: winnerSet.has(p.seat_id),
    }));
    const history = (st.round_history && st.round_history.length)
      ? st.round_history
      : (st.last_round_summary ? [st.last_round_summary] : []);
    const lastIdx = history.length - 1;
    const rows = history.map((r, idx) => {
      const isLatest = idx === lastIdx;
      const cells = {};
      for (const p of players) {
        cells[p.seat_id] = {
          cumulative: r.cumulative_scores?.[p.seat_id] ?? p.score ?? 0,
          delta: r.round_scores?.[p.seat_id] ?? 0,
          note: r.went_out_seat === p.seat_id ? 'Out' : '',
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && winnerSet.has(p.seat_id),
        };
      }
      return { marginLabel: String(r.round ?? (idx + 1)), cells };
    });
    return renderPaperScorePad({
      title: 'Rolling Green Score Pad',
      subtitle: `Round ${st.round || 1}`,
      targetLabel: st.rules?.target_score ? `to ${st.rules.target_score}` : '',
      columns,
      rows,
      showSpareLines: !view.finished,
    });
  };

  const ctxBar = document.createElement('div');
  ctxBar.className = 'fch-context-bar';
  ctxBar.innerHTML = `
    <span>Round ${st.round || 1}</span>
    <span class="muted">·</span>
    <span>${circle.length} cards in circle</span>
    ${st.discard_count ? `<span class="muted">·</span><span>Discard ${st.discard_count}</span>` : ''}
  `;
  const padBtn = document.createElement('button');
  padBtn.type = 'button';
  padBtn.className = 'pill';
  padBtn.textContent = 'Score Pad';
  padBtn.onclick = () => openPaperPadOverlay(buildRGPad());
  ctxBar.append(padBtn);
  root.append(ctxBar);

  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  centerEl.style.gap = '10px';

  if (view.phase === 'wash') {
    const arena = document.createElement('div');
    arena.className = 'wash-arena';
    let lastPt = null;
    arena.addEventListener('pointerdown', (e) => {
      const r = arena.getBoundingClientRect();
      lastPt = { x: ((e.clientX - r.left) / r.width) * 2 - 1, y: ((e.clientY - r.top) / r.height) * 2 - 1 };
    });
    arena.addEventListener('pointermove', (e) => {
      if (!lastPt) return;
      const r = arena.getBoundingClientRect();
      const nx = ((e.clientX - r.left) / r.width) * 2 - 1;
      const ny = ((e.clientY - r.top) / r.height) * 2 - 1;
      const dx = nx - lastPt.x;
      const dy = ny - lastPt.y;
      if (Math.hypot(dx, dy) > 0.06) {
        sendAction({ action: 'push_wash', x: nx, y: ny, dx, dy, radius: 0.32 });
        lastPt = { x: nx, y: ny };
      }
    });
    arena.addEventListener('pointerup', () => { lastPt = null; });
    arena.addEventListener('pointercancel', () => { lastPt = null; });

    for (const c of circle.slice(0, 110)) {
      const node = document.createElement('div');
      node.className = 'wash-card';
      node.style.left = `${((c.x + 1) / 2) * 86 + 5}%`;
      node.style.top = `${((c.y + 1) / 2) * 82 + 6}%`;
      node.style.transform = `rotate(${Math.round(c.angle || 0)}deg)`;
      arena.append(node);
    }
    centerEl.append(arena);

    const washControls = document.createElement('div');
    washControls.className = 'fch-row';
    washControls.style.justifyContent = 'center';

    const quick = document.createElement('button');
    quick.type = 'button';
    quick.className = 'btn';
    quick.textContent = 'Swirl Wash';
    quick.onclick = () => sendAction({ action: 'quick_wash' });

    const deal = document.createElement('button');
    deal.type = 'button';
    deal.className = 'btn primary';
    deal.disabled = legal.start_deal === false;
    deal.textContent = 'Deal Hands';
    deal.onclick = () => sendAction({ action: 'start_deal' });

    washControls.append(quick, deal);
    centerEl.append(washControls);
  } else if (view.phase === 'play') {
    const tableRow = document.createElement('div');
    tableRow.className = 'fch-row';
    tableRow.style.justifyContent = 'center';
    tableRow.style.gap = '20px';

    const drawSlot = document.createElement('div');
    drawSlot.className = 'fch-trick-slot';
    drawSlot.append(renderCardEl(null, {
      back: true,
      compact: true,
      deckBack: 'pine',
      playable: Boolean(legal.draw_from_circle) && circle.length > 0,
      onClick: legal.draw_from_circle && circle.length > 0
        ? () => sendAction({ action: 'draw_from_circle', card_id: null })
        : null,
    }));
    const dLbl = document.createElement('span');
    dLbl.className = 'muted';
    dLbl.textContent = `Circle (${circle.length})`;
    drawSlot.append(dLbl);
    tableRow.append(drawSlot);

    if (centerCards.length > 0) {
      const centerSlot = document.createElement('div');
      centerSlot.className = 'fch-trick-slot';
      centerSlot.append(renderCardEl(centerCards[centerCards.length - 1].card, { compact: true }));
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
      discSlot.append(renderCardEl(st.discard_top, {
        compact: true,
        playable: Boolean(legal.draw_from_discard),
        onClick: legal.draw_from_discard ? () => sendAction({ action: 'draw_from_discard' }) : null,
      }));
    } else {
      const empty = document.createElement('div');
      empty.className = 'fch-card compact dimmed';
      empty.style.background = 'rgba(8, 22, 16, 0.42)';
      empty.style.border = '1px dashed var(--chrome-hairline)';
      empty.style.display = 'grid';
      empty.style.placeItems = 'center';
      empty.style.color = 'var(--text-muted)';
      empty.style.fontSize = '11px';
      empty.textContent = 'Discard';
      discSlot.append(empty);
    }
    const discLbl = document.createElement('span');
    discLbl.className = 'muted';
    discLbl.textContent = legal.draw_from_discard ? 'Draw discard' : `Discard (${st.discard_count || 0})`;
    discSlot.append(discLbl);
    tableRow.append(discSlot);
    centerEl.append(tableRow);

    if (melds.length) {
      const mRow = document.createElement('div');
      mRow.className = 'fch-row';
      mRow.style.justifyContent = 'center';
      for (const m of melds) {
        const box = document.createElement('div');
        box.className = 'fch-panel';
        box.style.padding = '6px 8px';
        box.style.display = 'flex';
        box.style.gap = '4px';
        for (const c of m.cards || []) {
          box.append(renderCardEl(c, { compact: true }));
        }
        mRow.append(box);
      }
      centerEl.append(mRow);
    }

    // Compact action strip
    const actRow = document.createElement('div');
    actRow.className = 'fch-row';
    actRow.style.justifyContent = 'center';
    const selList = [...selectedCardIds];
    const chosen = handRaw.find(c => c.id === selList[0]);
    if (legal.draw_from_circle && !selList.length) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.textContent = 'Draw Card';
      b.onclick = () => sendAction({ action: 'draw_from_circle' });
      actRow.append(b);
    }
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
    if (legal.end_round) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn subtle';
      b.textContent = confirmEndRound === view.version ? 'Confirm End Round' : 'End Round';
      b.onclick = () => {
        if (confirmEndRound !== view.version) { confirmEndRound = view.version; rerender(); return; }
        confirmEndRound = false;
        sendAction({ action: 'end_round' });
      };
      actRow.append(b);
    }
    if (actRow.childNodes.length) centerEl.append(actRow);
  } else {
    const maxScore = Math.max(...players.map((p) => p.score ?? 0), 0);
    const winnerSet = new Set(view.finished ? players.filter((p) => (p.score ?? 0) === maxScore).map((p) => p.seat_id) : []);
    const columns = players.map((p) => ({
      id: p.seat_id,
      title: cleanSeatLabel(seats, p.seat_id, me),
      isSelf: p.seat_id === me,
      isWinner: winnerSet.has(p.seat_id),
    }));
    const history = (st.round_history && st.round_history.length)
      ? st.round_history
      : (st.last_round_summary ? [st.last_round_summary] : []);
    const lastIdx = history.length - 1;
    const rows = history.map((r, idx) => {
      const isLatest = idx === lastIdx;
      const cells = {};
      for (const p of players) {
        cells[p.seat_id] = {
          cumulative: r.cumulative_scores?.[p.seat_id] ?? p.score ?? 0,
          delta: r.round_scores?.[p.seat_id] ?? 0,
          note: r.went_out_seat === p.seat_id ? 'Out' : '',
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && winnerSet.has(p.seat_id),
        };
      }
      return { marginLabel: String(r.round ?? (idx + 1)), cells };
    });

    const wrap = document.createElement('div');
    wrap.style.width = 'min(560px, 100%)';
    wrap.style.display = 'grid';
    wrap.style.gap = '12px';
    wrap.append(renderPaperScorePad({
      title: 'Rolling Green Score Pad',
      subtitle: `Round ${st.round || 1}`,
      targetLabel: st.rules?.target_score ? `to ${st.rules.target_score}` : '',
      columns,
      rows,
      showSpareLines: !view.finished,
    }));
    if (legal.next_wash) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary';
      next.style.width = '100%';
      next.textContent = 'Wash Next Round';
      next.onclick = () => sendAction({ action: 'next_wash' });
      wrap.append(next);
    }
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
