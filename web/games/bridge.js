import {
  SUIT_SYMBOLS,
  sortHandCards,
  renderCardEl,
  renderParlorTable,
  renderSelfSeatRow,
  seatName,
  escapeHtml,
} from './common.js';

let selectedLevel = 1;

const STRAINS = [
  ['clubs', '♣', false],
  ['diamonds', '♦', true],
  ['hearts', '♥', true],
  ['spades', '♠', false],
  ['notrump', 'NT', false],
];

const COMPASS_SHORT = { north: 'N', east: 'E', south: 'S', west: 'W' };

function getAllowed(view, name) {
  const allowed = view.legal_actions?.allowed;
  if (!Array.isArray(allowed)) return null;
  return allowed.find((a) => a.action === name) || null;
}

function formatBidCall(entry) {
  if (!entry) return '';
  const c = entry.call && typeof entry.call === 'object' ? entry.call : entry;
  const tag = String(c.call || c.kind || '').toLowerCase();
  if (tag === 'pass') return 'Pass';
  if (tag === 'double') return '<span class="bridge-bid-chip red">X</span>';
  if (tag === 'redouble') return '<span class="bridge-bid-chip red">XX</span>';
  const lvl = c.level ?? entry.level;
  const strain = c.strain ?? entry.strain;
  if (!lvl) return '';
  const sym = strain === 'notrump' ? 'NT' : (SUIT_SYMBOLS[strain] || strain);
  const red = strain === 'hearts' || strain === 'diamonds';
  return `<span class="bridge-bid-chip${red ? ' red' : ''}">${lvl}${sym}</span>`;
}

function formatVulnerability(v) {
  if (!v) return 'None';
  if (typeof v === 'string') return v.replace(/_/g, ' ');
  if (v.ns && v.ew) return 'Both';
  if (v.ns) return 'NS';
  if (v.ew) return 'EW';
  return 'None';
}

export function renderBridge(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const myTurn = activeSeats.includes(me);
  const contractObj = st.contract || null;
  const trumpStrain = contractObj?.strain && contractObj.strain !== 'notrump' ? contractObj.strain : null;
  const hand = sortHandCards(st.your_hand || st.hand || [], { trumpSuit: trumpStrain, mode: prefs?.card_sort || 'trump_first' });
  const dummyHand = sortHandCards(st.dummy_hand || [], { trumpSuit: trumpStrain, mode: 'suit_then_rank' });
  const trick = st.current_trick || [];
  const tricksWon = st.tricks_won || {};
  const declarerSeat = contractObj?.declarer || st.declarer;
  const dummySeat = contractObj?.dummy || st.dummy_seat;
  const turnHandSeat = st.turn_hand_seat || activeSeats[0];
  const orderedSeats = st.seats || seats.map((s) => s.id);
  const handCounts = st.hand_counts || {};

  // Map seat -> compass letter
  const seatCompass = new Map();
  for (const [comp, sid] of Object.entries(st.compass_seats || {})) {
    seatCompass.set(sid, COMPASS_SHORT[comp.toLowerCase()] || comp.toUpperCase());
  }

  root.replaceChildren();

  // Compact Context Bar
  const contractText = contractObj
    ? `${contractObj.level}${contractObj.strain === 'notrump' ? 'NT' : (SUIT_SYMBOLS[contractObj.strain] || contractObj.strain)}${contractObj.redoubled ? 'XX' : contractObj.doubled ? 'X' : ''} by ${seatName(seats, declarerSeat)}`
    : 'Auction';
  const vul = formatVulnerability(st.vulnerability);
  const ctxBar = document.createElement('div');
  ctxBar.className = 'fch-context-bar';
  ctxBar.innerHTML = `
    <span>Deal ${st.deal_number || 1}</span>
    <span class="muted">·</span>
    <span>Vul: ${escapeHtml(vul)}</span>
    <span class="muted">·</span>
    <strong class="brass">${escapeHtml(contractText)}</strong>
    <span class="muted">·</span>
    <span>Tricks NS ${tricksWon.NS ?? 0} · EW ${tricksWon.EW ?? 0}</span>
  `;
  root.append(ctxBar);

  // Center Arena
  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  centerEl.style.gap = '10px';

  if (view.phase === 'auction') {
    const split = document.createElement('div');
    split.className = 'bridge-auction-split';

    // Left: Live 4-Column Auction History
    const histBox = document.createElement('div');
    histBox.className = 'fch-panel';
    const cols = ['north', 'east', 'south', 'west'];
    const dealerIdx = Math.max(0, cols.findIndex((c) => st.compass_seats?.[c] === st.dealer));
    const history = st.auction?.history || [];

    const tbl = document.createElement('table');
    tbl.className = 'bridge-auction-table';
    const thead = document.createElement('thead');
    const htr = document.createElement('tr');
    for (const c of cols) {
      const sid = st.compass_seats?.[c];
      const th = document.createElement('th');
      if (sid && sid === turnHandSeat) th.className = 'is-turn';
      th.textContent = `${COMPASS_SHORT[c]} · ${seatName(seats, sid).split(' ')[0]}`;
      htr.append(th);
    }
    thead.append(htr);
    tbl.append(thead);

    const tbody = document.createElement('tbody');
    const padded = [...Array(dealerIdx).fill(null), ...history];
    if (padded.length === 0) {
      const tr = document.createElement('tr');
      tr.innerHTML = '<td colspan="4" class="muted">Opening bid</td>';
      tbody.append(tr);
    } else {
      for (let i = 0; i < padded.length; i += 4) {
        const tr = document.createElement('tr');
        for (let j = 0; j < 4; j++) {
          const td = document.createElement('td');
          const entry = padded[i + j];
          td.innerHTML = entry ? formatBidCall(entry) : '—';
          tr.append(td);
        }
        tbody.append(tr);
      }
    }
    tbl.append(tbody);
    histBox.append(tbl);
    split.append(histBox);

    // Right: Bidding Box
    const bidBox = document.createElement('div');
    bidBox.className = 'fch-panel';
    const bidAction = getAllowed(view, 'bid');
    const legalBidSet = new Set(
      (bidAction?.options || []).map((o) => `${o.level}:${o.strain}`),
    );
    const hasExplicitOptions = Array.isArray(bidAction?.options);

    // Ensure selectedLevel points to a level that still has at least one legal bid
    if (hasExplicitOptions && bidAction.options.length > 0) {
      const minLegalLevel = Math.min(...bidAction.options.map((o) => o.level));
      if (selectedLevel < minLegalLevel) selectedLevel = minLegalLevel;
    }

    if (myTurn) {
      bidBox.innerHTML = `<div class="bid-well-head" style="margin-bottom:8px"><h3 style="font-size:1.1rem">Your Call</h3><span class="muted">Level ${selectedLevel}</span></div>`;

      const lvlRow = document.createElement('div');
      lvlRow.className = 'bridge-levels';
      for (let l = 1; l <= 7; l++) {
        const anyAtLevel = !hasExplicitOptions || STRAINS.some(([s]) => legalBidSet.has(`${l}:${s}`));
        const b = document.createElement('button');
        b.type = 'button';
        b.className = selectedLevel === l ? 'btn primary' : 'btn subtle';
        b.style.padding = '6px 0';
        b.disabled = !anyAtLevel;
        b.textContent = String(l);
        b.onclick = () => {
          selectedLevel = l;
          rerender();
        };
        lvlRow.append(b);
      }
      bidBox.append(lvlRow);

      const strainRow = document.createElement('div');
      strainRow.className = 'bridge-strains';
      for (const [strain, label, isRed] of STRAINS) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'bridge-strain-btn' + (isRed ? ' red' : '');
        const ok = !hasExplicitOptions || legalBidSet.has(`${selectedLevel}:${strain}`);
        b.disabled = !ok;
        b.textContent = `${selectedLevel}${label}`;
        b.onclick = () => sendAction({ action: 'bid', level: selectedLevel, strain });
        strainRow.append(b);
      }
      bidBox.append(strainRow);

      const actRow = document.createElement('div');
      actRow.className = 'fch-row';
      actRow.style.justifyContent = 'stretch';

      const passBtn = document.createElement('button');
      passBtn.type = 'button';
      passBtn.className = 'btn subtle';
      passBtn.style.flex = '1';
      passBtn.textContent = 'Pass';
      passBtn.onclick = () => sendAction({ action: 'pass' });
      actRow.append(passBtn);

      if (getAllowed(view, 'double')) {
        const dblBtn = document.createElement('button');
        dblBtn.type = 'button';
        dblBtn.className = 'btn accent';
        dblBtn.textContent = 'Double (X)';
        dblBtn.onclick = () => sendAction({ action: 'double' });
        actRow.append(dblBtn);
      }
      if (getAllowed(view, 'redouble')) {
        const rdblBtn = document.createElement('button');
        rdblBtn.type = 'button';
        rdblBtn.className = 'btn accent';
        rdblBtn.textContent = 'Redouble (XX)';
        rdblBtn.onclick = () => sendAction({ action: 'redouble' });
        actRow.append(rdblBtn);
      }
      bidBox.append(actRow);
    } else {
      bidBox.style.display = 'grid';
      bidBox.style.placeItems = 'center';
      bidBox.innerHTML = `<div style="text-align:center"><strong style="color:var(--brass)">${escapeHtml(seatName(seats, turnHandSeat))} to call</strong><div class="muted" style="margin-top:4px">Auction in progress</div></div>`;
    }

    split.append(bidBox);
    centerEl.append(split);
  } else if (view.phase === 'hand_summary') {
    const sBox = document.createElement('div');
    sBox.className = 'fch-panel bid-well';
    sBox.innerHTML = `
      <div class="bid-well-head">
        <h3>${view.finished ? 'Match Complete' : `Deal ${st.deal_number || ''} Complete`}</h3>
        <span class="muted">NS ${view.scores?.NS ?? 0} · EW ${view.scores?.EW ?? 0}</span>
      </div>
      <p style="margin:6px 0 12px;color:var(--text-2)">${escapeHtml(view.summary || '')}</p>
    `;
    if (!view.finished) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary';
      next.style.width = '100%';
      next.textContent = 'Deal Next Board';
      next.onclick = () => sendAction({ action: 'next_hand' });
      sBox.append(next);
    }
    centerEl.append(sBox);
  } else {
    // Play phase: Exposed Dummy + Spatial Trick Arena
    const playAction = getAllowed(view, 'play_card');
    const playableIds = Array.isArray(playAction?.playable_card_ids)
      ? new Set(playAction.playable_card_ids)
      : null;

    if (st.dummy_exposed && dummyHand.length > 0) {
      const canPlayDummy = myTurn && turnHandSeat === dummySeat && me === declarerSeat;
      const dBox = document.createElement('div');
      dBox.className = 'bridge-dummy-tray' + (canPlayDummy ? ' active-dummy' : '');
      dBox.innerHTML = `
        <div class="fch-row" style="justify-content:space-between;margin-bottom:6px">
          <strong>Dummy · ${escapeHtml(seatName(seats, dummySeat))}</strong>
          <span class="${canPlayDummy ? 'fch-self-turn' : 'muted'}">${canPlayDummy ? 'Play from dummy' : `${dummyHand.length} cards`}</span>
        </div>
      `;
      const dHand = document.createElement('div');
      dHand.className = 'fch-hand';
      dHand.style.padding = '2px 0';
      for (const card of dummyHand) {
        const ok = canPlayDummy && (!playableIds || playableIds.has(card.id));
        dHand.append(renderCardEl(card, {
          compact: true,
          playable: ok,
          dimmed: canPlayDummy && !ok,
          onClick: ok ? () => sendAction({ action: 'play_card', card_id: card.id }) : null,
        }));
      }
      dBox.append(dHand);
      centerEl.append(dBox);
    }

    const arena = document.createElement('div');
    arena.className = 'fch-trick-arena';
    if (trick.length === 0) {
      const leadWho = seatName(seats, turnHandSeat);
      arena.innerHTML = `<span class="muted" style="font-weight:600">${myTurn ? 'Your lead' : `Waiting for ${escapeHtml(leadWho)} to lead`}</span>`;
    } else {
      for (const p of trick) {
        const sid = p.seat || p.seat_id;
        const slot = document.createElement('div');
        slot.className = 'fch-trick-slot';
        const who = document.createElement('span');
        who.className = 'fch-trick-who';
        who.textContent = `${seatCompass.get(sid) || ''} ${seatName(seats, sid)}`.trim();
        slot.append(who, renderCardEl(p.card));
        arena.append(slot);
      }
    }
    centerEl.append(arena);
  }

  // Parlor Table Perimeter (4 Compass Seats)
  const tableEl = renderParlorTable({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
    centerEl,
    seatProps: (seat) => {
      const comp = seatCompass.get(seat.id) || '';
      const cardsN = handCounts[seat.id];
      const roleTag = seat.id === declarerSeat
        ? 'Declarer'
        : seat.id === dummySeat
          ? 'Dummy'
          : '';
      return {
        isTurn: turnHandSeat === seat.id && view.phase !== 'hand_summary',
        turnLabel: view.phase === 'auction' ? 'To Call' : 'Turn',
        isDealer: st.dealer === seat.id,
        statText: [comp, cardsN !== undefined ? `${cardsN}c` : ''].filter(Boolean).join(' · '),
        calloutText: roleTag,
        calloutKind: seat.id === declarerSeat ? 'brass' : 'subtle',
      };
    },
  });
  root.append(tableEl);

  // Self Seat Anchor Row
  const myComp = seatCompass.get(me) || '';
  const playAction = getAllowed(view, 'play_card');
  const playableIds = Array.isArray(playAction?.playable_card_ids)
    ? new Set(playAction.playable_card_ids)
    : null;
  const canPlayOwn = view.phase === 'play' && myTurn && turnHandSeat === me && me !== dummySeat;
  const canPlayDummy = view.phase === 'play' && myTurn && turnHandSeat === dummySeat && me === declarerSeat;

  let statusText = '';
  if (view.phase === 'auction') statusText = myTurn ? 'Your call' : `${seatName(seats, turnHandSeat)} calling…`;
  else if (view.phase === 'play') {
    if (canPlayOwn) statusText = 'Your play';
    else if (canPlayDummy) statusText = 'Play from dummy';
    else if (me === dummySeat && st.dummy_exposed) statusText = 'You are dummy';
    else statusText = `${seatName(seats, turnHandSeat)}'s turn`;
  }

  root.append(renderSelfSeatRow({
    mySeatId: me,
    myName: seatName(seats, me),
    isTurn: myTurn,
    isDealer: st.dealer === me,
    statText: [myComp, me === declarerSeat ? 'Declarer' : (me === dummySeat ? 'Dummy' : '')].filter(Boolean).join(' · '),
    statusText,
  }));

  // Own Hand
  if (hand.length > 0 && !(me === dummySeat && st.dummy_exposed)) {
    const handEl = document.createElement('div');
    handEl.className = 'fch-hand';
    for (const card of hand) {
      const ok = canPlayOwn && (!playableIds || playableIds.has(card.id));
      handEl.append(renderCardEl(card, {
        playable: ok,
        dimmed: canPlayOwn && !ok,
        onClick: ok ? () => sendAction({ action: 'play_card', card_id: card.id }) : null,
      }));
    }
    root.append(handEl);
  }
}
