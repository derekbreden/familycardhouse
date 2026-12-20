import {
  orderCribbageHand,
  renderCardEl,
  renderHeldFan,
  renderParlorTable,
  renderPlayerDock,
  seatName,
  escapeHtml,
} from './common.js';

let selectedCribIds = new Set();
let inspectedCardId = null;
let claimedPoints = 0;
let lastPhaseKey = '';

// Peg colors appear ONLY as small dots beside player names and on the walnut board (NEVER amber / video border!)
const PEG_COLORS = ['#d6443e', '#faf6ee', '#4ade80', '#60a5fa'];

export function renderCribbage(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const myTurn = activeSeats.includes(me);
  const handRaw = st.my_hand || st.your_hand || st.hand || [];
  // Strict Ace-Low Ascending Order (`A=1, 2, 3, ..., 10, J, Q, K`)
  const orderedHand = orderCribbageHand(handRaw);
  const target = st.rules?.target_score || 121;
  const legal = view.legal_actions || {};
  const discardedMap = st.discarded || {};
  const orderedSeats = st.seats || seats.map((s) => s.id);
  const handCounts = st.hand_counts || {};

  const phaseKey = `${st.hand_number || 0}:${view.phase}`;
  if (phaseKey !== lastPhaseKey) {
    lastPhaseKey = phaseKey;
    selectedCribIds.clear();
    inspectedCardId = null;
  }

  const tracks = Array.isArray(st.tracks) && st.tracks.length
    ? st.tracks.map((t, idx) => ({
        members: t.members || t.seats || [],
        label: (t.members || t.seats || []).map((sid) => seatName(seats, sid)).join(' & ') || t.team_id,
        frontPeg: t.front_peg ?? t.score ?? 0,
        backPeg: t.back_peg ?? 0,
        color: PEG_COLORS[idx % PEG_COLORS.length],
      }))
    : Object.entries(view.scores || {}).map(([key, score], idx) => ({
        members: [key],
        label: seatName(seats, key),
        frontPeg: score,
        backPeg: 0,
        color: PEG_COLORS[idx % PEG_COLORS.length],
      }));

  const pegColorFor = (sid) => {
    const found = tracks.find((t) => t.members.includes(sid));
    return found ? found.color : PEG_COLORS[0];
  };

  const scoreFor = (sid) => {
    const found = tracks.find((t) => t.members.includes(sid));
    return found ? found.frontPeg : (view.scores?.[sid] ?? 0);
  };

  root.replaceChildren();

  // 2-Peg Leapfrog Walnut 121-Hole Board grouped into 5-Hole Streets (`30 / 60 / 90 S / 121`)
  const board = document.createElement('div');
  board.className = 'crib-walnut';
  board.innerHTML = `
    <div class="crib-streets-head">
      <span>START</span><span>30</span><span>60</span><span class="skunk">90 · S</span><span>${target}</span>
    </div>
  `;
  for (const laneData of tracks) {
    const rawBack = (laneData.backPeg / target) * 100;
    const rawFront = (laneData.frontPeg / target) * 100;
    const bPct = Math.min(93, Math.max(2.2, rawBack));
    const fPct = Math.min(98, Math.max(bPct + 3.2, rawFront));
    const lane = document.createElement('div');
    lane.className = 'crib-lane';
    lane.innerHTML = `
      <span class="crib-lane-name"><span class="crib-peg-dot" style="background:${laneData.color}"></span>${escapeHtml(laneData.label)}</span>
      <div class="crib-track">
        <span class="crib-peg back" style="left:${bPct.toFixed(2)}%;background:${laneData.color}"></span>
        <span class="crib-peg front" style="left:${fPct.toFixed(2)}%;background:${laneData.color}"></span>
      </div>
      <span class="crib-lane-score">${laneData.frontPeg}</span>
    `;
    board.append(lane);
  }
  root.append(board);

  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  centerEl.style.gap = '10px';

  if (view.phase === 'cut_for_dealer') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.textAlign = 'center';
    if (myTurn) {
      well.innerHTML = '<h3 style="margin-bottom:10px">Cut for First Deal</h3>';
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.textContent = 'Cut Deck';
      b.onclick = () => sendAction({ action: 'cut_for_dealer' });
      well.append(b);
    } else {
      well.innerHTML = '<span class="muted">Waiting for dealer cut</span>';
    }
    centerEl.append(well);
  } else if (view.phase === 'discard_to_crib') {
    const need = legal.required_discards || (orderedSeats.length === 2 ? 2 : 1);
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    const cribOwner = st.dealer === me ? 'Your Crib' : `${seatName(seats, st.dealer)}'s Crib`;
    if (myTurn) {
      well.innerHTML = `<div class="bid-well-head"><h3>Build ${escapeHtml(cribOwner)}</h3><span class="muted">${selectedCribIds.size}/${need}</span></div>`;
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.style.width = '100%';
      b.disabled = selectedCribIds.size !== need;
      b.textContent = `Send ${selectedCribIds.size}/${need} to ${cribOwner}`;
      b.onclick = () => {
        sendAction({ action: 'discard_to_crib', card_ids: [...selectedCribIds] });
        selectedCribIds.clear();
      };
      well.append(b);
    } else {
      well.innerHTML = '<span class="muted">Crib cards laid — waiting on opponent</span>';
    }
    centerEl.append(well);
  } else if (view.phase === 'cut_starter') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.textAlign = 'center';
    if (myTurn) {
      well.innerHTML = '<h3 style="margin-bottom:10px">Cut Starter Card</h3>';
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.textContent = 'Cut Deck';
      b.onclick = () => sendAction({ action: 'cut_starter' });
      well.append(b);
    } else {
      well.innerHTML = '<span class="muted">Waiting for starter cut</span>';
    }
    centerEl.append(well);
  } else if (view.phase === 'pegging') {
    const pegRow = document.createElement('div');
    pegRow.className = 'fch-row';
    pegRow.style.justifyContent = 'center';
    pegRow.style.gap = '20px';

    // Starter physically ON TOP of Stock Deck!
    const stockSlot = document.createElement('div');
    stockSlot.className = 'fch-trick-slot';
    const stack = document.createElement('div');
    stack.className = 'crib-stock-stack';
    stack.append(renderCardEl(null, { back: true, compact: true }));
    if (st.starter) {
      const topStarter = renderCardEl(st.starter, { compact: true });
      topStarter.classList.add('starter-top');
      stack.append(topStarter);
    }
    stockSlot.append(stack);
    const sLbl = document.createElement('span');
    sLbl.className = 'fch-felt-label';
    sLbl.textContent = st.starter ? 'Starter' : 'Stock';
    stockSlot.append(sLbl);
    pegRow.append(stockSlot);

    // Owner-offset played pegging stream (ZERO gold glows!)
    const stream = document.createElement('div');
    stream.className = 'crib-peg-stream';
    const pile = st.pegging_pile || [];
    if (!pile.length) {
      stream.innerHTML = '<span class="muted">Lead any card</span>';
    } else {
      for (const item of pile) {
        const wrap = document.createElement('div');
        wrap.className = 'peg-card-wrap ' + (item.seat === me ? 'mine' : 'opp');
        wrap.append(renderCardEl(item.card, { compact: true }));
        stream.append(wrap);
      }
    }
    pegRow.append(stream);

    // Quiet smoked-baize COUNT / 31 dial (ZERO gold border!)
    const dial = document.createElement('div');
    dial.className = 'crib-count-dial';
    dial.innerHTML = `<small>COUNT</small><strong>${st.running_count ?? 0}</strong><small>of 31</small>`;
    pegRow.append(dial);
    centerEl.append(pegRow);

    if (legal.can_go) {
      const goBtn = document.createElement('button');
      goBtn.type = 'button';
      goBtn.className = 'btn primary';
      goBtn.textContent = 'Say Go';
      goBtn.onclick = () => sendAction({ action: 'go' });
      centerEl.append(goBtn);
    }
  } else if (view.phase === 'show') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.textAlign = 'center';
    const cur = st.current_show;
    if (cur) {
      const ownerLabel = `${cur.owner === me ? 'Your' : `${seatName(seats, cur.owner)}'s`} ${cur.is_crib ? 'Crib' : 'Hand'}`;
      well.innerHTML = `<h3 style="margin-bottom:8px">${escapeHtml(ownerLabel)}</h3>`;
      if (cur.cards?.length) {
        const row = document.createElement('div');
        row.className = 'fch-row';
        row.style.justifyContent = 'center';
        row.style.marginBottom = '10px';
        for (const item of orderCribbageHand(cur.cards)) {
          row.append(renderCardEl(item.card, { compact: true }));
        }
        if (st.starter) row.append(renderCardEl(st.starter, { compact: true }));
        well.append(row);
      }
    }
    if (legal.can_claim_count) {
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.justifyContent = 'center';
      const inp = document.createElement('input');
      inp.type = 'number';
      inp.min = '0';
      inp.max = '29';
      inp.value = String(claimedPoints);
      inp.style.width = '72px';
      inp.oninput = () => { claimedPoints = Number(inp.value) || 0; };
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'btn primary';
      btn.textContent = 'Claim Points';
      btn.onclick = () => sendAction({ action: 'claim_count', points: claimedPoints });
      row.append(inp, btn);
      well.append(row);
    } else if (legal.can_accept_count || legal.can_muggins) {
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.justifyContent = 'center';
      if (legal.can_accept_count) {
        const acc = document.createElement('button');
        acc.type = 'button';
        acc.className = 'btn primary';
        acc.textContent = `Accept ${cur?.claimed_points ?? 0}`;
        acc.onclick = () => sendAction({ action: 'accept_count' });
        row.append(acc);
      }
      if (legal.can_muggins) {
        const mug = document.createElement('button');
        mug.type = 'button';
        mug.className = 'btn';
        mug.textContent = 'Muggins!';
        mug.onclick = () => sendAction({ action: 'muggins' });
        row.append(mug);
      }
      well.append(row);
    } else if (legal.can_advance_show) {
      const adv = document.createElement('button');
      adv.type = 'button';
      adv.className = 'btn primary';
      adv.textContent = 'Count Hand';
      adv.onclick = () => sendAction({ action: 'advance_show' });
      well.append(adv);
    }
    centerEl.append(well);
  } else if (view.phase === 'hand_summary' || view.phase === 'game_over') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.innerHTML = '<h3>Hand Complete</h3>';
    for (const sc of st.scored_shows || []) {
      const line = document.createElement('div');
      line.style.marginTop = '6px';
      line.innerHTML = `<strong>${escapeHtml(seatName(seats, sc.owner))}'s ${sc.is_crib ? 'Crib' : 'Hand'}</strong>: +${sc.awarded_points}`;
      well.append(line);
    }
    if (legal.can_next_hand) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary';
      next.style.width = '100%';
      next.style.marginTop = '12px';
      next.textContent = 'Deal Next Hand';
      next.onclick = () => sendAction({ action: 'next_hand' });
      well.append(next);
    }
    centerEl.append(well);
  }

  const turnLabel = {
    cut_for_dealer: 'CUTTING',
    discard_to_crib: 'TO CRIB',
    cut_starter: 'CUTTING',
    pegging: 'PEGGING',
    show: 'COUNTING',
  }[view.phase] || 'TURN';

  const table = renderParlorTable({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
    centerEl,
    seatProps: (seat) => {
      const isDealer = st.dealer === seat.id;
      const cribNote = isDealer && st.crib_count > 0 ? `Crib (${st.crib_count})` : '';
      // During simultaneous discard_to_crib, keep opponent chairs quiet so ONLY your Self-Chair holds the Turn Beacon!
      return {
        isTurn: view.phase !== 'discard_to_crib' && activeSeats.includes(seat.id),
        turnLabel,
        isDealer,
        pegDotColor: pegColorFor(seat.id),
        statText: `${scoreFor(seat.id)} / ${target}`,
        cardCount: handCounts[seat.id] ?? 0,
        calloutText: cribNote || (view.phase === 'discard_to_crib' && discardedMap[seat.id] ? 'Ready' : ''),
        calloutKind: cribNote ? 'brass' : 'subtle',
      };
    },
  });
  root.append(table);

  // Bottom Player Dock: Symmetric 4:3 Self-Chair + Ace-Low Ascending Fan + Crib Pile if You deal
  const isDiscard = view.phase === 'discard_to_crib' && myTurn;
  const isPeg = view.phase === 'pegging' && myTurn;
  const playableSet = new Set(isDiscard ? handRaw.map((c) => c.id) : (legal.playable_card_ids || []));

  const fanEl = orderedHand.length
    ? renderHeldFan(orderedHand, {
        prefs,
        playableIds: isDiscard || isPeg ? playableSet : null,
        selectedIds: isDiscard ? selectedCribIds : (inspectedCardId ? new Set([inspectedCardId]) : null),
        dimNonPlayable: isPeg,
        onCardClick: (card) => {
          if (isDiscard) {
            const need = legal.required_discards || (orderedSeats.length === 2 ? 2 : 1);
            if (selectedCribIds.has(card.id)) selectedCribIds.delete(card.id);
            else if (selectedCribIds.size < need) selectedCribIds.add(card.id);
            rerender();
          } else if (isPeg && playableSet.has(card.id)) {
            inspectedCardId = null;
            sendAction({ action: 'play_card', card_id: card.id });
          } else {
            inspectedCardId = inspectedCardId === card.id ? null : card.id;
            rerender();
          }
        },
      })
    : null;

  let selfCompanionEl = null;
  if (st.dealer === me && st.crib_count > 0) {
    const crib = document.createElement('div');
    crib.className = 'fch-trick-slot';
    crib.append(renderCardEl(null, { back: true, compact: true, deckBack: 'midnight' }));
    const lbl = document.createElement('span');
    lbl.className = 'fch-felt-label';
    lbl.textContent = `Crib (${st.crib_count})`;
    crib.append(lbl);
    selfCompanionEl = crib;
  }

  root.append(renderPlayerDock({
    mySeatId: me,
    myName: seatName(seats, me),
    video,
    isTurn: myTurn,
    turnLabel: view.phase === 'discard_to_crib' ? 'TO CRIB' : 'YOUR TURN',
    isDealer: st.dealer === me,
    pegDotColor: pegColorFor(me),
    statText: `${scoreFor(me)} / ${target}`,
    calloutText: st.dealer === me && !(st.crib_count > 0) ? 'Your Crib' : '',
    calloutKind: 'subtle',
    selfCompanionEl,
    fanEl,
    utilityEl: null,
    prefs,
  }));
}
