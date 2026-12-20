import {
  sortHandCards,
  renderCardEl,
  renderParlorTable,
  renderSelfSeatRow,
  seatName,
  escapeHtml,
} from './common.js';

let selectedCribIds = new Set();
let claimedPoints = 0;
let lastPhaseKey = '';

const PEG_COLORS = ['#e6bf73', '#56d19a', '#e47467', '#7bb3f0'];

export function renderCribbage(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const myTurn = activeSeats.includes(me);
  const hand = sortHandCards(st.my_hand || st.your_hand || st.hand || [], { mode: prefs?.card_sort || 'rank_then_suit' });
  const target = st.rules?.target_score || 121;
  const legal = view.legal_actions || {};
  const discardedMap = st.discarded || {};
  const orderedSeats = st.seats || seats.map((s) => s.id);
  const handCounts = st.hand_counts || {};

  const phaseKey = `${st.hand_number || 0}:${view.phase}`;
  if (phaseKey !== lastPhaseKey) {
    lastPhaseKey = phaseKey;
    selectedCribIds.clear();
  }
  const handIds = new Set(hand.map((c) => c.id));
  for (const id of [...selectedCribIds]) {
    if (!handIds.has(id)) selectedCribIds.delete(id);
  }

  root.replaceChildren();

  // Walnut 121-Hole Cribbage Pegging Board (compact & legible above table)
  const tracks = Array.isArray(st.tracks) && st.tracks.length
    ? st.tracks.map((t, idx) => ({
        label: (t.members || t.seats || []).map((sid) => seatName(seats, sid)).join(' & ') || t.team_id,
        score: t.front_peg ?? t.score ?? 0,
        color: PEG_COLORS[idx % PEG_COLORS.length],
      }))
    : Object.entries(view.scores || {}).map(([key, score], idx) => ({
        label: seatName(seats, key),
        score,
        color: PEG_COLORS[idx % PEG_COLORS.length],
      }));

  const board = document.createElement('div');
  board.className = 'crib-walnut';
  for (const laneData of tracks) {
    const pct = Math.min(100, Math.max(0, (laneData.score / target) * 100));
    const lane = document.createElement('div');
    lane.className = 'crib-lane';
    lane.innerHTML = `
      <span class="crib-lane-name"><span class="crib-peg-dot" style="background:${laneData.color}"></span>${escapeHtml(laneData.label)}</span>
      <div class="crib-bar"><div class="crib-fill" style="width:${pct}%;background:${laneData.color}"></div></div>
      <span class="crib-lane-score">${laneData.score}<span class="muted" style="font-size:.72rem">/${target}</span></span>
    `;
    board.append(lane);
  }
  root.append(board);

  // Center Arena
  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  centerEl.style.gap = '10px';

  // Starter + Running Count Dial row (when starter exists or during pegging)
  if (st.starter || view.phase === 'pegging') {
    const topStrip = document.createElement('div');
    topStrip.className = 'fch-row';
    topStrip.style.justifyContent = 'center';
    topStrip.style.gap = '18px';

    if (st.starter) {
      const sWrap = document.createElement('div');
      sWrap.className = 'fch-trick-slot';
      sWrap.innerHTML = `<span class="fch-trick-who">Starter</span>`;
      sWrap.append(renderCardEl(st.starter, { compact: true }));
      topStrip.append(sWrap);
    }

    if (view.phase === 'pegging') {
      const dial = document.createElement('div');
      dial.className = 'crib-count-dial';
      dial.innerHTML = `<small>COUNT</small><strong>${st.running_count ?? 0}</strong><small>/ 31</small>`;
      topStrip.append(dial);
    }

    if (st.crib_count > 0) {
      const cribTag = document.createElement('div');
      cribTag.className = 'fch-trick-slot';
      cribTag.innerHTML = `<span class="fch-trick-who">${st.dealer ? `${escapeHtml(seatName(seats, st.dealer))}'s Crib` : 'Crib'} (${st.crib_count})</span>`;
      cribTag.append(renderCardEl(null, { back: true, compact: true }));
      topStrip.append(cribTag);
    }
    centerEl.append(topStrip);
  }

  // Phase controls / display inside felt
  if (view.phase === 'cut_for_dealer') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.textAlign = 'center';
    if (myTurn) {
      well.innerHTML = `<h3 style="margin-bottom:10px">Cut for First Deal</h3>`;
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.textContent = 'Cut a Card';
      b.onclick = () => sendAction({ action: 'cut_for_dealer' });
      well.append(b);
    } else {
      well.innerHTML = `<strong style="color:var(--brass)">Waiting for others to cut…</strong>`;
    }
    centerEl.append(well);
  } else if (view.phase === 'discard_to_crib') {
    const need = legal.required_discards || (orderedSeats.length === 2 ? 2 : 1);
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    const cribOwner = st.dealer === me ? 'Your crib' : `${seatName(seats, st.dealer)}'s crib`;
    if (myTurn) {
      well.innerHTML = `
        <div class="bid-well-head">
          <h3>Build ${escapeHtml(cribOwner)}</h3>
          <span class="muted">${selectedCribIds.size} / ${need} selected</span>
        </div>
      `;
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.style.width = '100%';
      b.disabled = selectedCribIds.size !== need;
      b.textContent = `Send ${selectedCribIds.size}/${need} Card${need === 1 ? '' : 's'} to Crib`;
      b.onclick = () => {
        sendAction({ action: 'discard_to_crib', card_ids: [...selectedCribIds] });
        selectedCribIds.clear();
      };
      well.append(b);
    } else {
      well.style.textAlign = 'center';
      well.innerHTML = `<strong style="color:var(--emerald)">Crib cards laid</strong><div class="muted" style="margin-top:4px">Waiting on the rest of the table…</div>`;
    }
    centerEl.append(well);
  } else if (view.phase === 'cut_starter') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.textAlign = 'center';
    if (myTurn) {
      well.innerHTML = `<h3 style="margin-bottom:10px">Cut the Starter Card</h3>`;
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.textContent = 'Cut Starter';
      b.onclick = () => sendAction({ action: 'cut_starter' });
      well.append(b);
    } else {
      well.innerHTML = `<strong style="color:var(--brass)">${escapeHtml(seatName(seats, activeSeats[0]))} cutting starter…</strong>`;
    }
    centerEl.append(well);
  } else if (view.phase === 'pegging') {
    const recentPegs = st.recent_peg_events || [];
    if (recentPegs.length) {
      const lastPeg = recentPegs[recentPegs.length - 1];
      const who = seatName(seats, lastPeg.seat || lastPeg.seat_id);
      const chip = document.createElement('div');
      chip.className = 'fch-callout brass';
      chip.textContent = `${who ? `${who}: ` : ''}${lastPeg.reason || lastPeg.label || 'Pegged'} +${lastPeg.points ?? 0}`;
      centerEl.append(chip);
    }

    const seq = document.createElement('div');
    seq.className = 'fch-row';
    seq.style.justifyContent = 'center';
    const pile = st.pegging_pile || [];
    if (pile.length === 0) {
      seq.innerHTML = `<span class="muted">Play a card to begin the count</span>`;
    } else {
      for (const p of pile) {
        const slot = document.createElement('div');
        slot.className = 'fch-trick-slot';
        const who = document.createElement('span');
        who.className = 'fch-trick-who';
        who.textContent = seatName(seats, p.seat || p.seat_id);
        slot.append(who, renderCardEl(p.card || p, { compact: true }));
        seq.append(slot);
      }
    }
    centerEl.append(seq);

    if (myTurn && legal.can_go) {
      const goBtn = document.createElement('button');
      goBtn.type = 'button';
      goBtn.className = 'btn primary';
      goBtn.textContent = 'Say "Go"';
      goBtn.onclick = () => sendAction({ action: 'go' });
      centerEl.append(goBtn);
    }
  } else if (view.phase === 'show') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    const curShow = st.current_show || null;
    const shows = st.scored_shows || [];
    const lastScored = shows.length ? shows[shows.length - 1] : null;
    const ownerId = curShow?.seat || lastScored?.seat || activeSeats[0];
    const isCribShow = Boolean(curShow?.is_crib || lastScored?.is_crib);
    const title = ownerId === me
      ? (isCribShow ? 'Your Crib' : 'Your Hand')
      : `${seatName(seats, ownerId)}'s ${isCribShow ? 'Crib' : 'Hand'}`;

    well.innerHTML = `<div class="bid-well-head"><h3>${escapeHtml(title)}</h3><span class="muted">The Show</span></div>`;

    const shownCards = curShow?.cards || lastScored?.cards || [];
    if (shownCards.length) {
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.justifyContent = 'center';
      row.style.marginBottom = '10px';
      for (const c of shownCards) row.append(renderCardEl(c, { compact: true }));
      well.append(row);
    }

    if (lastScored?.breakdown?.length) {
      const tbl = document.createElement('table');
      tbl.className = 'ledger-table';
      tbl.innerHTML = '<tbody></tbody>';
      const tbody = tbl.querySelector('tbody');
      for (const line of lastScored.breakdown) {
        const tr = document.createElement('tr');
        tr.innerHTML = typeof line === 'string'
          ? `<td>${escapeHtml(line)}</td>`
          : `<td>${escapeHtml(line.label)}</td><td class="num pos">+${line.points}</td>`;
        tbody.append(tr);
      }
      well.append(tbl);
    }

    const actions = document.createElement('div');
    actions.className = 'fch-row';
    actions.style.marginTop = '10px';
    if (legal.can_claim_count) {
      const inp = document.createElement('input');
      inp.type = 'number';
      inp.min = '0';
      inp.max = '29';
      inp.value = String(claimedPoints);
      inp.style.width = '76px';
      inp.style.padding = '8px';
      inp.style.borderRadius = '8px';
      inp.style.border = '1px solid var(--hairline-strong)';
      inp.style.background = 'var(--well)';
      inp.style.color = 'var(--text)';
      inp.onchange = () => { claimedPoints = Number(inp.value) || 0; };

      const claimBtn = document.createElement('button');
      claimBtn.type = 'button';
      claimBtn.className = 'btn primary';
      claimBtn.textContent = 'Count Your Hand';
      claimBtn.onclick = () => sendAction({ action: 'claim_count', points: Number(inp.value) || 0 });
      actions.append(inp, claimBtn);
    } else if (legal.can_accept_count) {
      const acc = document.createElement('button');
      acc.type = 'button';
      acc.className = 'btn primary';
      acc.textContent = 'Accept Count';
      acc.onclick = () => sendAction({ action: 'accept_count' });
      const mug = document.createElement('button');
      mug.type = 'button';
      mug.className = 'btn accent';
      mug.textContent = 'Muggins!';
      mug.onclick = () => sendAction({ action: 'muggins' });
      actions.append(acc, mug);
    } else if (myTurn) {
      const adv = document.createElement('button');
      adv.type = 'button';
      adv.className = 'btn primary';
      adv.style.width = '100%';
      adv.textContent = ownerId === me ? 'Count Your Hand' : `Reveal ${seatName(seats, ownerId)}'s ${isCribShow ? 'Crib' : 'Hand'}`;
      adv.onclick = () => sendAction({ action: 'advance_show' });
      actions.append(adv);
    }
    well.append(actions);
    centerEl.append(well);
  } else if (view.phase === 'hand_summary') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.textAlign = 'center';
    well.innerHTML = `<h3>${view.finished ? 'Game Over' : 'Hand Complete'}</h3><p class="muted" style="margin:6px 0 12px">${escapeHtml(view.summary || '')}</p>`;
    if (!view.finished) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary';
      next.textContent = 'Deal Next Hand';
      next.onclick = () => sendAction({ action: 'next_hand' });
      well.append(next);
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
      const isSimultaneous = view.phase === 'discard_to_crib' || view.phase === 'cut_for_dealer';
      const isTurn = !isSimultaneous && activeSeats.includes(seat.id) && view.phase !== 'hand_summary';
      const score = view.scores?.[seat.id] ?? 0;
      const cardsN = handCounts[seat.id];

      let calloutText = '';
      let calloutKind = 'subtle';
      if (view.phase === 'discard_to_crib') {
        calloutText = discardedMap[seat.id] ? 'Ready' : 'Choosing';
        calloutKind = discardedMap[seat.id] ? 'partner' : 'subtle';
      }
      return {
        isTurn,
        isDealer: st.dealer === seat.id,
        statText: `${score} pts${cardsN !== undefined ? ` · ${cardsN}c` : ''}`,
        calloutText,
        calloutKind,
      };
    },
  });
  root.append(tableEl);

  // Self Seat Row
  let statusText = '';
  if (view.phase === 'cut_for_dealer') statusText = myTurn ? 'Your cut' : 'Waiting for cuts…';
  else if (view.phase === 'discard_to_crib') statusText = myTurn ? 'Pick crib cards' : 'Crib cards set';
  else if (view.phase === 'cut_starter') statusText = myTurn ? 'Cut starter' : `${seatName(seats, activeSeats[0])} cutting…`;
  else if (view.phase === 'pegging') statusText = myTurn ? (legal.can_go ? 'Say Go' : 'Your peg') : `${seatName(seats, activeSeats[0])}'s peg`;
  else if (view.phase === 'show') statusText = myTurn ? 'Your show' : 'Counting hands';

  root.append(renderSelfSeatRow({
    mySeatId: me,
    myName: seatName(seats, me),
    isTurn: myTurn,
    isDealer: st.dealer === me,
    statText: `${view.scores?.[me] ?? 0} pts`,
    statusText,
  }));

  // Player Hand
  const playableIds = Array.isArray(legal.playable_card_ids) ? new Set(legal.playable_card_ids) : null;
  const isDiscard = view.phase === 'discard_to_crib' && myTurn;
  const isPeg = view.phase === 'pegging' && myTurn && !legal.can_go;

  if (hand.length > 0) {
    const handEl = document.createElement('div');
    handEl.className = 'fch-hand';
    for (const card of hand) {
      const sel = isDiscard && selectedCribIds.has(card.id);
      const canPegThis = isPeg && (!playableIds || playableIds.has(card.id));
      handEl.append(renderCardEl(card, {
        playable: isDiscard || canPegThis,
        selected: sel,
        dimmed: isPeg && !canPegThis,
        bottomBadge: sel ? 'CRIB' : null,
        bottomBadgeKind: 'drop',
        onClick: isDiscard
          ? () => {
              if (selectedCribIds.has(card.id)) selectedCribIds.delete(card.id);
              else selectedCribIds.add(card.id);
              rerender();
            }
          : canPegThis
            ? () => sendAction({ action: 'play_card', card_id: card.id })
            : null,
      }));
    }
    root.append(handEl);
  }
}
