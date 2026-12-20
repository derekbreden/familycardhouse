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
  cardChoice,
  renderParlorTable,
  renderPlayerDock,
  seatsClockwiseFrom,
  seatName,
  cleanSeatLabel,
  renderPaperScorePad,
  renderPeekingScoreEdge,
  openPaperPadOverlay,
  jesterHatSvg,
  jokerStarSvg,
  applyTrickCascadeSlot,
  escapeHtml,
} from './common.js';

let selectedDiscardIds = new Set();
let previewTrumpSuit = null;
let chosenSuit = null;
let partnerStepActive = false;
let chosenPartnerRank = null;
let lastHandVersionKey = '';

function getAllowedAction(view, name) {
  const allowed = view.legal_actions?.allowed;
  if (!Array.isArray(allowed)) return null;
  return allowed.find((a) => a.action === name) || null;
}

function partnerCardOptions(suit, hand, pointsMode = 'thirteen', firstJokerHigh = true, allowCallJoker = false) {
  const offSuit = sameColorSuit(suit);
  const hasStd = (s, r) => hand.some((c) => {
    const p = cardParts(c);
    return !p.isJoker && p.suitKey === s && p.rankKey === r;
  });
  const hasJoker = (hi) => hand.some((c) => {
    const p = cardParts(c);
    return p.isJoker && p.isHighJoker === hi;
  });
  const jokerCount = hand.filter((c) => cardParts(c).isJoker).length;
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
    if (firstJokerHigh) {
      if (allowCallJoker) {
        opts.push({ key: 'joker', label: 'Joker', joker: 'high', red: false, held: jokerCount >= 2 });
      }
    } else {
      opts.push({ key: 'high_joker', label: 'High Joker', joker: 'high', red: false, held: hasJoker(true) });
      opts.push({ key: 'low_joker', label: 'Low Joker', joker: 'low', red: false, held: hasJoker(false) });
    }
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
  const scoring = view.phase === 'hand_summary' || view.phase === 'game_over';
  const myTurn = !scoring && activeSeats.includes(me);
  const handRaw = st.your_hand || st.hand || [];
  const auc = st.auction || {};
  const scores = view.scores || {};
  const handCounts = st.hand_counts || {};
  const exchangeDone = st.exchange_done || {};
  const rules = st.rules || {};
  const pointsMode = rules.points_mode || 'thirteen';
  const firstJokerHigh = rules.first_joker_high ?? true;
  const allowCallJoker = rules.allow_call_joker ?? false;

  const handKey = `${me}:${st.hand_number || 0}:${view.phase}`;
  if (ctx.newGame) previewTrumpSuit = null;
  if (ctx.newGame || handKey !== lastHandVersionKey) {
    lastHandVersionKey = handKey;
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

  const tricks = pitchTricks(root, view, ctx);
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
  const seatList = st.seats || seats.map((s) => s.id);
  const isFixedTeams = !st.rules?.call_partner && (seatList.length === 4 || seatList.length === 6);
  const history = (st.ledger_history && st.ledger_history.length)
    ? st.ledger_history
    : (st.last_ledger ? [st.last_ledger] : []);

  const buildPitchPad = () => {
    let columns = [];
    let teamMembers = {};
    if (isFixedTeams) {
      const teamA = seatList.filter((_, i) => i % 2 === 0);
      const teamB = seatList.filter((_, i) => i % 2 === 1);
      const selfInA = teamA.includes(me);
      const we = selfInA ? teamA : teamB;
      const they = selfInA ? teamB : teamA;
      columns = [
        { id: 'we', title: 'We', subtitle: we.map((s) => cleanSeatLabel(seats, s, me)).join(' · '), isSelf: true, isWinner: Boolean(st.winner && we.includes(st.winner)) },
        { id: 'they', title: 'They', subtitle: they.map((s) => cleanSeatLabel(seats, s, me)).join(' · '), isSelf: false, isWinner: Boolean(st.winner && they.includes(st.winner)) },
      ];
      teamMembers = { we, they };
    } else {
      columns = seatList.map((sid) => ({
        id: sid,
        title: cleanSeatLabel(seats, sid, me),
        isSelf: sid === me,
        isWinner: st.winner === sid,
      }));
      for (const sid of seatList) teamMembers[sid] = [sid];
    }

    const lastIdx = history.length - 1;
    const rows = history.map((ledger, idx) => {
      const isLatest = idx === lastIdx;
      const cells = {};
      for (const col of columns) {
        const rep = teamMembers[col.id]?.[0];
        if (!rep) continue;
        cells[col.id] = {
          cumulative: ledger.cumulative_scores?.[rep] ?? scores[rep] ?? 0,
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && col.isWinner,
        };
      }
      return { cells };
    });

    return renderPaperScorePad({ columns, rows });
  };
  const openScore = () => openPaperPadOverlay(buildPitchPad());
  ctx.setScoreSheet?.(openScore);

  const buildPitchFeltSummary = (ledger) => {
    if (!ledger) return null;
    const wrap = document.createElement('div');
    wrap.className = 'pitch-felt-summary';

    const sym = SUIT_SYMBOLS[ledger.trump] || '';
    const suitName = SUIT_NAMES[ledger.trump] || ledger.trump || '';
    const isRedTrump = ledger.trump === 'hearts' || ledger.trump === 'diamonds';
    const teamNames = [ledger.high_bidder, ledger.partner]
      .filter(Boolean)
      .map((sid) => cleanSeatLabel(seats, sid, me))
      .join(' & ');
    const bidStr = ledger.bid_moon ? 'Moon' : String(ledger.bid_amount);
    const verb = ledger.bid_made ? 'made' : 'missed';

    const headline = document.createElement('div');
    headline.className = 'pitch-felt-headline' + (ledger.bid_made ? '' : ' is-set');
    headline.innerHTML = `
      <strong>${escapeHtml(teamNames)} ${verb} ${escapeHtml(bidStr)}</strong>
      <span class="pitch-felt-dot">·</span>
      <span class="pitch-felt-suit${isRedTrump ? ' red' : ''}">${escapeHtml(sym)} ${escapeHtml(suitName)}</span>
      <span class="pitch-felt-dot">·</span>
      <span>${ledger.bidding_team_points} to ${ledger.defending_team_points}</span>
    `;
    wrap.append(headline);

    const awarded = (ledger.awards || []).filter((a) => Boolean(a.won_by));
    const isBiddingAward = (a) => a.team === 'bidding'
      || (!a.team && (a.won_by === ledger.high_bidder || (ledger.partner && a.won_by === ledger.partner)));
    const biddingAwards = awarded.filter(isBiddingAward);
    const defendingAwards = awarded.filter((a) => !isBiddingAward(a));

    const renderMarks = (list) => {
      if (!list.length) return '<span class="pitch-felt-none">None</span>';
      return list.map((a) => {
        const p = a.card ? cardParts(a.card) : null;
        const pts = a.points > 1 ? `<small>(${a.points})</small>` : '';
        const cardAttr = a.card?.id != null ? ` data-card="${Number(a.card.id)}"` : '';
        if (p?.isJoker) {
          const filled = firstJokerHigh || p.isHighJoker;
          const jCls = filled ? 'is-joker-hi' : 'is-joker-lo';
          const jLbl = firstJokerHigh ? 'Joker' : (p.isHighJoker ? 'High Joker' : 'Low Joker');
          return `<span${cardAttr} class="pitch-point-chip ${jCls}" aria-label="${jLbl}">${jesterHatSvg(filled)}${jokerStarSvg(filled)}${pts}</span>`;
        }
        const lbl = p ? `${p.label}${p.suit}` : a.label;
        const red = p?.red;
        return `<span${cardAttr} class="pitch-point-chip${red ? ' red' : ''}">${escapeHtml(lbl)}${pts}</span>`;
      }).join('');
    };

    const groups = document.createElement('div');
    groups.className = 'pitch-felt-groups';
    groups.innerHTML = `
      <div class="pitch-felt-group">
        <span class="pitch-felt-group-lbl">Bidding <b>${ledger.bidding_team_points}</b></span>
        <div class="pitch-felt-marks">${renderMarks(biddingAwards)}</div>
      </div>
      <div class="pitch-felt-group">
        <span class="pitch-felt-group-lbl">Defending <b>${ledger.defending_team_points}</b></span>
        <div class="pitch-felt-marks">${renderMarks(defendingAwards)}</div>
      </div>
    `;
    wrap.append(groups);
    if (scoring) tricks.linkAwards(wrap);
    return wrap;
  };

  if (ctxParts.length && !scoring) {
    const bar = document.createElement('div');
    bar.className = 'fch-context-bar';
    const meta = document.createElement('span');
    meta.style.display = 'inline-flex';
    meta.style.alignItems = 'center';
    meta.style.gap = '6px';
    meta.innerHTML = ctxParts.join('<span class="muted">·</span>');
    bar.append(meta);
    root.append(bar);
  }

  // Peeking-Edge Score Sheet (hidden when full score sheet is already visible!)
  if (!scoring) {
    const priorsFor = (repId) => history
      .map((l) => l.cumulative_scores?.[repId])
      .filter((v) => v != null)
      .slice(0, -1)
      .slice(-2);

    let peekEl;
    if (isFixedTeams) {
      const teamA = seatList.filter((_, i) => i % 2 === 0);
      const teamB = seatList.filter((_, i) => i % 2 === 1);
      const selfInA = teamA.includes(me);
      const weRep = (selfInA ? teamA : teamB)[0];
      const theyRep = (selfInA ? teamB : teamA)[0];
      peekEl = renderPeekingScoreEdge({
        mode: 'teams',
        weLabel: 'We',
        theyLabel: 'They',
        weScore: scores[weRep] ?? 0,
        theyScore: scores[theyRep] ?? 0,
        wePriorScores: priorsFor(weRep),
        theyPriorScores: priorsFor(theyRep),
        onClick: openScore,
      });
    } else {
      const { opponents } = seatsClockwiseFrom(seats, seatList, me);
      const nextOpp = opponents[0];
      peekEl = renderPeekingScoreEdge({
        mode: 'individual',
        myLabel: cleanSeatLabel(seats, me, me),
        myScore: scores[me] ?? 0,
        myPriorScores: priorsFor(me),
        nextLabel: nextOpp ? cleanSeatLabel(seats, nextOpp.id, me) : '',
        nextScore: nextOpp ? (scores[nextOpp.id] ?? 0) : null,
        nextPriorScores: nextOpp ? priorsFor(nextOpp.id) : [],
        onClick: openScore,
      });
    }
    root.append(peekEl);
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
        const opts = partnerCardOptions(chosenSuit, handRaw, pointsMode, firstJokerHigh, allowCallJoker);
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
          const isPicked = chosenPartnerRank === opt.key;
          b.className = (isPicked ? 'btn primary' : 'btn subtle')
            + (opt.joker ? (opt.joker === 'high' ? ' is-joker-hi' : ' is-joker-lo') : '');
          b.style.padding = '6px 4px';
          b.style.fontSize = '.84rem';
          b.style.fontWeight = '700';
          if (opt.red && !isPicked && !opt.held) {
            b.style.color = '#f47c86';
          }
          if (opt.held) {
            b.disabled = true;
            b.style.opacity = '0.32';
            b.title = `${opt.label} is already in your hand`;
          }
          if (opt.joker) {
            b.setAttribute('aria-label', opt.label);
            b.innerHTML = `<span class="joker-btn-mark">${jesterHatSvg(opt.joker === 'high')}${jokerStarSvg(opt.joker === 'high')}</span>`;
          } else {
            b.textContent = opt.label;
          }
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
  } else if (view.phase === 'kitty') {
    const drawAction = getAllowedAction(view, 'kitty_draw');
    const passAction = getAllowedAction(view, 'kitty_pass');
    const doneAction = getAllowedAction(view, 'kitty_done');
    const kitty = st.kitty || {};
    const remaining = kitty.remaining ?? st.stock_count ?? 0;
    const holder = kitty.holder || activeSeats[0];
    const myEx = st.your_exchange || {};
    const mySummary = st.seat_exchange?.[me]?.summary || '';

    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    if (myTurn && (drawAction || passAction || doneAction)) {
      const head = document.createElement('div');
      head.className = 'bid-well-head';
      head.innerHTML = `<div class="bid-well-title"><h3>Kitty</h3><span class="muted">${remaining} ${remaining === 1 ? 'card' : 'cards'} left · holding ${handRaw.length}</span></div>`;
      well.append(head);

      if (mySummary) {
        const note = document.createElement('p');
        note.className = 'muted';
        note.style.margin = '0 0 8px';
        note.style.fontSize = '.84rem';
        note.textContent = mySummary;
        well.append(note);
      }

      if (myEx.last_kitty_flip?.card) {
        const flip = myEx.last_kitty_flip;
        const fp = cardParts(flip.card);
        const cardTxt = fp.isJoker ? 'Joker' : `${fp.label}${fp.suit}`;
        const flipNote = document.createElement('p');
        flipNote.style.margin = '0 0 10px';
        flipNote.style.fontSize = '.88rem';
        flipNote.style.fontWeight = '600';
        flipNote.textContent = flip.kept_trump
          ? `Turned ${cardTxt} — kept`
          : `Turned ${cardTxt} — off-suit (card #${flip.attempt_in_run})`;
        well.append(flipNote);
      }

      const actions = document.createElement('div');
      actions.className = 'fch-row';
      actions.style.flexWrap = 'wrap';
      actions.style.gap = '8px';
      if (passAction) {
        const pBtn = document.createElement('button');
        pBtn.type = 'button';
        const partnerNeeds = (passAction.partner_hand_count ?? 0) < (rules.keep_cards ?? 6);
        pBtn.className = partnerNeeds ? 'btn primary' : 'btn';
        pBtn.textContent = `Pass to ${seatName(seats, passAction.to)}`;
        pBtn.onclick = () => sendAction({ action: 'kitty_pass' });
        actions.append(pBtn);
      }
      if (drawAction) {
        const dBtn = document.createElement('button');
        dBtn.type = 'button';
        const partnerNeeds = (passAction?.partner_hand_count ?? 6) < (rules.keep_cards ?? 6);
        dBtn.className = partnerNeeds ? 'btn' : 'btn primary';
        dBtn.textContent = 'Look at Next Card';
        dBtn.onclick = () => sendAction({ action: 'kitty_draw' });
        actions.append(dBtn);
      }
      well.append(actions);
    } else {
      const wait = document.createElement('span');
      wait.className = 'muted';
      const holderSum = st.seat_exchange?.[holder]?.summary;
      wait.textContent = holderSum
        ? `${seatName(seats, holder)}: ${holderSum} (${remaining} left in kitty)`
        : `${seatName(seats, holder)} is looking through the kitty (${remaining} left)`;
      well.append(wait);
    }
    centerEl.append(well);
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
  } else if (scoring) {
    const ledger = st.last_ledger;
    const summaryStack = document.createElement('div');
    summaryStack.className = 'paper-summary-stack';
    summaryStack.append(buildPitchPad());

    const feltSummary = buildPitchFeltSummary(ledger);
    if (feltSummary) summaryStack.append(feltSummary);

    if (getAllowedAction(view, 'next_hand')) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary pitch-next-hand-btn';
      next.textContent = ctx.nextHandLabel || 'Deal Next Hand';
      next.onclick = () => sendAction({ action: 'next_hand' });
      summaryStack.append(next);
    }
    centerEl.append(summaryStack);
  }

  const phaseTurnLabel = {
    cut: 'CUT',
    auction: 'BIDDING',
    choose_trump: 'TRUMP',
    choose_trump_and_partner: 'TRUMP',
    kitty: 'KITTY',
    exchange: 'DISCARD',
    play: 'PLAYING',
  }[view.phase] || 'TURN';

  const myTurnLabel = {
    cut: 'YOUR CUT',
    auction: 'YOUR BID',
    choose_trump: 'NAME TRUMP',
    choose_trump_and_partner: 'NAME TRUMP',
    kitty: 'YOUR KITTY',
    exchange: 'DISCARD',
    play: 'YOUR TURN',
  }[view.phase] || 'YOUR TURN';

  // Quiet table-visible summary of your own burned trumps / exchange on Trick 1 before first trick closes.
  if (view.phase === 'play' && (st.trick_number ?? 0) <= 1 && !(st.completed_tricks?.length)) {
    const mySum = st.seat_exchange?.[me]?.summary;
    const burned = st.your_exchange?.burned_cards || [];
    if (mySum || burned.length) {
      const strip = document.createElement('div');
      strip.className = 'muted';
      strip.style.fontSize = '.82rem';
      strip.style.textAlign = 'center';
      strip.style.maxWidth = '540px';
      const burnedText = burned.length
        ? ` (${burned.map((c) => {
          const p = cardParts(c);
          return p.isJoker ? 'Joker' : `${p.label}${p.suit}`;
        }).join(', ')})`
        : '';
      strip.textContent = mySum ? `You: ${mySum}${burnedText}` : `Burned${burnedText}`;
      centerEl.append(strip);
    }
  }

  const table = renderParlorTable({
    seats,
    orderedSeatIds: st.seats || seats.map((s) => s.id),
    mySeatId: me,
    onlineSeatIds,
    video,
    centerEl,
    seatProps: (seat) => {
      const isTurn = !scoring && activeSeats.length === 1 && activeSeats.includes(seat.id);
      let calloutText = '';
      let calloutKind = 'brass';
      if (view.phase === 'auction') {
        const b = lastBidBySeat.get(seat.id);
        if (b) { calloutText = b.text; calloutKind = b.kind; }
      } else if (view.phase !== 'cut' && auc.high_bidder === seat.id) {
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
      } else if ((view.phase === 'kitty' || (view.phase === 'play' && (st.trick_number ?? 0) <= 1)) && st.seat_exchange?.[seat.id]?.summary) {
        calloutText = st.seat_exchange[seat.id].summary;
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
  const playableSet = new Set(view.phase === 'play' && myTurn
    ? getAllowedAction(view, 'play_card')?.playable_card_ids : []);
  const choice = cardChoice(root, view, ctx, handRaw, playableSet);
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
        equalJokers: firstJokerHigh,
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
        equalJokers: firstJokerHigh,
        trumpSuitForAccent: st.trump,
        playableIds: discardableSet,
        markedDiscardIds: selectedDiscardIds,
        compactTier: true,
        onCardClick: toggleDisc,
      }));
    }
    fanEl = twoTier;
  } else if (orderedHand.length) {
    const renderedFan = renderHeldFan(orderedHand, {
      prefs,
      equalJokers: firstJokerHigh,
      trumpSuitForAccent: activeSortTrump,
      playableIds: view.phase === 'play' ? playableSet : null,
      selectedIds: choice.selectedIds,
      dimNonPlayable: view.phase === 'play' && myTurn,
      onCardClick: choice.onCardClick,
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
  } else if (view.phase !== 'exchange' && view.phase !== 'cut' && auc.high_bidder === me) {
    selfCalloutText = auc.high_bid_moon ? 'Moon' : `Bid ${auc.high_bid}`;
    selfCalloutKind = 'brass';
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
    utilityEl: choice.button,
    prefs,
  }));
  tricks.mount(centerEl);
}

// A closing play moves straight from the player's hand into completed_tricks.
// Keep the public result on the felt independently of the host's next turn.
const pitchTables = new WeakMap();

const trickKey = t => t && [t.number, ...t.plays.map(p => p.card.id)].join('/');
const playKey = p => p && p.card.id;

function trickNode(tag, cls, text) {
  const el = document.createElement(tag);
  el.className = cls;
  if (text != null) el.textContent = text;
  return el;
}

function trickButton(label, action, cls = '') {
  const b = trickNode('button', 'pt-btn ' + cls, label);
  b.type = 'button';
  b.onclick = action;
  return b;
}

function pitchTricks(root, view, ctx) {
  const s = view.state;
  const me = view.seat || ctx.mySeatId;
  const handKey = JSON.stringify([me, s.seats, s.hand_number, s.dealer]);
  const inPlay = view.phase === 'play';
  const scoring = ['hand_summary', 'game_over'].includes(view.phase);
  const prior = pitchTables.get(root);
  if (prior) clearTimeout(prior.timer);
  if (!inPlay && !scoring) {
    pitchTables.delete(root);
    return { mount() {} };
  }
  const previous = prior?.handKey === handKey && !ctx.seek && !ctx.newGame ? prior : null;
  const history = s.completed_tricks ?? (s.last_trick ? [s.last_trick] : []);
  const current = s.current_trick || [];
  const last = history.at(-1);
  const key = trickKey(last);
  const now = performance.now();
  // A card already led to the next trick always takes precedence.
  const fresh = previous && last && last.number > previous.number && !current.length;
  const arriving = (fresh ? last.plays : current).at(-1);
  const handSource = arriving?.seat === me && previous?.hand.get(arriving.card.id)?.getBoundingClientRect();
  let holdUntil = 0;
  if (fresh || (previous?.paused && !ctx.holdResult && !current.length)) holdUntil = now + 1900;
  else if (last && !current.length && previous?.key === key) holdUntil = previous.holdUntil;
  const snapshot = {
    handKey, key, number: last?.number || 0, holdUntil, paused: ctx.holdResult,
    review: previous?.review, current: current.map(playKey), hand: new Map(),
  };
  pitchTables.set(root, snapshot);
  const name = seat => seat === me ? 'You' : seatName(ctx.seats, seat);
  const { opponents } = seatsClockwiseFrom(ctx.seats, s.seats, me);
  const order = [me, ...opponents.map(o => o.id)];
  const motion = !matchMedia('(prefers-reduced-motion: reduce)').matches;
  const ledger = scoring ? s.last_ledger : null;
  const awards = ledger?.awards || [];
  const describe = card => {
    const p = cardParts(card);
    const eqJ = s.rules?.first_joker_high ?? true;
    return p.isJoker ? (eqJ ? 'Joker' : (p.isHighJoker ? 'High joker' : 'Low joker')) : p.label + p.suit;
  };

  function spot(play, i, winner, review) {
    const el = trickNode('div', 'pt-spot');
    el.dataset.player = play.seat;
    el.dataset.card = play.card.id;
    const who = name(play.seat);
    const won = winner === play.seat;
    const role = pitchCardRole(play.card, s.trump, s.rules?.points_mode);
    const paper = ctx.trickFace?.(play.card) || renderCardEl(play.card, {
      compact: true, pitchRole: role, trumpSuitForAccent: s.trump, equalJokers: s.rules?.first_joker_high ?? true,
    });
    const flags = [i === 0 && 'led', won && 'won'].filter(Boolean);
    el.setAttribute('role', 'img');
    el.setAttribute('aria-label', [who, describe(play.card), ...flags].join(', '));
    const tag = trickNode('span', 'pt-owner', who);
    tag.title = who;
    if (won) {
      el.classList.add('pt-won');
      tag.textContent = '✓ ' + who;
    }
    if (i === 0) el.classList.add('pt-led');
    el.append(paper, tag);
    if (review) {
      const earned = awards.filter(a => a.card?.id === play.card.id && a.won_by);
      for (const a of earned) {
        const note = `${a.label} · ${a.points}${a.won_by !== winner ? ' to ' + name(a.won_by) : ''}`;
        const credit = trickNode('small', 'pt-credit');
        credit.textContent = `+${a.points} ${a.points === 1 ? 'pt' : 'pts'}`;
        if (a.won_by !== winner) credit.append(' to ' + name(a.won_by));
        el.append(credit);
        el.setAttribute('aria-label', el.getAttribute('aria-label') + ', ' + note);
      }
    }
    return el;
  }

  const trickFor = card => card && history.find(t => t.plays.some(p => p.card.id === card.id));
  function openBook(number, selected, source = null) {
    const book = document.createElement('dialog');
    book.className = 'pt-book';
    book.setAttribute('aria-label', 'Tricks this hand');
    const close = trickButton('Done', () => book.close());
    const header = trickNode('div', 'pt-book-head');
    header.append(trickNode('h2', '', 'Hand ' + s.hand_number), close);
    const pages = trickNode('div', 'pt-pages');
    const detail = trickNode('div', 'pt-detail');
    detail.setAttribute('aria-live', 'polite');
    const left = trickNode('div', 'pt-overview');
    const tally = trickNode('div', 'pt-tally');
    function read(t, cardId) {
      snapshot.review = { number: t.number, cardId };
      for (const b of pages.children) b.setAttribute('aria-pressed', String(b.value === String(t.number)));
      for (const b of tally.querySelectorAll('button')) {
        b.setAttribute('aria-pressed', String(cardId != null && b.value === String(cardId)));
      }
      const line = trickNode('div', 'pt-line');
      t.plays.forEach((p, i) => {
        const el = spot(p, i, t.winner, true);
        if (p.card.id === cardId) el.classList.add('pt-picked');
        line.append(el);
      });
      const winner = `${name(t.winner)} won trick ${t.number}`;
      detail.replaceChildren(trickNode('h3', '', winner), line);
      const next = history.find(n => n.number === t.number + 1)?.plays[0]?.seat
        ?? current[0]?.seat ?? (inPlay ? view.active_seats[0] : null);
      if (next && next !== t.winner) detail.append(trickNode('p', 'pt-next', name(next) + (next === me ? ' lead next' : ' leads next')));
    }
    history.forEach(t => {
      const button = trickButton(String(t.number), () => read(t));
      button.value = t.number;
      button.setAttribute('aria-label', `Trick ${t.number}, won by ${name(t.winner)}`);
      pages.append(button);
    });
    left.append(pages, detail);
    book.append(header, left);
    if (ledger) {
      const total = ledger.bidding_team_points;
      const delta = ledger.score_deltas?.[ledger.high_bidder];
      const team = [ledger.high_bidder, ledger.partner].filter(Boolean).map(name).join(' & ');
      const contract = ledger.bid_moon ? 'Moon' : 'Bid ' + ledger.bid_amount;
      const result = ledger.bid_made ? 'Made' : 'Set';
      const summary = trickNode('div', 'pt-contract');
      summary.append(trickNode('span', '', team + '  ·  ' + contract),
        trickNode('b', '', `${total} points  ·  ${result}${delta == null ? '' : '  ' + (delta >= 0 ? '+' : '−') + Math.abs(delta)}`));
      left.append(summary);
      tally.append(trickNode('b', '', `Bidders ${total}  ·  Defenders ${ledger.defending_team_points}`));
      for (const a of awards) {
        const found = trickFor(a.card);
        const text = a.card && !cardParts(a.card).isJoker ? `${a.label} ${describe(a.card)}` : a.label;
        const item = found ? trickButton('', () => {
          read(found, a.card.id);
          if (detail.getBoundingClientRect().top < book.getBoundingClientRect().top) {
            book.scrollTop = 0;
            pages.querySelector('[aria-pressed=true]')?.focus({preventScroll: true});
          }
        }, 'pt-award') : trickNode('div', 'pt-award');
        if (found) item.value = a.card.id;
        item.append(trickNode('span', '', text),
          trickNode('span', '', a.won_by ? name(a.won_by) : 'Unclaimed'),
          trickNode('b', '', a.won_by ? '+' + a.points : '–'),
          trickNode('span', '', found ? `Trick ${found.number} ›` : ''));
        tally.append(item);
      }
      book.append(tally);
    }
    read(history.find(t => t.number === number) || last, selected);
    book.onclose = () => {
      snapshot.review = null;
      book.remove();
      if (source?.isConnected) source.focus({preventScroll: true});
    };
    book.onclick = e => {
      if (e.target !== book) return;
      const b = book.getBoundingClientRect();
      if (e.clientX < b.left || e.clientX > b.right || e.clientY < b.top || e.clientY > b.bottom) book.close();
    };
    root.append(book);
    book.showModal();
  }

  function seatOffset(el, seat, source) {
    const pod = Array.from(root.querySelectorAll('.fch-seat-pod')).find(p => p.dataset.seat === seat);
    const target = source || (pod?.querySelector('.fch-seat-video-frame') || pod || root).getBoundingClientRect();
    const box = el.getBoundingClientRect();
    const x = target.left + target.width / 2 - box.left - box.width / 2;
    const y = target.top + target.height / 2 - box.top - box.height / 2;
    return `translate(${x}px, ${y}px)`;
  }

  function mount(center) {
    const content = Array.from(center.childNodes);
    const hand = orderPitchHand(s.your_hand, {trumpSuit: s.trump, pointsMode: s.rules?.points_mode});
    root.querySelectorAll('.fch-fan-slot').forEach((slot, i) => snapshot.hand.set(hand[i]?.card.id, slot));
    if (last) {
      if (ctx.setTableMenuContent) {
        const menuTricksBtn = document.createElement('button');
        menuTricksBtn.type = 'button';
        menuTricksBtn.className = 'btn subtle menu-row-btn';
        menuTricksBtn.textContent = scoring ? 'Review Hand Points & Tricks' : `Tricks This Hand (${history.length})`;
        menuTricksBtn.onclick = () => {
          ctx.closeTableMenu?.();
          openBook(last.number, null, menuTricksBtn);
        };
        ctx.setTableMenuContent('This Hand', [menuTricksBtn]);
      }
      if (snapshot.review) openBook(snapshot.review.number, snapshot.review.cardId);
    }
    const stage = trickNode('div', 'pt-stage');
    stage.setAttribute('aria-live', 'polite');
    function show(plays, won, entering) {
      const field = trickNode('div', 'pt-field fch-trick-cascade');
      field.dataset.count = order.length;
      const number = won ? last.number : s.trick_number;
      field.setAttribute('aria-label', 'Trick ' + number);
      field.setAttribute('role', 'group');
      const waitingCount = won
        ? 0
        : order.filter((id) => (s.hand_counts?.[id] || 0) > 0 && !plays.some((p) => p.seat === id)).length;
      const totalSlots = Math.max(1, won ? plays.length : plays.length + waitingCount);
      field.style.setProperty('--total-slots', String(totalSlots));
      if (totalSlots >= 6) field.classList.add('is-six');
      if (!plays.length) field.append(trickNode('span', 'pt-empty', 'Trick ' + number));
      plays.forEach((p, i) => {
        const el = spot(p, i, won ? last.winner : null, false);
        el.dataset.place = order.indexOf(p.seat);
        applyTrickCascadeSlot(el, i);
        field.append(el);
      });
      stage.replaceChildren(field);
      if (won) {
        const win = trickNode('strong', 'pt-result', `${name(last.winner)} won trick ${number}`);
        stage.append(win);
      }
      center.replaceChildren(stage);
      if (entering && plays.length) {
        const el = field.lastElementChild;
        ctx.onCardLand?.();
        if (motion) el.animate([
          { transform: seatOffset(el, plays.at(-1).seat, handSource) + (handSource ? '' : ' scale(.48)') + ' rotate(-12deg)', opacity: .3 },
          { transform: 'none', opacity: 1 },
        ], { duration: 270, easing: 'cubic-bezier(.18,.75,.29,1)' });
      }
    }
    function resume() {
      if (!stage.isConnected || pitchTables.get(root) !== snapshot) return;
      snapshot.holdUntil = 0;
      if (inPlay) show(current, false, current.length > 0);
      else center.replaceChildren(...content);
    }
    if (last && (ctx.holdResult || holdUntil > now)) {
      show(last.plays, true, fresh);
      if (ctx.holdResult) return;
      snapshot.timer = setTimeout(() => {
        if (!stage.isConnected || !motion) return resume();
        stage.querySelectorAll('.pt-spot').forEach(el => {
          el.animate([{transform: 'none'}, {transform: seatOffset(el, last.winner) + ' scale(.35)', opacity: 0}],
            {duration: 320, easing: 'ease-in', fill: 'forwards'});
        });
        snapshot.timer = setTimeout(resume, 320);
      }, holdUntil - now);
    } else if (inPlay) {
      show(current, false, previous && !previous.current.includes(playKey(current.at(-1))));
    }
  }
  function linkAwards(slip) {
    for (const chip of slip.querySelectorAll('.pitch-point-chip[data-card]')) {
      const award = awards.find(a => a.card?.id === Number(chip.dataset.card));
      const t = trickFor(award?.card);
      if (!t) continue;
      const button = trickButton('', () => openBook(t.number, award.card.id, button));
      button.className = chip.className;
      button.dataset.card = chip.dataset.card;
      button.setAttribute('aria-haspopup', 'dialog');
      const points = award.points === 1 ? '1 point' : award.points + ' points';
      button.setAttribute('aria-label', `${describe(award.card)}, ${points}, review trick ${t.number}`);
      button.append(...chip.childNodes);
      chip.replaceWith(button);
    }
  }
  return {mount, linkAwards};
}
