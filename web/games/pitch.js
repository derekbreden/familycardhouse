import {
  SUIT_SYMBOLS,
  SUIT_NAMES,
  cardParts,
  sameColorSuit,
  orderPitchHand,
  pitchExchangePartition,
  pitchCardRole,
  pitchTrumpStrength,
  renderCardEl,
  renderHeldFan,
  renderParlorTable,
  renderPlayerDock,
  seatName,
  escapeHtml,
} from './common.js';

let selectedDiscardIds = new Set();
let previewTrumpSuit = null;
let chosenSuit = 'hearts';
// Golden — see FOR-GOLDEN/README.md at the repo root for the default ace and Q♦ → Q♥ self-call. Remove this note and the pack after reading.
let chosenPartnerRank = 'ace';
let inspectedCardId = null;
let lastHandVersionKey = '';

function getAllowedAction(view, name) {
  const allowed = view.legal_actions?.allowed;
  if (!Array.isArray(allowed)) return null;
  return allowed.find((a) => a.action === name) || null;
}

function partnerRankOptions(suit, pointsMode = 'thirteen') {
  const sym = SUIT_SYMBOLS[suit] || '';
  const offSuit = sameColorSuit(suit);
  const offSym = SUIT_SYMBOLS[offSuit] || '';
  const opts = [
    ['ace', `A${sym}`],
    ['king', `K${sym}`],
    ['queen', `Q${sym}`],
    ['jack', `J${sym}`],
  ];
  if (pointsMode !== 'three') {
    opts.push(['off_jack', `Off-J ${offSym}`]);
    opts.push(['high_joker', 'Hi ★']);
    opts.push(['low_joker', 'Lo ☆']);
  }
  opts.push(['ten', `10${sym}`]);
  opts.push(['three', `3${sym}`]);
  if (pointsMode === 'thirteen') {
    opts.push(['off_three', `Off-3 ${offSym}`]);
  }
  opts.push(['two', `2${sym}`]);
  opts.push(['alone', 'Alone']);
  return opts;
}

function prestageOffSuitDiscards(hand, trumpSuit, pointsMode, discardAction) {
  selectedDiscardIds.clear();
  if (!discardAction) return;
  const discardable = new Set(discardAction.discardable_card_ids || hand.map((c) => c.id));
  const minDiscard = discardAction.min_cards ?? 0;
  const maxDiscard = discardAction.max_cards ?? discardable.size;

  const offSuits = hand
    .filter((c) => discardable.has(c.id) && !pitchCardRole(c, trumpSuit, pointsMode).isTrump)
    .sort((a, b) => (a.id || 0) - (b.id || 0));

  const target = Math.max(minDiscard, Math.min(maxDiscard, offSuits.length));
  for (const c of offSuits.slice(0, target)) {
    selectedDiscardIds.add(c.id);
  }
  if (selectedDiscardIds.size < minDiscard) {
    const rest = hand
      .filter((c) => discardable.has(c.id) && !selectedDiscardIds.has(c.id))
      .sort((a, b) => (pitchTrumpStrength(a, trumpSuit, pointsMode) || 0) - (pitchTrumpStrength(b, trumpSuit, pointsMode) || 0));
    for (const c of rest) {
      if (selectedDiscardIds.size >= minDiscard) break;
      selectedDiscardIds.add(c.id);
    }
  }
}

export function renderPitch(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const myTurn = activeSeats.includes(me);
  const handRaw = st.your_hand || st.hand || [];
  const trick = st.current_trick || st.trick || [];
  const auc = st.auction || {};
  const scores = view.scores || {};
  const handCounts = st.hand_counts || {};
  const exchangeDone = st.exchange_done || {};
  const rules = st.rules || {};
  const pointsMode = rules.points_mode || 'thirteen';

  const handKey = `${st.hand_number || 0}:${view.phase}`;
  if (handKey !== lastHandVersionKey) {
    lastHandVersionKey = handKey;
    inspectedCardId = null;
    if (view.phase === 'exchange') {
      prestageOffSuitDiscards(handRaw, st.trump, pointsMode, getAllowedAction(view, 'discard'));
    } else {
      selectedDiscardIds.clear();
      if (view.phase === 'play' || view.phase === 'cut') previewTrumpSuit = null;
    }
  }

  const isChooseTrumpPhase = view.phase === 'choose_trump' || view.phase === 'choose_trump_and_partner';
  const activeSortTrump = st.trump
    || (isChooseTrumpPhase && myTurn ? chosenSuit : null)
    || previewTrumpSuit;
  const orderedHand = orderPitchHand(handRaw, { trumpSuit: activeSortTrump, pointsMode });

  const lastBidBySeat = new Map();
  for (const entry of auc.history || []) {
    const sid = entry.seat || entry.seat_id;
    if (!sid) continue;
    const b = entry.bid && typeof entry.bid === 'object' ? entry.bid : entry;
    const kind = String(b.kind || '').toLowerCase();
    if (kind === 'moon' || entry.moon) {
      lastBidBySeat.set(sid, { text: 'Moon', kind: 'alert' });
    } else if (kind === 'pass' || entry.pass || (b.amount == null && typeof entry.bid !== 'number')) {
      lastBidBySeat.set(sid, { text: 'Pass', kind: 'subtle' });
    } else {
      lastBidBySeat.set(sid, { text: `Bid ${b.amount ?? entry.bid}`, kind: 'brass' });
    }
  }

  root.replaceChildren();

  // Quiet top status context strip (NO gold borders!)
  const ctxParts = [];
  if (st.trump) {
    const sym = SUIT_SYMBOLS[st.trump] || st.trump;
    const isRed = st.trump === 'hearts' || st.trump === 'diamonds';
    ctxParts.push(`<strong style="color:${isRed ? '#f47c86' : 'var(--text)'}">${sym} ${SUIT_NAMES[st.trump] || st.trump}</strong>`);
  }
  if (auc.high_bidder && view.phase !== 'auction') {
    const bidLabel = auc.high_bid_moon ? 'Moon' : `Bid ${auc.high_bid}`;
    ctxParts.push(`<span>${bidLabel} (${escapeHtml(seatName(seats, auc.high_bidder))})</span>`);
  }
  if (st.going_alone) {
    ctxParts.push('<span>Alone</span>');
  } else if (st.partner_revealed && st.partner_seat) {
    ctxParts.push(`<span style="color:var(--emerald)">Partner: ${escapeHtml(seatName(seats, st.partner_seat))}</span>`);
  } else if (st.called_partner_label) {
    const raw = String(st.called_partner_label);
    const labeled = /^partner/i.test(raw) ? raw : `Partner ${raw}`;
    const redPartner = /[♥♦]/.test(labeled);
    ctxParts.push(
      `<span>${escapeHtml(labeled).replace(/([♥♦])/g, '<strong style="color:#f47c86">$1</strong>')}${st.you_are_partner ? ' · You!' : ''}</span>`,
    );
  }
  if (ctxParts.length) {
    const bar = document.createElement('div');
    bar.className = 'fch-context-bar';
    bar.innerHTML = ctxParts.join('<span class="muted">·</span>');
    root.append(bar);
  }

  // Center Felt Stage
  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  centerEl.style.gap = '10px';

  if (view.phase === 'cut') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.textAlign = 'center';
    if (myTurn) {
      well.innerHTML = '<h3 style="margin-bottom:10px">Cut the Deck</h3>';
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.justifyContent = 'center';
      for (const [label, cls, payload] of [
        ['Cut Deck', 'btn primary', { action: 'cut', top_half_toward_dealer: true }],
        ['Tap (No Cut)', 'btn subtle', { action: 'decline' }],
      ]) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = cls;
        b.textContent = label;
        b.onclick = () => sendAction(payload);
        row.append(b);
      }
      well.append(row);
    } else {
      well.innerHTML = `<span class="muted">${escapeHtml(seatName(seats, st.cutter || activeSeats[0]))} to cut</span>`;
    }
    centerEl.append(well);
  } else if (view.phase === 'auction') {
    const bidAction = getAllowedAction(view, 'bid');
    const passAction = getAllowedAction(view, 'pass');
    const moonAction = getAllowedAction(view, 'moon');
    const maxBid = rules.max_bid ?? 13;
    const minBid = rules.min_bid ?? 5;

    if (myTurn && (bidAction || passAction)) {
      const well = document.createElement('div');
      well.className = 'fch-panel bid-well';
      // Compact tray — ZERO redundant "High: 5 (Grandpa)" prose (bid chip is on Grandpa's chair!)
      const head = document.createElement('div');
      head.className = 'bid-well-head';
      const standingSub = auc.high_bid != null
        ? `to beat ${auc.high_bid} · max ${maxBid}`
        : `out of ${maxBid}`;
      head.innerHTML = `<div class="bid-well-title"><h3>Bid</h3><span class="muted">${standingSub}</span></div>`;
      well.append(head);

      const grid = document.createElement('div');
      grid.className = 'bid-grid';
      const legalMin = bidAction?.min_amount ?? 99;
      const legalMax = bidAction?.max_amount ?? -1;
      for (let amt = minBid; amt <= maxBid; amt++) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'btn bid-btn';
        b.textContent = String(amt);
        b.disabled = !bidAction || amt < legalMin || amt > legalMax;
        b.onclick = () => sendAction({ action: 'bid', amount: amt });
        grid.append(b);
      }
      well.append(grid);

      if (passAction || moonAction) {
        const bottomRow = document.createElement('div');
        bottomRow.className = 'bid-bottom-actions';
        if (passAction) {
          const pBtn = document.createElement('button');
          pBtn.type = 'button';
          pBtn.className = 'btn bid-pass-btn';
          pBtn.textContent = 'Pass';
          pBtn.onclick = () => sendAction({ action: 'pass' });
          bottomRow.append(pBtn);
        }
        if (moonAction) {
          const mBtn = document.createElement('button');
          mBtn.type = 'button';
          mBtn.className = 'btn bid-moon-btn';
          mBtn.textContent = 'Shoot the Moon';
          mBtn.onclick = () => sendAction({ action: 'moon' });
          bottomRow.append(mBtn);
        }
        well.append(bottomRow);
      }
      centerEl.append(well);
    } else {
      const stub = document.createElement('div');
      stub.className = 'fch-trick-slot';
      stub.append(renderCardEl(null, { back: true, compact: true }));
      const lbl = document.createElement('span');
      lbl.className = 'muted';
      lbl.textContent = `${st.stock_count ?? 0} in kitty`;
      stub.append(lbl);
      centerEl.append(stub);
    }
  } else if (isChooseTrumpPhase) {
    const chooseAction = getAllowedAction(view, 'choose_trump');
    if (myTurn && chooseAction) {
      const well = document.createElement('div');
      well.className = 'fch-panel bid-well';
      well.innerHTML = `<div class="bid-well-head"><h3>Name Trump</h3><span class="fch-callout brass">${auc.high_bid_moon ? 'Moon' : `Bid ${auc.high_bid ?? ''}`}</span></div>`;

      const suitRow = document.createElement('div');
      suitRow.className = 'fch-row';
      suitRow.style.marginBottom = '10px';
      for (const s of ['spades', 'hearts', 'clubs', 'diamonds']) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = chosenSuit === s ? 'btn primary' : 'btn';
        b.style.flex = '1';
        b.textContent = `${SUIT_SYMBOLS[s]} ${SUIT_NAMES[s]}`;
        b.onclick = () => {
          chosenSuit = s;
          rerender();
        };
        suitRow.append(b);
      }
      well.append(suitRow);

      if (chooseAction.call_partner) {
        const pGrid = document.createElement('div');
        pGrid.className = 'fch-row';
        pGrid.style.marginBottom = '10px';
        for (const [key, label] of partnerRankOptions(chosenSuit, pointsMode)) {
          const b = document.createElement('button');
          b.type = 'button';
          b.className = chosenPartnerRank === key ? 'btn primary' : 'btn subtle';
          b.style.padding = '5px 10px';
          b.style.fontSize = '.82rem';
          b.textContent = label;
          b.onclick = () => {
            chosenPartnerRank = key;
            rerender();
          };
          pGrid.append(b);
        }
        well.append(pGrid);
      }

      const confirm = document.createElement('button');
      confirm.type = 'button';
      confirm.className = 'btn primary';
      confirm.style.width = '100%';
      confirm.textContent = `Confirm ${SUIT_SYMBOLS[chosenSuit]} ${SUIT_NAMES[chosenSuit]}`;
      confirm.onclick = () => {
        const payload = { action: 'choose_trump', suit: chosenSuit };
        if (chooseAction.call_partner) payload.call_partner_rank = chosenPartnerRank;
        sendAction(payload);
      };
      well.append(confirm);
      centerEl.append(well);
    } else {
      const wait = document.createElement('span');
      wait.className = 'muted';
      wait.textContent = `${seatName(seats, auc.high_bidder)} is naming trump`;
      centerEl.append(wait);
    }
  } else if (view.phase === 'exchange') {
    const discAction = getAllowedAction(view, 'discard');
    if (myTurn && discAction) {
      const minD = discAction.min_cards ?? 0;
      const maxD = discAction.max_cards ?? handRaw.length;
      const keepTarget = discAction.keep_cards ?? rules.keep_cards ?? 6;
      const remaining = handRaw.length - selectedDiscardIds.size;
      const drawCount = Math.max(0, keepTarget - remaining);

      const well = document.createElement('div');
      well.className = 'fch-panel bid-well';
      well.innerHTML = `
        <div class="bid-well-head">
          <h3>Keep ${remaining} · Discard ${selectedDiscardIds.size}</h3>
          ${drawCount > 0 ? `<span class="muted">Draw ${drawCount} from kitty</span>` : ''}
        </div>
      `;
      const actions = document.createElement('div');
      actions.className = 'fch-row';

      const commit = document.createElement('button');
      commit.type = 'button';
      commit.className = 'btn primary';
      commit.style.flex = '1';
      commit.disabled = selectedDiscardIds.size < minD || selectedDiscardIds.size > maxD;
      commit.textContent = selectedDiscardIds.size === 0
        ? `Keep All ${handRaw.length}`
        : (drawCount === 0 ? `Confirm ${keepTarget}-Card Hand` : `Discard ${selectedDiscardIds.size} & Draw ${drawCount}`);
      commit.onclick = () => {
        sendAction({ action: 'discard', card_ids: [...selectedDiscardIds] });
        selectedDiscardIds.clear();
      };

      actions.append(commit);

      const defaultSet = new Set();
      const prevSet = new Set(selectedDiscardIds);
      prestageOffSuitDiscards(handRaw, st.trump, pointsMode, discAction);
      for (const id of selectedDiscardIds) defaultSet.add(id);
      selectedDiscardIds = prevSet;
      const differs = defaultSet.size !== selectedDiscardIds.size || [...defaultSet].some((id) => !selectedDiscardIds.has(id));
      if (differs) {
        const dropOff = document.createElement('button');
        dropOff.type = 'button';
        dropOff.className = 'btn';
        dropOff.textContent = 'Reset Off-Suit';
        dropOff.onclick = () => {
          prestageOffSuitDiscards(handRaw, st.trump, pointsMode, discAction);
          rerender();
        };
        actions.append(dropOff);
      }

      well.append(actions);
      centerEl.append(well);
    } else {
      const wait = document.createElement('span');
      wait.className = 'muted';
      wait.textContent = 'Waiting for other players to discard';
      centerEl.append(wait);
    }
  } else if (view.phase === 'play') {
    const arena = document.createElement('div');
    arena.className = 'fch-trick-arena';
    if (!trick.length) {
      arena.innerHTML = `<span class="fch-felt-label">Trick ${st.trick_number || 1}</span>`;
    } else {
      for (const play of trick) {
        const slot = document.createElement('div');
        slot.className = 'fch-trick-slot';
        const role = pitchCardRole(play.card, st.trump, pointsMode);
        slot.append(renderCardEl(play.card, {
          compact: true,
          pitchRole: role,
          trumpSuitForAccent: st.trump,
        }));
        const who = document.createElement('span');
        who.className = 'fch-trick-who';
        who.textContent = play.seat === me ? 'You' : seatName(seats, play.seat);
        slot.append(who);
        arena.append(slot);
      }
    }
    centerEl.append(arena);
  } else if (view.phase === 'hand_summary' || view.phase === 'game_over') {
    const ledger = st.last_ledger;
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    if (ledger) {
      well.innerHTML = `
        <div class="bid-well-head">
          <h3>${ledger.bid_made ? 'Bid Made' : 'Set'}</h3>
          <span class="fch-callout brass">${SUIT_SYMBOLS[ledger.trump] || ''} ${ledger.bid_moon ? 'Moon' : `Bid ${ledger.bid_amount}`} · ${escapeHtml(seatName(seats, ledger.high_bidder))}</span>
        </div>
        <div class="muted" style="margin-bottom:8px">Bidding side ${ledger.bidding_team_points} · Defending ${ledger.defending_team_points}</div>
      `;
      const tbl = document.createElement('table');
      tbl.className = 'ledger-table';
      tbl.innerHTML = '<thead><tr><th>Seat</th><th class="num">Hand</th><th class="num">Total</th></tr></thead><tbody></tbody>';
      const tbody = tbl.querySelector('tbody');
      for (const sid of st.seats || seats.map((s) => s.id)) {
        const delta = ledger.score_deltas?.[sid] ?? 0;
        const tot = ledger.cumulative_scores?.[sid] ?? scores[sid] ?? 0;
        const tr = document.createElement('tr');
        if (sid === me) tr.className = 'is-me';
        tr.innerHTML = `
          <td>${escapeHtml(seatName(seats, sid))}</td>
          <td class="num ${delta >= 0 ? 'pos' : 'neg'}">${delta >= 0 ? `+${delta}` : delta}</td>
          <td class="num">${tot}</td>
        `;
        tbody.append(tr);
      }
      well.append(tbl);
    }
    if (getAllowedAction(view, 'next_hand')) {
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

  const phaseTurnLabel = {
    cut: 'CUT',
    auction: 'BIDDING',
    choose_trump: 'TRUMP',
    choose_trump_and_partner: 'TRUMP',
    exchange: 'DISCARD',
    play: 'PLAYING',
  }[view.phase] || 'TURN';

  const myTurnLabel = {
    cut: 'YOUR CUT',
    auction: 'YOUR BID',
    choose_trump: 'NAME TRUMP',
    choose_trump_and_partner: 'NAME TRUMP',
    exchange: 'DISCARD',
    play: 'YOUR TURN',
  }[view.phase] || 'YOUR TURN';

  const table = renderParlorTable({
    seats,
    orderedSeatIds: st.seats || seats.map((s) => s.id),
    mySeatId: me,
    onlineSeatIds,
    video,
    centerEl,
    seatProps: (seat) => {
      // During simultaneous exchange, NEVER light all 5 opponent chairs in amber!
      const isTurn = view.phase !== 'exchange' && activeSeats.includes(seat.id);
      let calloutText = '';
      let calloutKind = 'brass';
      if (view.phase === 'auction') {
        const b = lastBidBySeat.get(seat.id);
        if (b) { calloutText = b.text; calloutKind = b.kind; }
      } else if (view.phase !== 'play' && auc.high_bidder === seat.id) {
        calloutText = auc.high_bid_moon ? 'Moon' : `Bid ${auc.high_bid}`;
        calloutKind = 'brass';
      } else if (st.partner_revealed && st.partner_seat === seat.id) {
        calloutText = 'Partner';
        calloutKind = 'partner';
      } else if (view.phase === 'exchange' && exchangeDone[seat.id]) {
        calloutText = 'Ready';
        calloutKind = 'subtle';
      } else if (view.phase === 'play' && (st.tricks_won?.[seat.id] || 0) > 0) {
        const t = st.tricks_won[seat.id];
        calloutText = `${t} ${t === 1 ? 'trick' : 'tricks'}`;
        calloutKind = 'subtle';
      }
      return {
        isTurn,
        turnLabel: phaseTurnLabel,
        isDealer: st.dealer === seat.id,
        statText: `${scores[seat.id] ?? 0} pts`,
        cardCount: view.phase === 'cut' ? null : (handCounts[seat.id] ?? 0),
        calloutText,
        calloutKind,
      };
    },
  });
  root.append(table);

  // Bottom Player Dock: Symmetric 4:3 Self-Chair + Tight Central Jumbo Fan / 2-Tier Exchange
  let fanEl = null;
  let utilityEl = null;
  let previewBarEl = null;

  if (view.phase === 'auction') {
    const bar = document.createElement('div');
    bar.className = 'pitch-preview-bar above-fan';
    bar.innerHTML = '<small>Sort as</small>';
    const row = document.createElement('div');
    row.className = 'pitch-preview-suits';
    for (const s of ['spades', 'hearts', 'clubs', 'diamonds']) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'pitch-suit-dot' + ((s === 'hearts' || s === 'diamonds') ? ' red' : '') + (previewTrumpSuit === s ? ' active' : '');
      b.textContent = SUIT_SYMBOLS[s];
      b.title = `Preview ${SUIT_NAMES[s]} as trump`;
      b.onclick = () => {
        previewTrumpSuit = previewTrumpSuit === s ? null : s;
        rerender();
      };
      row.append(b);
    }
    bar.append(row);
    previewBarEl = bar;
  }

  const discAction = getAllowedAction(view, 'discard');
  if (view.phase === 'exchange' && myTurn && discAction) {
    const discardableSet = new Set(discAction.discardable_card_ids || handRaw.map((c) => c.id));
    const mandatorySet = new Set(handRaw.map((c) => c.id).filter((id) => !discardableSet.has(id)));
    const maxD = discAction.max_cards ?? discardableSet.size;
    const part = pitchExchangePartition(handRaw, { trumpSuit: st.trump, pointsMode });

    const toggleDisc = (card) => {
      if (!discardableSet.has(card.id)) return;
      if (selectedDiscardIds.has(card.id)) selectedDiscardIds.delete(card.id);
      else if (selectedDiscardIds.size < maxD) selectedDiscardIds.add(card.id);
      rerender();
    };

    const twoTier = document.createElement('div');
    twoTier.className = 'pitch-two-tier';
    if (part.trumpKeepers.length) {
      const lbl = document.createElement('span');
      lbl.className = 'pitch-tier-label';
      lbl.textContent = `Trump (${part.trumpKeepers.length})`;
      twoTier.append(lbl);
      twoTier.append(renderHeldFan(part.trumpKeepers, {
        prefs,
        trumpSuitForAccent: st.trump,
        playableIds: discardableSet,
        markedDiscardIds: selectedDiscardIds,
        mandatoryKeeperIds: mandatorySet,
        compactTier: true,
        onCardClick: toggleDisc,
      }));
    }
    if (part.offSuitPool.length) {
      twoTier.append(renderHeldFan(part.offSuitPool, {
        prefs,
        trumpSuitForAccent: st.trump,
        playableIds: discardableSet,
        markedDiscardIds: selectedDiscardIds,
        compactTier: true,
        onCardClick: toggleDisc,
      }));
    }
    fanEl = twoTier;
  } else if (orderedHand.length) {
    const playAction = getAllowedAction(view, 'play_card');
    const playableSet = new Set(playAction?.playable_card_ids || []);
    const renderedFan = renderHeldFan(orderedHand, {
      prefs,
      trumpSuitForAccent: activeSortTrump,
      playableIds: view.phase === 'play' ? playableSet : null,
      selectedIds: inspectedCardId ? new Set([inspectedCardId]) : null,
      dimNonPlayable: view.phase === 'play' && myTurn,
      onCardClick: (card) => {
        if (view.phase === 'play' && playableSet.has(card.id)) {
          inspectedCardId = null;
          sendAction({ action: 'play_card', card_id: card.id });
        } else {
          inspectedCardId = inspectedCardId === card.id ? null : card.id;
          rerender();
        }
      },
    });
    if (previewBarEl) {
      const stack = document.createElement('div');
      stack.className = 'pitch-fan-with-preview';
      stack.append(previewBarEl, renderedFan);
      fanEl = stack;
    } else {
      fanEl = renderedFan;
    }
  }

  let selfCalloutText = '';
  let selfCalloutKind = 'brass';
  if (view.phase === 'auction') {
    const b = lastBidBySeat.get(me);
    if (b) { selfCalloutText = b.text; selfCalloutKind = b.kind; }
  } else if (view.phase !== 'exchange' && auc.high_bidder === me) {
    selfCalloutText = auc.high_bid_moon ? 'Moon' : `Bid ${auc.high_bid}`;
  } else if (st.you_are_partner) {
    selfCalloutText = 'Partner';
    selfCalloutKind = 'partner';
  }

  root.append(renderPlayerDock({
    mySeatId: me,
    myName: seatName(seats, me),
    video,
    isTurn: myTurn,
    turnLabel: myTurnLabel,
    isDealer: st.dealer === me,
    statText: `${scores[me] ?? 0} pts`,
    calloutText: selfCalloutText,
    calloutKind: selfCalloutKind,
    fanEl,
    utilityEl,
    prefs,
  }));
}
