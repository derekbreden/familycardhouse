import {
  SUIT_SYMBOLS,
  SUIT_NAMES,
  cardParts,
  sameColorSuit,
  orderPitchHand,
  pitchExchangePartition,
  pitchCardRole,
  pitchTrumpStrength,
  pitchPointValue,
  renderCardEl,
  renderHeldFan,
  renderParlorTable,
  renderPlayerDock,
  seatName,
  escapeHtml,
} from './common.js';

let selectedDiscardIds = new Set();
let previewTrumpSuit = null;
let chosenSuit = null;
let partnerStepActive = false;
let chosenPartnerRank = null;
let inspectedCardId = null;
let lastHandVersionKey = '';

function getAllowedAction(view, name) {
  const allowed = view.legal_actions?.allowed;
  if (!Array.isArray(allowed)) return null;
  return allowed.find((a) => a.action === name) || null;
}

function partnerCardOptions(suit, hand, pointsMode = 'thirteen') {
  const offSuit = sameColorSuit(suit);
  const hasStd = (s, r) => hand.some((c) => {
    const p = cardParts(c);
    return !p.isJoker && p.suitKey === s && p.rankKey === r;
  });
  const hasJoker = (hi) => hand.some((c) => {
    const p = cardParts(c);
    return p.isJoker && p.isHighJoker === hi;
  });
  const std = (key, label, rankKey, cardSuit = suit) => ({
    key,
    label: `${label}${SUIT_SYMBOLS[cardSuit] || ''}`,
    red: cardSuit === 'hearts' || cardSuit === 'diamonds',
    held: hasStd(cardSuit, rankKey),
  });
  const opts = [
    std('ace', 'A', 'ace'),
    std('king', 'K', 'king'),
    std('queen', 'Q', 'queen'),
    std('jack', 'J', 'jack'),
  ];
  if (pointsMode !== 'three') {
    opts.push(std('off_jack', 'J', 'jack', offSuit));
    opts.push({ key: 'high_joker', label: 'HI ★', red: false, held: hasJoker(true) });
    opts.push({ key: 'low_joker', label: 'LO ☆', red: false, held: hasJoker(false) });
  }
  opts.push(
    std('ten', '10', 'ten'),
    std('nine', '9', 'nine'),
    std('eight', '8', 'eight'),
    std('seven', '7', 'seven'),
    std('six', '6', 'six'),
    std('five', '5', 'five'),
    std('four', '4', 'four'),
    std('three', '3', 'three'),
  );
  if (pointsMode === 'thirteen') {
    opts.push(std('off_three', '3', 'three', offSuit));
  }
  opts.push(std('two', '2', 'two'));
  return opts;
}

function prestageOffSuitDiscards(hand, trumpSuit, pointsMode, discardAction) {
  selectedDiscardIds.clear();
  if (!discardAction) return;
  const discardable = new Set(discardAction.discardable_card_ids || hand.map((c) => c.id));
  const mandatory = new Set(discardAction.mandatory_discard_card_ids || []);
  const minDiscard = discardAction.min_cards ?? 0;
  const maxDiscard = discardAction.max_cards ?? discardable.size;

  for (const c of hand) {
    if (discardable.has(c.id) && mandatory.has(c.id)) {
      selectedDiscardIds.add(c.id);
    }
  }

  const offSuits = hand
    .filter((c) => discardable.has(c.id) && !selectedDiscardIds.has(c.id) && !pitchCardRole(c, trumpSuit, pointsMode).isTrump)
    .sort((a, b) => (a.id || 0) - (b.id || 0));

  const target = Math.max(minDiscard, Math.min(maxDiscard, selectedDiscardIds.size + offSuits.length));
  for (const c of offSuits) {
    if (selectedDiscardIds.size >= target) break;
    selectedDiscardIds.add(c.id);
  }
  if (selectedDiscardIds.size < minDiscard) {
    const rest = hand
      .filter((c) => discardable.has(c.id) && !selectedDiscardIds.has(c.id))
      .sort((a, b) => {
        const pa = pitchPointValue(a, trumpSuit, pointsMode);
        const pb = pitchPointValue(b, trumpSuit, pointsMode);
        if (pa !== pb) return pa - pb;
        return (pitchTrumpStrength(a, trumpSuit, pointsMode) || 0) - (pitchTrumpStrength(b, trumpSuit, pointsMode) || 0);
      });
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
    if (view.phase === 'choose_trump' || view.phase === 'choose_trump_and_partner') {
      chosenSuit = previewTrumpSuit;
      partnerStepActive = false;
      chosenPartnerRank = null;
    }
    if (view.phase === 'exchange') {
      prestageOffSuitDiscards(handRaw, st.trump, pointsMode, getAllowedAction(view, 'discard'));
    } else {
      selectedDiscardIds.clear();
      if (view.phase === 'play' || view.phase === 'cut') {
        previewTrumpSuit = null;
        chosenSuit = null;
        partnerStepActive = false;
        chosenPartnerRank = null;
      }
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

      if (partnerStepActive && chooseAction.call_partner && chosenSuit) {
        const opts = partnerCardOptions(chosenSuit, handRaw, pointsMode);
        const head = document.createElement('div');
        head.className = 'bid-well-head';
        const backBtn = document.createElement('button');
        backBtn.type = 'button';
        backBtn.className = 'btn subtle';
        backBtn.style.padding = '4px 10px';
        backBtn.style.fontSize = '.82rem';
        backBtn.textContent = `← ${SUIT_SYMBOLS[chosenSuit]} ${SUIT_NAMES[chosenSuit]}`;
        backBtn.onclick = () => {
          partnerStepActive = false;
          chosenPartnerRank = null;
          rerender();
        };
        const title = document.createElement('h3');
        title.textContent = 'Call Partner';
        const bidBadge = document.createElement('span');
        bidBadge.className = 'fch-callout brass';
        bidBadge.textContent = auc.high_bid_moon ? 'Moon' : `Bid ${auc.high_bid ?? ''}`;
        head.append(backBtn, title, bidBadge);
        well.append(head);

        const pGrid = document.createElement('div');
        pGrid.style.display = 'grid';
        pGrid.style.gridTemplateColumns = 'repeat(6, minmax(0, 1fr))';
        pGrid.style.gap = '6px';
        pGrid.style.marginBottom = '10px';
        for (const opt of opts) {
          const b = document.createElement('button');
          b.type = 'button';
          b.className = chosenPartnerRank === opt.key ? 'btn primary' : 'btn subtle';
          b.style.padding = '6px 4px';
          b.style.fontSize = '.84rem';
          b.style.fontWeight = '700';
          if (opt.red && chosenPartnerRank !== opt.key && !opt.held) {
            b.style.color = '#f47c86';
          }
          if (opt.held) {
            b.disabled = true;
            b.style.opacity = '0.32';
            b.title = `${opt.label} is already in your hand`;
          }
          b.textContent = opt.label;
          b.onclick = () => {
            if (opt.held) return;
            chosenPartnerRank = opt.key;
            rerender();
          };
          pGrid.append(b);
        }
        well.append(pGrid);

        const footer = document.createElement('div');
        footer.className = 'fch-row';
        const aloneBtn = document.createElement('button');
        aloneBtn.type = 'button';
        aloneBtn.className = chosenPartnerRank === 'alone' ? 'btn primary' : 'btn';
        aloneBtn.textContent = 'Play Alone';
        aloneBtn.onclick = () => {
          chosenPartnerRank = 'alone';
          rerender();
        };
        const pickedOpt = opts.find((o) => o.key === chosenPartnerRank);
        const confirm = document.createElement('button');
        confirm.type = 'button';
        confirm.className = 'btn primary';
        confirm.style.flex = '1';
        confirm.disabled = !chosenPartnerRank;
        confirm.textContent = chosenPartnerRank === 'alone'
          ? `${SUIT_SYMBOLS[chosenSuit]} ${SUIT_NAMES[chosenSuit]} · Play Alone`
          : (pickedOpt
            ? `${SUIT_SYMBOLS[chosenSuit]} ${SUIT_NAMES[chosenSuit]} · Call ${pickedOpt.label}`
            : 'Pick a Card or Play Alone');
        confirm.onclick = () => {
          if (!chosenPartnerRank) return;
          sendAction({ action: 'choose_trump', suit: chosenSuit, call_partner_rank: chosenPartnerRank });
        };
        footer.append(aloneBtn, confirm);
        well.append(footer);
      } else {
        well.innerHTML = `<div class="bid-well-head"><h3>Name Trump</h3><span class="fch-callout brass">${auc.high_bid_moon ? 'Moon' : `Bid ${auc.high_bid ?? ''}`}</span></div>`;
        const suitRow = document.createElement('div');
        suitRow.className = 'fch-row';
        suitRow.style.marginBottom = '10px';
        for (const s of ['clubs', 'diamonds', 'hearts', 'spades']) {
          const b = document.createElement('button');
          b.type = 'button';
          b.className = chosenSuit === s ? 'btn primary' : 'btn';
          b.style.flex = '1';
          b.style.whiteSpace = 'nowrap';
          b.style.padding = '8px 6px';
          if ((s === 'hearts' || s === 'diamonds') && chosenSuit !== s) b.style.color = '#f47c86';
          b.textContent = `${SUIT_SYMBOLS[s]} ${SUIT_NAMES[s]}`;
          b.onclick = () => {
            chosenSuit = s;
            chosenPartnerRank = null;
            rerender();
          };
          suitRow.append(b);
        }
        well.append(suitRow);

        const nextBtn = document.createElement('button');
        nextBtn.type = 'button';
        nextBtn.className = 'btn primary';
        nextBtn.style.width = '100%';
        nextBtn.disabled = !chosenSuit;
        if (!chosenSuit) {
          nextBtn.textContent = 'Choose a Trump Suit';
        } else if (chooseAction.call_partner) {
          nextBtn.textContent = `Next: Call Partner (${SUIT_SYMBOLS[chosenSuit]} ${SUIT_NAMES[chosenSuit]})`;
        } else {
          nextBtn.textContent = `Confirm ${SUIT_SYMBOLS[chosenSuit]} ${SUIT_NAMES[chosenSuit]}`;
        }
        nextBtn.onclick = () => {
          if (!chosenSuit) return;
          if (chooseAction.call_partner) {
            chosenPartnerRank = null;
            partnerStepActive = true;
            rerender();
          } else {
            sendAction({ action: 'choose_trump', suit: chosenSuit });
          }
        };
        well.append(nextBtn);
      }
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
      const stockAvail = discAction.stock_available ?? st.stock_count ?? 0;
      const drawCount = Math.min(stockAvail, Math.max(0, (rules.keep_cards ?? 6) - remaining));
      const effectiveTrumpOnly = (rules.trump_only ?? true) && pointsMode !== 'three';
      const kittyAloneNote = st.going_alone
        && auc.high_bidder === me
        && st.called_partner_label
        && String(st.called_partner_label).toLowerCase() !== 'going alone'
        ? `${escapeHtml(st.called_partner_label)} was in the kitty — playing alone`
        : '';

      const well = document.createElement('div');
      well.className = 'fch-panel bid-well';
      well.innerHTML = `
        <div class="bid-well-head">
          <h3>Keep ${remaining} · Discard ${selectedDiscardIds.size}</h3>
          ${kittyAloneNote ? `<span style="color:var(--brass,#f4b942);font-size:.82rem;font-weight:600">${kittyAloneNote}</span>` : (drawCount > 0 ? `<span class="muted">Draw ${drawCount} from kitty</span>` : '')}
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
        : (drawCount > 0
          ? `Discard ${selectedDiscardIds.size} & Draw ${drawCount}`
          : (remaining === 0
            ? 'Discard All (No Trump)'
            : (effectiveTrumpOnly && remaining < (rules.keep_cards ?? 6)
              ? `Confirm ${remaining} ${remaining === 1 ? 'Trump' : 'Trumps'}`
              : `Confirm ${keepTarget}-Card Hand`)));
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
      const cnt = handCounts[seat.id] ?? 0;
      const isOut = view.phase === 'play' && cnt === 0;
      return {
        isTurn,
        turnLabel: phaseTurnLabel,
        isDealer: st.dealer === seat.id,
        statText: isOut ? `${scores[seat.id] ?? 0} pts · Out` : `${scores[seat.id] ?? 0} pts`,
        cardCount: view.phase === 'cut' ? null : cnt,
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
    const mandatoryDiscardSet = new Set(discAction.mandatory_discard_card_ids || []);
    const mandatorySet = new Set(handRaw.map((c) => c.id).filter((id) => !discardableSet.has(id)));
    const maxD = discAction.max_cards ?? discardableSet.size;
    const part = pitchExchangePartition(handRaw, { trumpSuit: st.trump, pointsMode });

    const toggleDisc = (card) => {
      if (!discardableSet.has(card.id)) return;
      if (selectedDiscardIds.has(card.id)) {
        if (mandatoryDiscardSet.has(card.id)) return;
        selectedDiscardIds.delete(card.id);
      } else if (selectedDiscardIds.size < maxD) {
        selectedDiscardIds.add(card.id);
      }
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
    statText: (view.phase === 'play' && handRaw.length === 0) ? `${scores[me] ?? 0} pts · Out` : `${scores[me] ?? 0} pts`,
    calloutText: selfCalloutText,
    calloutKind: selfCalloutKind,
    fanEl,
    utilityEl,
    prefs,
  }));
}
