import {
  SUIT_SYMBOLS,
  SUIT_NAMES,
  cardParts,
  sameColorSuit,
  isPitchTrumpCard,
  sortHandCards,
  renderCardEl,
  renderParlorTable,
  renderSelfSeatRow,
  seatName,
  escapeHtml,
} from './common.js';

let selectedDiscardIds = new Set();
let chosenSuit = 'hearts';
let chosenPartnerRank = 'ace';
let lastHandVersionKey = '';

function getAllowedAction(view, name) {
  const allowed = view.legal_actions?.allowed;
  if (!Array.isArray(allowed)) return null;
  return allowed.find((a) => a.action === name) || null;
}

function partnerRankOptions(suit) {
  const sym = SUIT_SYMBOLS[suit] || '';
  const offSuit = sameColorSuit(suit);
  const offSym = SUIT_SYMBOLS[offSuit] || '';
  return [
    ['ace', `Ace of ${SUIT_NAMES[suit]} (A${sym})`],
    ['king', `King of ${SUIT_NAMES[suit]} (K${sym})`],
    ['queen', `Queen of ${SUIT_NAMES[suit]} (Q${sym})`],
    ['jack', `Jack of ${SUIT_NAMES[suit]} (J${sym})`],
    ['off_jack', `Off-Jack (J${offSym})`],
    ['ten', `Ten of ${SUIT_NAMES[suit]} (10${sym})`],
    ['three', `Three of ${SUIT_NAMES[suit]} (3${sym})`],
    ['alone', 'Go Alone (no partner)'],
  ];
}

function isPointTrumpCard(card, trumpSuit) {
  if (!trumpSuit) return false;
  const p = cardParts(card);
  if (p.isJoker) return true;
  if (p.suitKey === sameColorSuit(trumpSuit) && (p.rankKey === 'jack' || p.rankKey === 'three')) return true;
  if (p.suitKey === trumpSuit) {
    return ['ace', 'jack', 'ten', 'three', 'two'].includes(p.rankKey);
  }
  return false;
}

function pickWeakestCardIds(hand, trumpSuit, count) {
  const rankWeight = {
    two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8,
    nine: 9, ten: 10, jack: 11, queen: 12, king: 13, ace: 14,
  };
  const scored = hand.map((card) => {
    const p = cardParts(card);
    const pointTrump = isPointTrumpCard(card, trumpSuit);
    const offThree = p.suitKey === sameColorSuit(trumpSuit) && p.rankKey === 'three';
    const trump = isPitchTrumpCard(card, trumpSuit) || offThree;
    const base = p.isJoker ? 20 : (rankWeight[p.rankKey] || 5);
    const tier = pointTrump ? 200 : (trump ? 100 : 0);
    return { id: card.id, weight: tier + base };
  });
  scored.sort((a, b) => a.weight - b.weight);
  return scored.slice(0, count).map((s) => s.id);
}

export function renderPitch(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const myTurn = activeSeats.includes(me);
  const handRaw = st.your_hand || st.hand || [];
  const hand = sortHandCards(handRaw, { trumpSuit: st.trump, mode: prefs?.card_sort || 'trump_first' });
  const trick = st.current_trick || st.trick || [];
  const auc = st.auction || {};
  const scores = view.scores || {};
  const handCounts = st.hand_counts || {};
  const exchangeDone = st.exchange_done || {};
  const rules = st.rules || {};

  // Reset local selection when hand changes or leaving exchange
  const handKey = `${st.hand_number || 0}:${view.phase}`;
  if (handKey !== lastHandVersionKey) {
    lastHandVersionKey = handKey;
    selectedDiscardIds.clear();
  }
  const handIds = new Set(hand.map((c) => c.id));
  for (const id of [...selectedDiscardIds]) {
    if (!handIds.has(id)) selectedDiscardIds.delete(id);
  }

  // Last auction entry per seat for crisp chair callouts
  const lastBidBySeat = new Map();
  for (const entry of auc.history || []) {
    const sid = entry.seat || entry.seat_id;
    if (!sid) continue;
    const b = entry.bid && typeof entry.bid === 'object' ? entry.bid : entry;
    const kind = String(b.kind || '').toLowerCase();
    if (kind === 'moon' || entry.moon) {
      lastBidBySeat.set(sid, { text: 'Moon', kind: 'alert' });
    } else if (kind === 'pass' || entry.pass || (b.amount == null && typeof entry.bid !== 'number')) {
      lastBidBySeat.set(sid, { text: 'Passed', kind: 'subtle' });
    } else {
      const amt = b.amount ?? entry.bid;
      lastBidBySeat.set(sid, { text: `Bid ${amt}`, kind: 'brass' });
    }
  }

  root.replaceChildren();

  // Context strip (compact single-line facts: trump, contract, called partner)
  const contextParts = [];
  if (st.trump) {
    const sym = SUIT_SYMBOLS[st.trump] || st.trump;
    const isRed = st.trump === 'hearts' || st.trump === 'diamonds';
    contextParts.push(`<strong style="color:${isRed ? '#f58c84' : 'var(--brass)'}">${sym} ${SUIT_NAMES[st.trump] || st.trump} Trump</strong>`);
  }
  if (auc.high_bidder) {
    const bidLabel = auc.high_bid_moon ? 'Moon' : `Bid ${auc.high_bid}`;
    contextParts.push(`<span>${bidLabel} (${escapeHtml(seatName(seats, auc.high_bidder))})</span>`);
  }
  if (st.going_alone) {
    contextParts.push('<span class="brass">Going alone</span>');
  } else if (st.partner_revealed && st.partner_seat) {
    contextParts.push(`<span style="color:var(--emerald)">Partner: ${escapeHtml(seatName(seats, st.partner_seat))}</span>`);
  } else if (st.called_partner_label) {
    contextParts.push(`<span>Called: ${escapeHtml(st.called_partner_label)}${st.you_are_partner ? ' · You!' : ''}</span>`);
  }
  if (rules.target_score) {
    contextParts.push(`<span class="muted">Play to ${rules.target_score}</span>`);
  }

  if (contextParts.length) {
    const bar = document.createElement('div');
    bar.className = 'fch-context-bar';
    bar.innerHTML = contextParts.join('<span class="muted">·</span>');
    root.append(bar);
  }

  // Center arena content by phase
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
      well.innerHTML = `<h3 style="margin-bottom:10px">Cut the Deck</h3>`;
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.justifyContent = 'center';
      for (const [label, cls, payload] of [
        ['Cut Toward Dealer', 'btn primary', { action: 'cut', top_half_toward_dealer: true }],
        ['Keep Top Half', 'btn', { action: 'cut', top_half_toward_dealer: false }],
        ['Decline Cut', 'btn subtle', { action: 'decline' }],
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
      const who = seatName(seats, st.cutter || activeSeats[0]);
      well.innerHTML = `<h3>Waiting for ${escapeHtml(who)} to cut</h3>`;
    }
    centerEl.append(well);
  } else if (view.phase === 'auction') {
    if (myTurn) {
      const well = document.createElement('div');
      well.className = 'fch-panel bid-well';
      const highText = auc.high_bidder
        ? `High: ${auc.high_bid_moon ? 'Moon' : auc.high_bid} (${seatName(seats, auc.high_bidder)})`
        : `Min bid: ${rules.min_bid || 5}`;
      well.innerHTML = `
        <div class="bid-well-head">
          <h3>Your Bid</h3>
          <span class="muted">${escapeHtml(highText)}</span>
        </div>
      `;

      const bidAllowed = getAllowedAction(view, 'bid');
      const minBid = bidAllowed?.min_amount ?? Math.max(rules.min_bid || 5, (auc.high_bid || 0) + 1);
      const maxBid = bidAllowed?.max_amount ?? (rules.max_bid || 13);
      const canPass = Boolean(getAllowedAction(view, 'pass')) || !view.legal_actions?.allowed;
      const canMoon = Boolean(getAllowedAction(view, 'moon')) || (rules.allow_moon !== false && !auc.high_bid_moon);

      if (!auc.high_bid_moon && minBid <= maxBid) {
        const grid = document.createElement('div');
        grid.className = 'bid-grid';
        for (let amt = minBid; amt <= maxBid; amt++) {
          const b = document.createElement('button');
          b.type = 'button';
          b.className = 'btn bid-btn';
          b.textContent = String(amt);
          b.onclick = () => sendAction({ action: 'bid', amount: amt });
          grid.append(b);
        }
        well.append(grid);
      }

      const actionsRow = document.createElement('div');
      actionsRow.className = 'bid-actions-row' + (canPass && canMoon ? '' : ' single');
      if (canPass) {
        const passBtn = document.createElement('button');
        passBtn.type = 'button';
        passBtn.className = 'btn subtle';
        passBtn.textContent = 'Pass';
        passBtn.onclick = () => sendAction({ action: 'pass' });
        actionsRow.append(passBtn);
      }
      if (canMoon) {
        const moonBtn = document.createElement('button');
        moonBtn.type = 'button';
        moonBtn.className = 'btn accent';
        moonBtn.textContent = 'Shoot the Moon';
        moonBtn.onclick = () => sendAction({ action: 'moon' });
        actionsRow.append(moonBtn);
      }
      well.append(actionsRow);
      centerEl.append(well);
    } else {
      const wait = document.createElement('div');
      wait.className = 'fch-panel';
      wait.style.textAlign = 'center';
      const turnWho = seatName(seats, activeSeats[0] || auc.turn);
      const highLine = auc.high_bidder
        ? `Current high bid: ${auc.high_bid_moon ? 'Moon' : auc.high_bid} by ${seatName(seats, auc.high_bidder)}`
        : 'Opening bid';
      wait.innerHTML = `<strong style="color:var(--brass)">${escapeHtml(turnWho)} to bid</strong><div class="muted" style="margin-top:4px">${escapeHtml(highLine)}</div>`;
      centerEl.append(wait);
    }
  } else if (view.phase === 'choose_trump_and_partner' || view.phase === 'choose_trump') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    if (myTurn) {
      well.innerHTML = `<div class="bid-well-head"><h3>Name Trump</h3><span class="muted">You won the bid (${auc.high_bid_moon ? 'Moon' : auc.high_bid})</span></div>`;

      const suitGrid = document.createElement('div');
      suitGrid.className = 'fch-row';
      suitGrid.style.justifyContent = 'center';
      suitGrid.style.marginBottom = '10px';
      for (const suit of ['hearts', 'diamonds', 'clubs', 'spades']) {
        const b = document.createElement('button');
        b.type = 'button';
        const isSel = chosenSuit === suit;
        b.className = isSel ? 'btn primary' : 'btn';
        const isRed = suit === 'hearts' || suit === 'diamonds';
        b.innerHTML = `<span style="color:${isSel ? 'var(--brass-ink)' : (isRed ? '#f58c84' : 'var(--text)')}">${SUIT_SYMBOLS[suit]}</span> ${SUIT_NAMES[suit]}`;
        b.onclick = () => {
          chosenSuit = suit;
          rerender();
        };
        suitGrid.append(b);
      }
      well.append(suitGrid);

      const useCallPartner = Boolean(rules.call_partner) && (st.seats?.length || seats.length) >= 5;
      if (useCallPartner) {
        const selWrap = document.createElement('div');
        selWrap.className = 'row';
        selWrap.style.marginBottom = '10px';
        selWrap.innerHTML = `<label class="muted" style="font-weight:600">Call Partner:</label>`;
        const sel = document.createElement('select');
        sel.className = 'pill-select';
        sel.style.flex = '1';
        for (const [val, label] of partnerRankOptions(chosenSuit)) {
          const opt = document.createElement('option');
          opt.value = val;
          opt.textContent = label;
          if (chosenPartnerRank === val) opt.selected = true;
          sel.append(opt);
        }
        sel.onchange = () => {
          chosenPartnerRank = sel.value;
          rerender();
        };
        selWrap.append(sel);
        well.append(selWrap);
      }

      const confirm = document.createElement('button');
      confirm.type = 'button';
      confirm.className = 'btn primary';
      confirm.style.width = '100%';
      const partnerDesc = !useCallPartner
        ? ''
        : chosenPartnerRank === 'alone'
          ? ' · Going Alone'
          : ` · Call ${partnerRankOptions(chosenSuit).find(([k]) => k === chosenPartnerRank)?.[1] || ''}`;
      confirm.textContent = `Confirm ${SUIT_SYMBOLS[chosenSuit]} ${SUIT_NAMES[chosenSuit]}${partnerDesc}`;
      confirm.onclick = () => sendAction({
        action: 'choose_trump',
        suit: chosenSuit,
        call_partner_rank: !useCallPartner || chosenPartnerRank === 'alone' ? null : chosenPartnerRank,
      });
      well.append(confirm);
    } else {
      const who = seatName(seats, auc.high_bidder || activeSeats[0]);
      well.style.textAlign = 'center';
      well.innerHTML = `<strong style="color:var(--brass)">${escapeHtml(who)} is naming trump…</strong>`;
    }
    centerEl.append(well);
  } else if (view.phase === 'exchange') {
    const keep = rules.keep_cards || 6;
    const needDiscard = Math.max(0, hand.length - keep);
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    if (myTurn) {
      const countOk = selectedDiscardIds.size === needDiscard;
      well.innerHTML = `
        <div class="bid-well-head">
          <h3>Discard to ${keep} Cards</h3>
          <span class="muted">${selectedDiscardIds.size} / ${needDiscard} marked to drop</span>
        </div>
      `;
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.justifyContent = 'space-between';

      const autoBtn = document.createElement('button');
      autoBtn.type = 'button';
      autoBtn.className = 'btn subtle';
      autoBtn.textContent = 'Pick Weakest';
      autoBtn.onclick = () => {
        selectedDiscardIds = new Set(pickWeakestCardIds(hand, st.trump, needDiscard));
        rerender();
      };

      const confirmBtn = document.createElement('button');
      confirmBtn.type = 'button';
      confirmBtn.className = 'btn primary';
      confirmBtn.disabled = !countOk;
      confirmBtn.textContent = needDiscard === 0 ? 'Keep All 6 Cards' : `Discard ${selectedDiscardIds.size} Card${selectedDiscardIds.size === 1 ? '' : 's'}`;
      confirmBtn.onclick = () => {
        sendAction({ action: 'discard', card_ids: [...selectedDiscardIds] });
        selectedDiscardIds.clear();
      };

      row.append(autoBtn, confirmBtn);
      well.append(row);
    } else {
      well.style.textAlign = 'center';
      well.innerHTML = `<strong style="color:var(--emerald)">Your 6 cards are set</strong><div class="muted" style="margin-top:4px">Waiting for the rest of the table…</div>`;
    }
    centerEl.append(well);
  } else if (view.phase === 'hand_summary') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    const ledger = st.last_ledger?.awards || st.last_ledger || [];
    well.innerHTML = `
      <div class="bid-well-head">
        <h3>${view.finished ? 'Match Complete' : `Hand ${st.hand_number || ''} Summary`}</h3>
        <span class="muted">${escapeHtml(st.last_ledger?.made_bid === false ? 'Set!' : 'Made bid')}</span>
      </div>
    `;
    if (Array.isArray(ledger) && ledger.length) {
      const tbl = document.createElement('table');
      tbl.className = 'ledger-table';
      tbl.innerHTML = `<thead><tr><th>Point</th><th>Won By</th><th class="num">Pts</th></tr></thead><tbody></tbody>`;
      const tbody = tbl.querySelector('tbody');
      for (const item of ledger) {
        const tr = document.createElement('tr');
        if (typeof item === 'string') {
          tr.innerHTML = `<td colspan="3">${escapeHtml(item)}</td>`;
        } else {
          const winnerId = item.winner || item.seat || '';
          if (winnerId === me) tr.className = 'is-me';
          tr.innerHTML = `<td>${escapeHtml(item.point || item.label || '')}</td><td>${escapeHtml(seatName(seats, winnerId) || '—')}</td><td class="num pos">+${item.value ?? item.points ?? 1}</td>`;
        }
        tbody.append(tr);
      }
      well.append(tbl);
    }
    if (!view.finished) {
      const nextBtn = document.createElement('button');
      nextBtn.type = 'button';
      nextBtn.className = 'btn primary';
      nextBtn.style.marginTop = '12px';
      nextBtn.style.width = '100%';
      nextBtn.textContent = 'Deal Next Hand';
      nextBtn.onclick = () => sendAction({ action: 'next_hand' });
      well.append(nextBtn);
    }
    centerEl.append(well);
  } else {
    // Play phase spatial trick arena
    const arena = document.createElement('div');
    arena.className = 'fch-trick-arena';
    if (trick.length === 0) {
      const leadWho = seatName(seats, activeSeats[0]);
      arena.innerHTML = `<span class="muted" style="font-weight:600">${myTurn ? 'Your lead — play any card' : `Waiting for ${escapeHtml(leadWho)} to lead`}</span>`;
    } else {
      for (const play of trick) {
        const sid = play.seat || play.seat_id;
        const slot = document.createElement('div');
        slot.className = 'fch-trick-slot';
        const who = document.createElement('span');
        who.className = 'fch-trick-who';
        who.textContent = seatName(seats, sid);
        slot.append(who, renderCardEl(play.card, { compact: trick.length >= 5 }));
        arena.append(slot);
      }
    }
    centerEl.append(arena);
  }

  // Parlor Table Perimeter with seated opponents
  const tableEl = renderParlorTable({
    seats,
    orderedSeatIds: st.seats,
    mySeatId: me,
    onlineSeatIds,
    video,
    centerEl,
    seatProps: (seat) => {
      const isActive = activeSeats.includes(seat.id);
      const isTurn = view.phase === 'exchange' ? false : isActive;
      const pts = scores[seat.id] ?? 0;
      const cardsN = handCounts[seat.id];
      const statText = cardsN !== undefined && view.phase !== 'hand_summary'
        ? `${pts} pts · ${cardsN}c`
        : `${pts} pts`;

      let calloutText = '';
      let calloutKind = 'brass';
      if (view.phase === 'auction' && lastBidBySeat.has(seat.id)) {
        const b = lastBidBySeat.get(seat.id);
        calloutText = b.text;
        calloutKind = b.kind;
      } else if (view.phase === 'exchange') {
        calloutText = exchangeDone[seat.id] ? 'Ready' : 'Picking';
        calloutKind = exchangeDone[seat.id] ? 'partner' : 'subtle';
      } else if (view.phase === 'play') {
        if (st.partner_revealed && st.partner_seat === seat.id) {
          calloutText = 'Partner';
          calloutKind = 'partner';
        } else if (auc.high_bidder === seat.id) {
          calloutText = auc.high_bid_moon ? 'Moon' : `Bid ${auc.high_bid}`;
          calloutKind = 'brass';
        }
      }

      const turnLabel = view.phase === 'auction'
        ? 'To Bid'
        : view.phase === 'cut'
          ? 'To Cut'
          : (view.phase === 'choose_trump_and_partner' || view.phase === 'choose_trump')
            ? 'Trump'
            : 'Turn';

      return {
        isTurn,
        turnLabel,
        isDealer: st.dealer === seat.id,
        statText,
        calloutText,
        calloutKind,
      };
    },
  });
  root.append(tableEl);

  // Self Anchor Row
  const myScore = scores[me] ?? 0;
  let statusText = '';
  if (view.phase === 'cut') statusText = myTurn ? 'Your cut' : `${seatName(seats, st.cutter)} cutting…`;
  else if (view.phase === 'auction') statusText = myTurn ? 'Your bid' : `${seatName(seats, activeSeats[0])} bidding…`;
  else if (view.phase === 'choose_trump_and_partner' || view.phase === 'choose_trump') statusText = myTurn ? 'Name trump' : `${seatName(seats, auc.high_bidder)} naming trump…`;
  else if (view.phase === 'exchange') statusText = myTurn ? 'Choose discards' : 'Waiting on table…';
  else if (view.phase === 'play') statusText = myTurn ? 'Your play' : `${seatName(seats, activeSeats[0])}'s turn`;

  root.append(renderSelfSeatRow({
    mySeatId: me,
    myName: seatName(seats, me),
    isTurn: myTurn,
    isDealer: st.dealer === me,
    statText: `${myScore} pts`,
    statusText,
  }));

  // Player Hand
  const playAction = getAllowedAction(view, 'play_card');
  const playableIds = Array.isArray(playAction?.playable_card_ids)
    ? new Set(playAction.playable_card_ids)
    : null;
  const isDiscardPhase = view.phase === 'exchange' && myTurn;
  const isPlayPhase = view.phase === 'play' && myTurn;

  if (hand.length > 0) {
    const handEl = document.createElement('div');
    handEl.className = 'fch-hand';
    for (const card of hand) {
      const p = cardParts(card);
      const id = card.id;
      const isSpecialTrump = st.trump && (p.isJoker || (p.suitKey === sameColorSuit(st.trump) && (p.rankKey === 'jack' || (rules.points_mode === 'thirteen' && p.rankKey === 'three'))));
      const trumpSym = st.trump ? SUIT_SYMBOLS[st.trump] : '';
      const trumpBlack = st.trump === 'spades' || st.trump === 'clubs';

      const canPlayThis = isPlayPhase && (!playableIds || playableIds.has(id));
      const markedDrop = isDiscardPhase && selectedDiscardIds.has(id);

      handEl.append(renderCardEl(card, {
        playable: isDiscardPhase || canPlayThis,
        selected: isDiscardPhase ? !markedDrop : false,
        dimmed: (isPlayPhase && !canPlayThis) || markedDrop,
        topBadge: isSpecialTrump ? `${trumpSym} TRUMP` : null,
        topBadgeBlack: trumpBlack,
        bottomBadge: isDiscardPhase ? (markedDrop ? 'DROP' : 'KEPT') : null,
        bottomBadgeKind: markedDrop ? 'drop' : 'kept',
        onClick: isDiscardPhase
          ? () => {
              if (selectedDiscardIds.has(id)) selectedDiscardIds.delete(id);
              else selectedDiscardIds.add(id);
              rerender();
            }
          : canPlayThis
            ? () => sendAction({ action: 'play_card', card_id: id })
            : null,
      }));
    }
    root.append(handEl);
  }
}
