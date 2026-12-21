import {
  SUIT_SYMBOLS,
  orderBridgeHand,
  bridgeDummyColumns,
  renderCardEl,
  renderHeldFan,
  cardChoice,
  renderBridgeDummyColumns,
  renderParlorTable,
  renderPlayerDock,
  seatName,
  renderBridgeTPad,
  renderPeekingScoreEdge,
  openPaperPadOverlay,
  applyTrickCascadeSlot,
  escapeHtml,
  replayOnTable,
} from './common.js';

let selectedLevel = 1;
let lastBridgeDealKey = '';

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

function vulnerabilityLabel(vul) {
  const ns = Boolean(vul?.ns);
  const ew = Boolean(vul?.ew);
  if (ns && ew) return 'Both Vulnerable';
  if (ns) return 'NS Vulnerable';
  if (ew) return 'EW Vulnerable';
  return '';
}

function bridgeSideTotals(st, scores, mySeatId) {
  const partnerships = st.partnerships || {};
  const nsSeats = partnerships.NS || [st.compass_seats?.N || 'North', st.compass_seats?.S || 'South'];
  const ewSeats = partnerships.EW || [st.compass_seats?.E || 'East', st.compass_seats?.W || 'West'];
  const viewerIsNS = nsSeats.includes(mySeatId);
  const weSide = viewerIsNS ? 'NS' : 'EW';
  const theySide = viewerIsNS ? 'EW' : 'NS';
  const weSeats = viewerIsNS ? nsSeats : ewSeats;
  const theySeats = viewerIsNS ? ewSeats : nsSeats;
  const weTotal = scores?.[weSide]
    ?? scores?.[weSeats[0]]
    ?? (viewerIsNS
      ? ((st.rubber?.ns_below_total || 0) + (st.rubber?.ns_above_total || 0))
      : ((st.rubber?.ew_below_total || 0) + (st.rubber?.ew_above_total || 0)));
  const theyTotal = scores?.[theySide]
    ?? scores?.[theySeats[0]]
    ?? (viewerIsNS
      ? ((st.rubber?.ew_below_total || 0) + (st.rubber?.ew_above_total || 0))
      : ((st.rubber?.ns_below_total || 0) + (st.rubber?.ns_above_total || 0)));
  return { weTotal, theyTotal };
}

export function renderBridge(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const dealKey = `${me}:${st.deal_number || 1}`;
  if (ctx.newGame || dealKey !== lastBridgeDealKey) {
    lastBridgeDealKey = dealKey;
    selectedLevel = 1;
  }
  const contractObj = st.contract || null;
  const trumpStrain = contractObj?.strain && contractObj.strain !== 'notrump' ? contractObj.strain : null;
  const orderedHand = orderBridgeHand(st.your_hand || st.hand || [], { trumpSuit: view.phase === 'play' ? trumpStrain : null });
  const dummyCols = st.dummy_exposed && st.dummy_hand?.length
    ? bridgeDummyColumns(st.dummy_hand, { trumpSuit: trumpStrain })
    : [];
  const trick = st.current_trick || [];
  const tricksWon = st.tricks_won || {};
  const declarerSeat = contractObj?.declarer || st.declarer;
  const dummySeat = contractObj?.dummy || st.dummy_seat;
  const actor = view.phase === 'play' ? st.controlling_seat : activeSeats.length === 1 ? activeSeats[0] : null;
  const playAction = view.phase === 'play' && actor === me ? getAllowed(view, 'play_card') : null;
  const fromDummy = st.dummy_exposed && st.turn_hand_seat === dummySeat;
  const canPlayDummy = fromDummy && playAction?.from_seat === dummySeat;
  const canPlayOwn = playAction?.from_seat === me;
  const playableSet = new Set(playAction?.playable_card_ids);
  const choice = cardChoice(root, view, ctx, canPlayDummy ? st.dummy_hand : (st.your_hand || st.hand || []), playableSet);
  const orderedSeats = st.seats || seats.map((s) => s.id);
  const handCounts = st.hand_counts || {};

  const seatCompass = new Map();
  for (const [comp, sid] of Object.entries(st.compass_seats || {})) {
    seatCompass.set(sid, COMPASS_SHORT[comp.toLowerCase()] || comp.toUpperCase());
  }

  root.replaceChildren();

  // Quiet context bar: contract + tricks during Play; quiet vulnerability ONLY when vulnerable!
  const myCompass = seatCompass.get(me) || 'S';
  const scoring = view.phase === 'hand_summary' || view.phase === 'game_over' || Boolean(view.finished);
  const vulText = vulnerabilityLabel(st.vulnerability);
  const contractShort = contractObj
    ? `${contractObj.level}${contractObj.strain === 'notrump' ? 'NT' : (SUIT_SYMBOLS[contractObj.strain] || contractObj.strain)}${contractObj.doubling === 'redoubled' ? 'XX' : contractObj.doubling === 'doubled' ? 'X' : ''}`
    : '';
  const isRedContract = contractObj && (contractObj.strain === 'hearts' || contractObj.strain === 'diamonds');
  const contractText = contractObj
    ? `${contractShort} by ${declarerSeat === me ? 'You' : seatName(seats, declarerSeat)}`
    : '';

  if (view.phase === 'play' && contractObj) {
    const ctxBar = document.createElement('div');
    ctxBar.className = 'fch-context-bar';
    ctxBar.innerHTML = `
      <span><strong style="color:${isRedContract ? '#f58890' : 'var(--text)'}">${escapeHtml(contractShort)}</strong> by ${escapeHtml(declarerSeat === me ? 'You' : seatName(seats, declarerSeat))}</span>
      <span class="muted">·</span>
      <span>Tricks NS ${tricksWon.ns ?? tricksWon.NS ?? 0} / EW ${tricksWon.ew ?? tricksWon.EW ?? 0}</span>
      ${vulText ? `<span class="muted">·</span><span class="bridge-vul-note">${escapeHtml(vulText)}</span>` : ''}
    `;
    root.append(ctxBar);
  } else if (view.phase === 'auction' && vulText) {
    const ctxBar = document.createElement('div');
    ctxBar.className = 'fch-context-bar';
    ctxBar.innerHTML = `<span class="bridge-vul-note">${escapeHtml(vulText)}</span>`;
    root.append(ctxBar);
  }

  function buildAuction() {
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
      th.textContent = `${COMPASS_SHORT[c]} · ${seatName(seats, sid).split(' ')[0]}`;
      htr.append(th);
    }
    thead.append(htr);
    tbl.append(thead);
    const tbody = document.createElement('tbody');
    const padded = [...Array(dealerIdx).fill(null), ...history];
    if (!history.length) {
      tbody.innerHTML = '<tr><td colspan="4" class="muted">Opening bid</td></tr>';
    } else {
      for (let i = 0; i < padded.length; i += 4) {
        const tr = document.createElement('tr');
        for (let j = 0; j < 4; j++) {
          const td = document.createElement('td');
          td.innerHTML = padded[i + j] ? formatBidCall(padded[i + j]) : '—';
          tr.append(td);
        }
        tbody.append(tr);
      }
    }
    tbl.append(tbody);
    return tbl;
  }

  const openScore = () => openPaperPadOverlay(renderBridgeTPad({
    state: st, scores: view.scores || {}, seats, mySeatId: me, isFinished: Boolean(view.finished),
  }), ctx.previousGames);
  ctx.setScoreSheet?.(openScore);
  if (ctx.setTableMenuContent) {
    const auction = document.createElement('details');
    const title = document.createElement('summary');
    title.textContent = 'Auction';
    auction.append(title, buildAuction());
    const tools = [auction];
    if (st.pending_undo) {
      const note = document.createElement('p');
      note.textContent = seatName(seats, st.pending_undo.proposer) + ' asked to take back the last play.';
      tools.push(note);
    }
    for (const [action, label] of [['propose_undo', 'Ask for a takeback'], ['approve_undo', 'Agree to takeback'], ['reject_undo', 'Keep the play']]) {
      if (!getAllowed(view, action)) continue;
      const button = document.createElement('button');
      button.className = 'plain';
      button.textContent = label;
      button.onclick = () => sendAction({ action });
      tools.push(button);
    }
    ctx.setTableMenuContent('This deal', tools);
  }

  // Peeking-Edge Bridge T-Mark Score Sheet (hidden when full T-Pad is already visible!)
  if (!scoring) {
    const { weTotal, theyTotal } = bridgeSideTotals(st, view.scores || {}, me);
    root.append(renderPeekingScoreEdge({
      mode: 'bridge',
      weScore: weTotal,
      theyScore: theyTotal,
      onClick: openScore,
    }));
  }

  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  if (!dummyCols.length || view.phase !== 'play') centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  centerEl.style.gap = '10px';

  if (view.phase === 'auction') {
    const split = document.createElement('div');
    split.className = 'bridge-auction-split';

    const histBox = document.createElement('div');
    histBox.className = 'fch-panel';
    histBox.append(buildAuction());
    split.append(histBox);

    // Bidding Box with ceramic ivory selected level + permanent X / XX slots
    const bidBox = document.createElement('div');
    bidBox.className = 'fch-panel';
    const bidAction = getAllowed(view, 'bid');
    const passAction = getAllowed(view, 'pass');
    const dblAction = getAllowed(view, 'double');
    const rdblAction = getAllowed(view, 'redouble');
    const legalBids = bidAction?.options || [];
    const legalBidSet = new Set(legalBids.map((o) => `${o.level}:${o.strain}`));
    const minLevel = legalBids.length ? Math.min(...legalBids.map((o) => o.level)) : 1;
    if (selectedLevel < minLevel) selectedLevel = minLevel;

    const lvlRow = document.createElement('div');
    lvlRow.className = 'bridge-levels';
    for (let lvl = 1; lvl <= 7; lvl++) {
      const hasLvl = legalBids.some((o) => o.level === lvl);
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn bridge-level-btn' + (selectedLevel === lvl ? ' active' : '');
      b.textContent = String(lvl);
      b.disabled = !hasLvl;
      b.onclick = () => { selectedLevel = lvl; rerender(); };
      lvlRow.append(b);
    }
    bidBox.append(lvlRow);

    const strRow = document.createElement('div');
    strRow.className = 'bridge-strains';
    for (const [strainKey, sym, isRed] of STRAINS) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'bridge-strain-btn' + (isRed ? ' red' : '');
      b.textContent = `${selectedLevel}${sym}`;
      b.disabled = !legalBidSet.has(`${selectedLevel}:${strainKey}`);
      b.onclick = () => sendAction({ action: 'bid', level: selectedLevel, strain: strainKey });
      strRow.append(b);
    }
    bidBox.append(strRow);

    const callRow = document.createElement('div');
    callRow.className = 'bridge-calls-row';

    const passBtn = document.createElement('button');
    passBtn.type = 'button';
    passBtn.className = 'btn';
    passBtn.disabled = !passAction;
    passBtn.textContent = 'Pass';
    passBtn.onclick = () => sendAction({ action: 'pass' });

    const xBtn = document.createElement('button');
    xBtn.type = 'button';
    xBtn.className = 'btn bridge-double';
    xBtn.disabled = !dblAction;
    xBtn.textContent = 'X';
    xBtn.onclick = () => sendAction({ action: 'double' });

    const xxBtn = document.createElement('button');
    xxBtn.type = 'button';
    xxBtn.className = 'btn bridge-redouble';
    xxBtn.disabled = !rdblAction;
    xxBtn.textContent = 'XX';
    xxBtn.onclick = () => sendAction({ action: 'redouble' });

    callRow.append(passBtn, xBtn, xxBtn);
    bidBox.append(callRow);
    split.append(bidBox);
    centerEl.append(split);
  } else if (view.phase === 'play') {
    if (dummyCols.length) {
      centerEl.className = 'bridge-play';
      const dummyWrap = document.createElement('div');
      dummyWrap.className = 'bridge-dummy-wrap' + (canPlayDummy ? ' is-active-hand' : '');
      const dLbl = document.createElement('span');
      dLbl.className = 'bridge-dummy-owner';
      const ownerName = dummySeat === me ? 'Your hand (Dummy)' : `${seatName(seats, dummySeat)} · Dummy`;
      dLbl.textContent = canPlayDummy ? `${seatName(seats, dummySeat)} · Play from dummy` : ownerName;
      dummyWrap.append(dLbl);
      dummyWrap.append(renderBridgeDummyColumns(dummyCols, {
        playableIds: playableSet,
        isDeclarerTurn: canPlayDummy,
        selectedIds: choice.selectedIds,
        onCardClick: choice.onCardClick,
      }));
      centerEl.append(dummyWrap);
    }

    const stage = document.createElement('div');
    stage.className = 'pt-stage bridge-trick-stage';
    const field = document.createElement('div');
    field.className = 'pt-field fch-trick-cascade bridge-trick-cascade';
    field.style.setProperty('--total-slots', '4');
    field.setAttribute('role', 'group');
    field.setAttribute('aria-label', `Trick ${st.trick_number || 1}`);
    const lastTrick = !trick.length && st.last_trick?.plays?.length ? st.last_trick : null;
    if (trick.length) {
      trick.forEach((play, idx) => {
        const slot = document.createElement('div');
        slot.className = 'pt-spot';
        applyTrickCascadeSlot(slot, idx);
        const whoText = play.seat === me ? 'You' : seatName(seats, play.seat);
        const cardEl = renderCardEl(play.card, { compact: true });
        slot.append(cardEl);
        const who = document.createElement('span');
        who.className = 'pt-owner';
        who.textContent = whoText;
        who.title = whoText;
        slot.append(who);
        field.append(slot);
      });
    } else if (lastTrick) {
      // Connected transient residue: completed trick lingers neatly gathered until the next trick leads.
      field.classList.add('is-residue');
      lastTrick.plays.forEach((play, idx) => {
        const slot = document.createElement('div');
        slot.className = 'pt-spot';
        applyTrickCascadeSlot(slot, idx);
        const whoText = play.seat === me ? 'You' : seatName(seats, play.seat);
        const cardEl = renderCardEl(play.card, { compact: true, winner: play.seat === lastTrick.winner });
        slot.append(cardEl);
        const who = document.createElement('span');
        who.className = 'pt-owner';
        who.textContent = whoText;
        who.title = whoText;
        slot.append(who);
        field.append(slot);
      });
      const note = document.createElement('span');
      note.className = 'fch-felt-label bridge-residue-note';
      const wName = lastTrick.winner === me ? 'You' : seatName(seats, lastTrick.winner);
      note.textContent = `Won by ${wName}`;
      stage.append(field, note);
    } else {
      field.innerHTML = `<span class="fch-felt-label">Trick ${st.trick_number || 1}</span>`;
    }
    if (!lastTrick) stage.append(field);
    centerEl.append(stage);
  } else if (view.phase === 'hand_summary' || view.phase === 'game_over') {
    const bd = st.last_breakdown;
    const wrap = document.createElement('div');
    wrap.style.width = '100%';
    wrap.style.maxWidth = '500px';
    wrap.style.display = 'grid';
    wrap.style.gap = '12px';
    wrap.style.justifyItems = 'center';

    if (bd) {
      const hdr = document.createElement('div');
      hdr.style.textAlign = 'center';
      hdr.innerHTML = `
        <h3 style="margin:0;font-family:ui-serif,Georgia,serif">${bd.passed_out ? `Deal ${bd.deal_number} · Passed Out` : `Deal ${bd.deal_number} · ${escapeHtml(contractText)} ${bd.made ? 'Made' : `Down ${bd.undertricks ?? 0}`}`}</h3>
        ${!bd.passed_out ? `<div class="muted" style="font-size:.82rem;margin-top:3px">Declarer won ${bd.declarer_tricks} of 13 tricks</div>` : ''}
      `;
      wrap.append(hdr);
    }

    wrap.append(renderBridgeTPad({
      state: st,
      scores: view.scores || {},
      seats,
      mySeatId: me,
      isFinished: Boolean(view.finished),
    }));

    if (getAllowed(view, 'next_hand')) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary';
      next.style.width = '100%';
      next.textContent = 'Deal Next Deal';
      next.onclick = () => sendAction({ action: 'next_hand' });
      wrap.append(next);
    }
    replayOnTable(wrap, view, ctx);
    centerEl.append(wrap);
  }

  const lastCallBySeat = new Map();
  for (const rec of st.auction?.history || []) {
    const c = rec.call || rec;
    const tag = String(c.call || '').toLowerCase();
    if (tag === 'pass') lastCallBySeat.set(rec.seat, { text: 'Pass', kind: 'subtle' });
    else if (tag === 'double') lastCallBySeat.set(rec.seat, { text: 'X', kind: 'alert' });
    else if (tag === 'redouble') lastCallBySeat.set(rec.seat, { text: 'XX', kind: 'alert' });
    else if (c.level) {
      const sym = c.strain === 'notrump' ? 'NT' : (SUIT_SYMBOLS[c.strain] || c.strain);
      lastCallBySeat.set(rec.seat, { text: `${c.level}${sym}`, kind: 'brass' });
    }
  }

  const table = renderParlorTable({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
    centerEl,
    seatProps: (seat) => {
      const isTurn = actor === seat.id;
      const isDummy = dummySeat === seat.id && st.dummy_exposed;
      const comp = seatCompass.get(seat.id) || '';
      let calloutText = '';
      let calloutKind = 'brass';
      if (view.phase === 'auction') {
        const lc = lastCallBySeat.get(seat.id);
        if (lc) { calloutText = lc.text; calloutKind = lc.kind; }
      } else if (declarerSeat === seat.id && contractObj) {
        calloutText = contractShort;
      }
      return {
        isTurn,
        turnLabel: fromDummy ? 'PLAYS DUMMY' : (view.phase === 'auction' ? 'BIDDING' : 'PLAYING'),
        isDealer: st.dealer === seat.id,
        statText: isDummy ? `${comp} · Dummy` : comp,
        cardCount: isDummy ? null : (handCounts[seat.id] ?? 0),
        calloutText,
        calloutKind,
      };
    },
  });
  root.append(table);

  const iAmExposedDummy = view.phase === 'play' && dummySeat === me && Boolean(st.dummy_exposed);
  const fanEl = !iAmExposedDummy && orderedHand.length
    ? renderHeldFan(orderedHand, {
        prefs,
        playableIds: canPlayOwn ? playableSet : null,
        selectedIds: choice.selectedIds,
        dimNonPlayable: canPlayOwn || canPlayDummy,
        onCardClick: canPlayOwn ? choice.onCardClick : null,
      })
    : null;

  const myCall = view.phase === 'auction' ? lastCallBySeat.get(me) : null;
  root.append(renderPlayerDock({
    mySeatId: me,
    myName: `${seatName(seats, me)} (${myCompass})`,
    video,
    isTurn: actor === me,
    turnLabel: fromDummy ? 'PLAY DUMMY' : view.phase === 'auction' ? 'YOUR BID' : 'YOUR TURN',
    isDealer: st.dealer === me,
    statText: iAmExposedDummy ? 'Dummy · Partner plays your hand' : `${orderedHand.length} cards`,
    calloutText: myCall?.text || '',
    calloutKind: myCall?.kind || 'brass',
    fanEl,
    utilityEl: iAmExposedDummy ? null : choice.button,
    prefs,
  }));
}
