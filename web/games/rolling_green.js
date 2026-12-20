import {
  sortHandCards,
  renderCardEl,
  renderParlorTable,
  renderSelfSeatRow,
  seatName,
  escapeHtml,
} from './common.js';

let selectedCardIds = new Set();
let confirmEndRound = false;
let lastRoundKey = '';

export function renderRollingGreen(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const circle = st.circle || st.wash_circle || [];
  const hand = sortHandCards(st.your_hand || st.hand || [], { mode: prefs?.card_sort || 'suit_then_rank' });
  const centerCards = st.center_cards || st.table_cards || [];
  const melds = st.melds || [];
  const players = st.players || [];
  const legal = view.legal_actions || {};
  const orderedSeats = players.length ? players.map((p) => p.seat_id) : seats.map((s) => s.id);
  const activeSeats = view.active_seats || [];

  const roundKey = `${st.round || 1}:${view.phase}`;
  if (roundKey !== lastRoundKey) {
    lastRoundKey = roundKey;
    selectedCardIds.clear();
    confirmEndRound = false;
  }
  const handIds = new Set(hand.map((c) => c.id));
  for (const id of [...selectedCardIds]) {
    if (!handIds.has(id)) selectedCardIds.delete(id);
  }

  const playerMap = new Map(players.map((p) => [p.seat_id, p]));

  root.replaceChildren();

  // Context Strip
  const ctxBar = document.createElement('div');
  ctxBar.className = 'fch-context-bar';
  const energyPct = Math.min(100, Math.round(st.wash_energy ?? 0));
  ctxBar.innerHTML = `
    <span>Round ${st.round || 1}</span>
    <span class="muted">·</span>
    <strong class="brass">${circle.length} cards in circle</strong>
    ${view.phase === 'wash' ? `<span class="muted">·</span><span>Wash ${energyPct}%</span>` : ''}
    ${st.discard_count ? `<span class="muted">·</span><span>Discard: ${st.discard_count}</span>` : ''}
  `;
  root.append(ctxBar);

  // Center Arena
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
    quick.className = 'btn subtle';
    quick.textContent = 'Swirl Circle';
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
    // Draw Stack (clickable card back — no duplicate separate Draw button!) + Discard + Center Cards
    const tableRow = document.createElement('div');
    tableRow.className = 'fch-row';
    tableRow.style.justifyContent = 'center';
    tableRow.style.gap = '20px';
    tableRow.style.alignItems = 'flex-start';

    // Clickable Circle Draw Deck
    const drawSlot = document.createElement('div');
    drawSlot.className = 'fch-trick-slot';
    drawSlot.innerHTML = `<span class="fch-trick-who">Draw (${circle.length})</span>`;
    drawSlot.append(renderCardEl(null, {
      back: true,
      playable: Boolean(legal.draw_from_circle) && circle.length > 0,
      onClick: legal.draw_from_circle && circle.length > 0
        ? () => sendAction({ action: 'draw_from_circle', card_id: null })
        : null,
    }));
    tableRow.append(drawSlot);

    // Discard Pile
    const discSlot = document.createElement('div');
    discSlot.className = 'fch-trick-slot';
    discSlot.innerHTML = `<span class="fch-trick-who">Discard (${st.discard_count || 0})</span>`;
    if (st.discard_top) {
      discSlot.append(renderCardEl(st.discard_top, {
        playable: Boolean(legal.draw_from_discard),
        onClick: legal.draw_from_discard ? () => sendAction({ action: 'draw_from_discard' }) : null,
      }));
    } else {
      const empty = document.createElement('div');
      empty.className = 'fch-card dimmed';
      empty.style.background = 'rgba(6, 25, 20, 0.45)';
      empty.style.border = '1.5px dashed var(--hairline-strong)';
      empty.style.color = 'var(--text-muted)';
      empty.style.fontSize = '12px';
      empty.textContent = 'Empty';
      discSlot.append(empty);
    }
    tableRow.append(discSlot);

    // Center pile (if cards played to center)
    if (centerCards.length > 0) {
      const centerSlot = document.createElement('div');
      centerSlot.className = 'fch-trick-slot';
      centerSlot.innerHTML = `<span class="fch-trick-who">Center (${centerCards.length})</span>`;
      const row = document.createElement('div');
      row.className = 'fch-row';
      for (const tc of centerCards.slice(-4)) {
        row.append(renderCardEl(tc.card || tc, { compact: true }));
      }
      centerSlot.append(row);
      if (legal.claim_center) {
        const claim = document.createElement('button');
        claim.type = 'button';
        claim.className = 'btn subtle';
        claim.style.fontSize = '.8rem';
        claim.style.padding = '4px 10px';
        claim.textContent = 'Claim Center';
        claim.onclick = () => sendAction({ action: 'claim_center' });
        centerSlot.append(claim);
      }
      tableRow.append(centerSlot);
    }
    centerEl.append(tableRow);

    // Laid Melds
    if (melds.length > 0) {
      const meldBox = document.createElement('div');
      meldBox.className = 'fch-panel';
      meldBox.style.width = '100%';
      meldBox.style.padding = '10px 12px';
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.justifyContent = 'center';
      row.style.gap = '14px';
      for (const m of melds) {
        const grp = document.createElement('div');
        grp.className = 'fch-trick-slot';
        grp.innerHTML = `<span class="fch-trick-who">${escapeHtml(seatName(seats, m.owner || m.seat_id) || 'Table')}</span>`;
        const cardsRow = document.createElement('div');
        cardsRow.className = 'fch-row';
        cardsRow.style.gap = '3px';
        for (const c of m.cards || []) cardsRow.append(renderCardEl(c, { compact: true }));
        grp.append(cardsRow);
        row.append(grp);
      }
      meldBox.append(row);
      centerEl.append(meldBox);
    }

    // Play action strip (based on selected hand cards + confirmed End Round)
    const bar = document.createElement('div');
    bar.className = 'fch-row';
    bar.style.justifyContent = 'center';

    const playCenterBtn = document.createElement('button');
    playCenterBtn.type = 'button';
    playCenterBtn.className = 'btn primary';
    playCenterBtn.disabled = selectedCardIds.size !== 1 || !legal.play_to_center;
    playCenterBtn.textContent = 'Play to Center';
    playCenterBtn.onclick = () => {
      const [id] = [...selectedCardIds];
      if (!id) return;
      selectedCardIds.clear();
      sendAction({ action: 'play_to_center', card_id: id });
    };

    const meldBtn = document.createElement('button');
    meldBtn.type = 'button';
    meldBtn.className = 'btn';
    meldBtn.disabled = selectedCardIds.size < 2 || !legal.play_meld;
    meldBtn.textContent = selectedCardIds.size >= 2 ? `Lay Meld (${selectedCardIds.size})` : 'Lay Meld';
    meldBtn.onclick = () => {
      const ids = [...selectedCardIds];
      selectedCardIds.clear();
      sendAction({ action: 'play_meld', card_ids: ids, target_meld_id: null, shared: false });
    };

    const discBtn = document.createElement('button');
    discBtn.type = 'button';
    discBtn.className = 'btn subtle';
    discBtn.disabled = selectedCardIds.size !== 1 || !legal.discard;
    discBtn.textContent = 'Discard';
    discBtn.onclick = () => {
      const [id] = [...selectedCardIds];
      if (!id) return;
      selectedCardIds.clear();
      sendAction({ action: 'discard', card_id: id });
    };

    bar.append(playCenterBtn, meldBtn, discBtn);

    if (legal.end_round) {
      if (!confirmEndRound) {
        const endBtn = document.createElement('button');
        endBtn.type = 'button';
        endBtn.className = 'btn danger';
        endBtn.textContent = 'End Round';
        endBtn.onclick = () => {
          confirmEndRound = true;
          rerender();
        };
        bar.append(endBtn);
      } else {
        const yesBtn = document.createElement('button');
        yesBtn.type = 'button';
        yesBtn.className = 'btn accent';
        yesBtn.textContent = 'Confirm End Round';
        yesBtn.onclick = () => {
          confirmEndRound = false;
          sendAction({ action: 'end_round', round_scores: null });
        };
        const noBtn = document.createElement('button');
        noBtn.type = 'button';
        noBtn.className = 'btn subtle';
        noBtn.textContent = 'Cancel';
        noBtn.onclick = () => {
          confirmEndRound = false;
          rerender();
        };
        bar.append(yesBtn, noBtn);
      }
    }
    centerEl.append(bar);
  } else if (view.phase === 'round_summary') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.innerHTML = `<div class="bid-well-head"><h3>Round ${st.round || 1} Summary</h3><span class="muted">Rolling Green</span></div>`;

    const summary = st.last_round_summary;
    const tbl = document.createElement('table');
    tbl.className = 'ledger-table';
    tbl.innerHTML = `<thead><tr><th>Player</th><th class="num">Melds</th><th class="num">Left</th><th class="num">Round</th><th class="num">Total</th></tr></thead><tbody></tbody>`;
    const tbody = tbl.querySelector('tbody');

    const rows = summary?.seats || orderedSeats.map((sid) => ({
      seat_id: sid,
      meld_cards: melds.filter((m) => (m.owner || m.seat_id) === sid).reduce((a, m) => a + (m.cards?.length || 0), 0),
      remaining_cards: st.revealed_hands?.[sid]?.length ?? playerMap.get(sid)?.hand_count ?? 0,
      round_delta: summary?.round_scores?.[sid] ?? 0,
      total_score: view.scores?.[sid] ?? 0,
    }));

    for (const r of rows) {
      const tr = document.createElement('tr');
      if (r.seat_id === me) tr.className = 'is-me';
      const delta = r.round_delta ?? 0;
      const dCls = delta > 0 ? 'pos' : delta < 0 ? 'neg' : '';
      tr.innerHTML = `
        <td>${escapeHtml(seatName(seats, r.seat_id))}</td>
        <td class="num">${r.meld_cards ?? 0}</td>
        <td class="num">${r.remaining_cards ?? 0}</td>
        <td class="num ${dCls}">${delta >= 0 ? `+${delta}` : delta}</td>
        <td class="num">${r.total_score ?? view.scores?.[r.seat_id] ?? 0}</td>
      `;
      tbody.append(tr);
    }
    well.append(tbl);

    if (!view.finished) {
      const nextWash = document.createElement('button');
      nextWash.type = 'button';
      nextWash.className = 'btn primary';
      nextWash.style.width = '100%';
      nextWash.style.marginTop = '12px';
      nextWash.textContent = 'Back to the Green Circle';
      nextWash.onclick = () => sendAction({ action: 'next_wash' });
      well.append(nextWash);
    }
    centerEl.append(well);
  }

  // Parlor Table Perimeter
  const tableEl = renderParlorTable({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
    centerEl,
    seatProps: (seat) => {
      const p = playerMap.get(seat.id);
      const score = view.scores?.[seat.id] ?? 0;
      const isTurn = view.phase === 'play' && st.rules?.turn_based_play && activeSeats.includes(seat.id);
      return {
        isTurn,
        statText: `${score} pts${p?.hand_count !== undefined ? ` · ${p.hand_count}c` : ''}`,
      };
    },
  });
  root.append(tableEl);

  // Self Seat Anchor Row
  root.append(renderSelfSeatRow({
    mySeatId: me,
    myName: seatName(seats, me),
    isTurn: view.phase === 'play' && Boolean(st.rules?.turn_based_play) && activeSeats.includes(me),
    statText: `${view.scores?.[me] ?? 0} pts · ${hand.length} cards`,
    statusText: view.phase === 'wash'
      ? 'Drag across the felt to wash'
      : selectedCardIds.size > 0
        ? `${selectedCardIds.size} selected`
        : 'Select card(s) to play or meld',
  }));

  // Player Hand
  if (hand.length > 0 && view.phase === 'play') {
    const hEl = document.createElement('div');
    hEl.className = 'fch-hand';
    for (const card of hand) {
      const sel = selectedCardIds.has(card.id);
      hEl.append(renderCardEl(card, {
        playable: true,
        selected: sel,
        onClick: () => {
          if (selectedCardIds.has(card.id)) selectedCardIds.delete(card.id);
          else selectedCardIds.add(card.id);
          rerender();
        },
      }));
    }
    root.append(hEl);
  }
}
