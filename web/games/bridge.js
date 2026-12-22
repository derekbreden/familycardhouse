import {
  SUIT_SYMBOLS,
  orderBridgeHand,
  bridgeDummyColumns,
  renderCardEl,
} from './cards.js';
import {
  renderHeldFan,
  createCardChoice,
  bindRootClear,
  renderBridgeDummyColumns,
  captureCardPositions,
  animateCardFlight,
  animateHandReflow,
} from './hand.js';
import {
  renderBridgeTPad,
  renderPeekingScoreEdge,
  openBridgeTPadOverlay,
  replayOnTable,
} from './scorepad.js';
import {
  seatName,
  cleanSeatLabel,
  applyTrickCascadeSlot,
  escapeHtml,
  getRootState,
  lockActionButtons,
  mountTableScaffold,
} from './table.js';

const STRAINS = [
  ['clubs', '♣', false],
  ['diamonds', '♦', true],
  ['hearts', '♥', true],
  ['spades', '♠', false],
  ['notrump', 'NT', false],
];

const COMPASS_SHORT = { north: 'N', east: 'E', south: 'S', west: 'W' };

function bridgeStateFor(root) {
  return getRootState(root, () => ({
    selectedLevel: 1,
    lastDealKey: '',
    lastTurnKey: '',
    lastVersion: -1,
    reviewingLastTrick: false,
    claimOpen: false,
    claimTricks: null,
  }), 'bridge');
}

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
  const cs = st.compass_seats || {};
  const nsSeats = partnerships.NS || [cs.north || cs.N || 'North', cs.south || cs.S || 'South'];
  const ewSeats = partnerships.EW || [cs.east || cs.E || 'East', cs.west || cs.W || 'West'];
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

function renderTrickReviewStrip(lastTrick, seats, me) {
  const box = document.createElement('div');
  box.className = 'bridge-last-trick-review';
  const wName = lastTrick.winner === me ? 'You' : seatName(seats, lastTrick.winner);
  const head = document.createElement('div');
  head.className = 'bridge-last-trick-head';
  head.innerHTML = `<span>Trick ${lastTrick.number ?? ''}</span><span>Won by <strong>${escapeHtml(wName)}</strong></span>`;
  box.append(head);
  const row = document.createElement('div');
  row.className = 'fch-row bridge-last-trick-cards';
  for (const play of lastTrick.plays || []) {
    const slot = document.createElement('div');
    slot.className = 'fch-trick-slot';
    slot.append(renderCardEl(play.card, { compact: true, winner: play.seat === lastTrick.winner }));
    const who = document.createElement('span');
    who.className = 'fch-felt-label';
    who.textContent = play.seat === me ? 'You' : cleanSeatLabel(seats, play.seat, me);
    slot.append(who);
    row.append(slot);
  }
  box.append(row);
  return box;
}

export function renderBridge(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const bState = bridgeStateFor(root);
  const dealKey = `${me}:${st.deal_number || 1}`;
  const contractObj = st.contract || null;
  const declarerSeat = contractObj?.declarer || st.declarer;
  const dummySeat = contractObj?.dummy || st.dummy_seat;
  const actor = view.phase === 'play' ? st.controlling_seat : activeSeats.length === 1 ? activeSeats[0] : null;
  const auctionHistory = st.auction?.history || [];
  const turnKey = `${dealKey}:${view.phase}:${auctionHistory.length}:${actor || ''}`;

  const sameDeal = !ctx.newGame && dealKey === bState.lastDealKey;
  const versionChanged = bState.lastVersion !== view.version;
  const prevPositions = sameDeal && versionChanged ? captureCardPositions(root) : new Map();

  if (ctx.newGame || dealKey !== bState.lastDealKey) {
    bState.lastDealKey = dealKey;
    bState.lastTurnKey = turnKey;
    bState.selectedLevel = 1;
    bState.reviewingLastTrick = false;
    bState.claimOpen = false;
    bState.claimTricks = null;
  } else if (turnKey !== bState.lastTurnKey) {
    bState.lastTurnKey = turnKey;
    bState.selectedLevel = 1;
  }
  if (view.phase !== 'play' || st.pending_claim) {
    bState.claimOpen = false;
  }
  if (view.phase !== 'play') {
    bState.reviewingLastTrick = false;
  }
  bState.lastVersion = view.version;

  const trumpStrain = contractObj?.strain && contractObj.strain !== 'notrump' ? contractObj.strain : null;
  const ownHand = st.your_hand || st.hand || [];
  const orderedHand = orderBridgeHand(ownHand, { trumpSuit: view.phase === 'play' ? trumpStrain : null });
  const dummyCols = st.dummy_exposed && st.dummy_hand?.length
    ? bridgeDummyColumns(st.dummy_hand, { trumpSuit: trumpStrain })
    : [];
  const trick = st.current_trick || [];
  const tricksWon = st.tricks_won || {};
  const playAction = view.phase === 'play' && actor === me ? getAllowed(view, 'play_card') : null;
  const fromDummy = st.dummy_exposed && st.turn_hand_seat === dummySeat;
  const canPlayDummy = Boolean(fromDummy && playAction?.from_seat === dummySeat);
  const canPlayOwn = Boolean(playAction?.from_seat === me);
  const playableSet = new Set(playAction?.playable_card_ids || []);
  const choice = createCardChoice(
    root,
    view,
    ctx,
    canPlayDummy ? (st.dummy_hand || []) : ownHand,
    playableSet,
    { showFallbackButton: false },
  );
  const orderedSeats = st.seats || seats.map((s) => s.id);
  const handCounts = st.hand_counts || {};

  const proposeClaimAction = getAllowed(view, 'propose_claim');
  const maxClaimTricks = proposeClaimAction?.max_tricks ?? view.legal_actions?.max_claim_tricks ?? 0;

  const seatCompass = new Map();
  for (const [comp, sid] of Object.entries(st.compass_seats || {})) {
    seatCompass.set(sid, COMPASS_SHORT[comp.toLowerCase()] || comp.toUpperCase());
  }

  const sendLocked = (container, payload) => {
    lockActionButtons(container);
    sendAction(payload);
  };

  const myCompass = seatCompass.get(me) || 'S';
  const rosterKey = JSON.stringify([me, orderedSeats]);
  const sc = mountTableScaffold(root, 'bridge', ({ parlor, dock }) => {
    const p = parlor({
      seats,
      orderedSeatIds: orderedSeats,
      mySeatId: me,
      onlineSeatIds,
      video,
    });
    const d = dock({
      mySeatId: me,
      myName: `${seatName(seats, me)} (${myCompass})`,
      video,
      prefs,
      extraClass: 'bridge-dock',
    });
    return { nodes: [p.table, d.dock], anchor: p.table, parlor: p, dock: d };
  }, { key: rosterKey, reset: Boolean(ctx.newGame) });

  const scoring = view.phase === 'hand_summary' || view.phase === 'game_over' || Boolean(view.finished);
  const vulText = vulnerabilityLabel(st.vulnerability);
  const contractShort = contractObj
    ? `${contractObj.level}${contractObj.strain === 'notrump' ? 'NT' : (SUIT_SYMBOLS[contractObj.strain] || contractObj.strain)}${contractObj.doubling === 'redoubled' ? 'XX' : contractObj.doubling === 'doubled' ? 'X' : ''}`
    : '';
  const isRedContract = contractObj && (contractObj.strain === 'hearts' || contractObj.strain === 'diamonds');
  const contractText = contractObj
    ? `${contractShort} by ${declarerSeat === me ? 'You' : seatName(seats, declarerSeat)}`
    : '';

  let ctxBar = null;
  if (view.phase === 'play' && contractObj) {
    ctxBar = document.createElement('div');
    ctxBar.className = 'fch-context-bar';
    ctxBar.innerHTML = `
      <span><strong style="color:${isRedContract ? '#f58890' : 'var(--text)'}">${escapeHtml(contractShort)}</strong> by ${escapeHtml(declarerSeat === me ? 'You' : seatName(seats, declarerSeat))}</span>
      <span class="muted">·</span>
      <span>Tricks NS ${tricksWon.ns ?? tricksWon.NS ?? 0} / EW ${tricksWon.ew ?? tricksWon.EW ?? 0}</span>
      ${vulText ? `<span class="muted">·</span><span class="bridge-vul-note">${escapeHtml(vulText)}</span>` : ''}
    `;
  } else if (view.phase === 'auction' && vulText) {
    ctxBar = document.createElement('div');
    ctxBar.className = 'fch-context-bar';
    ctxBar.innerHTML = `<span class="bridge-vul-note">${escapeHtml(vulText)}</span>`;
  }
  sc.syncSlot('contextBar', ctxBar, sc.getSlot('scorePeek') || sc.parlor.table);

  function buildAuction() {
    const cols = ['north', 'east', 'south', 'west'];
    const dealerIdx = Math.max(0, cols.findIndex((c) => st.compass_seats?.[c] === st.dealer));
    const history = auctionHistory;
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

  const openScore = () => openBridgeTPadOverlay({
    state: st, scores: view.scores || {}, seats, mySeatId: me, isFinished: Boolean(view.finished),
  }, ctx.previousGames);
  ctx.setScoreSheet?.(openScore);

  if (ctx.setTableMenuContent) {
    const auction = document.createElement('details');
    const title = document.createElement('summary');
    title.textContent = 'Auction';
    auction.append(title, buildAuction());
    const tools = [auction];

    if (st.last_trick?.plays?.length) {
      const lastTrickDet = document.createElement('details');
      const ltSum = document.createElement('summary');
      ltSum.textContent = `Last trick (#${st.last_trick.number ?? ''})`;
      lastTrickDet.append(ltSum, renderTrickReviewStrip(st.last_trick, seats, me));
      tools.push(lastTrickDet);
    }

    if (st.pending_undo) {
      const note = document.createElement('p');
      note.textContent = `${st.pending_undo.proposer === me ? 'You' : seatName(seats, st.pending_undo.proposer)} asked to take back the last play.`;
      tools.push(note);
    }
    for (const [action, label] of [['propose_undo', 'Ask for a takeback'], ['approve_undo', 'Agree to takeback'], ['reject_undo', 'Keep the play']]) {
      if (!getAllowed(view, action)) continue;
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'plain';
      button.textContent = label;
      button.onclick = () => sendLocked(button, { action });
      tools.push(button);
    }
    ctx.setTableMenuContent('This deal', tools);
  }

  if (!scoring) {
    const { weTotal, theyTotal } = bridgeSideTotals(st, view.scores || {}, me);
    sc.syncSlot('scorePeek', renderPeekingScoreEdge({
      mode: 'bridge',
      weScore: weTotal,
      theyScore: theyTotal,
      onClick: openScore,
    }), sc.parlor.table);
  } else {
    sc.syncSlot('scorePeek', null, sc.parlor.table);
  }

  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  if (!dummyCols.length || view.phase !== 'play') centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  centerEl.style.gap = '10px';

  // Tabletop banners for pending_claim and pending_undo (never hidden only inside Table Menu)
  const tabletopBanners = [];
  if (st.pending_claim && view.phase === 'play') {
    const claim = st.pending_claim;
    const banner = document.createElement('div');
    banner.className = 'fch-panel bridge-table-banner bridge-claim-banner';
    const who = claim.proposer === me ? 'You' : seatName(seats, claim.proposer);
    const rem = claim.remaining_tricks ?? 0;
    const trk = claim.tricks_claimed ?? 0;
    const accCount = (claim.acceptances || []).length;
    const noteHtml = claim.note ? `<div class="muted bridge-banner-note">“${escapeHtml(claim.note)}”</div>` : '';
    const statusHtml = accCount > 0 ? `<div class="muted bridge-banner-sub">${accCount} of 2 opponents accepted</div>` : '';
    banner.innerHTML = `
      <div class="bridge-banner-copy">
        <strong>${escapeHtml(who)} claimed ${trk} of the remaining ${rem} ${rem === 1 ? 'trick' : 'tricks'}</strong>
        ${noteHtml}
        ${statusHtml}
      </div>
    `;
    const btnRow = document.createElement('div');
    btnRow.className = 'fch-row bridge-banner-actions';
    if (getAllowed(view, 'accept_claim')) {
      const acc = document.createElement('button');
      acc.type = 'button';
      acc.className = 'btn primary';
      acc.textContent = 'Accept claim';
      acc.onclick = () => sendLocked(btnRow, { action: 'accept_claim' });
      btnRow.append(acc);
    }
    if (getAllowed(view, 'reject_claim')) {
      const rej = document.createElement('button');
      rej.type = 'button';
      rej.className = 'btn subtle';
      rej.textContent = claim.proposer === me ? 'Cancel claim' : 'Reject';
      rej.onclick = () => sendLocked(btnRow, { action: 'reject_claim' });
      btnRow.append(rej);
    }
    if (btnRow.childNodes.length) banner.append(btnRow);
    tabletopBanners.push(banner);
  }

  if (st.pending_undo) {
    const prop = st.pending_undo;
    const banner = document.createElement('div');
    banner.className = 'fch-panel bridge-table-banner bridge-undo-banner';
    const who = prop.proposer === me ? 'You' : seatName(seats, prop.proposer);
    banner.innerHTML = `
      <div class="bridge-banner-copy">
        <strong>${escapeHtml(who)} asked to take back the last play</strong>
      </div>
    `;
    const btnRow = document.createElement('div');
    btnRow.className = 'fch-row bridge-banner-actions';
    if (getAllowed(view, 'approve_undo')) {
      const acc = document.createElement('button');
      acc.type = 'button';
      acc.className = 'btn primary';
      acc.textContent = 'Agree to takeback';
      acc.onclick = () => sendLocked(btnRow, { action: 'approve_undo' });
      btnRow.append(acc);
    }
    if (getAllowed(view, 'reject_undo')) {
      const rej = document.createElement('button');
      rej.type = 'button';
      rej.className = 'btn subtle';
      rej.textContent = prop.proposer === me ? 'Cancel takeback' : 'Keep the play';
      rej.onclick = () => sendLocked(btnRow, { action: 'reject_undo' });
      btnRow.append(rej);
    }
    if (btnRow.childNodes.length) banner.append(btnRow);
    tabletopBanners.push(banner);
  }

  if (view.phase === 'auction') {
    for (const banner of tabletopBanners) centerEl.append(banner);

    const split = document.createElement('div');
    split.className = 'bridge-auction-split';

    const histBox = document.createElement('div');
    histBox.className = 'fch-panel';
    histBox.append(buildAuction());
    split.append(histBox);

    const bidBox = document.createElement('div');
    bidBox.className = 'fch-panel';
    const bidAction = getAllowed(view, 'bid');
    const passAction = getAllowed(view, 'pass');
    const dblAction = getAllowed(view, 'double');
    const rdblAction = getAllowed(view, 'redouble');
    const isMyTurn = actor === me;
    const legalBids = bidAction?.options || [];
    const legalBidSet = new Set(legalBids.map((o) => `${o.level}:${o.strain}`));
    const minLevel = legalBids.length ? Math.min(...legalBids.map((o) => o.level)) : 1;
    if (bState.selectedLevel < minLevel || !legalBids.some((o) => o.level === bState.selectedLevel)) {
      bState.selectedLevel = minLevel;
    }

    const levelBtns = [];
    const strainBtns = [];
    const syncAuctionPickerInPlace = () => {
      for (const { lvl, btn, hasLvl } of levelBtns) {
        const active = isMyTurn && hasLvl && bState.selectedLevel === lvl;
        btn.classList.toggle('active', active);
        btn.setAttribute('aria-pressed', String(active));
      }
      for (const { strainKey, sym, btn } of strainBtns) {
        btn.textContent = `${bState.selectedLevel}${sym}`;
        btn.disabled = !legalBidSet.has(`${bState.selectedLevel}:${strainKey}`);
      }
    };

    const lvlRow = document.createElement('div');
    lvlRow.className = 'bridge-levels';
    for (let lvl = 1; lvl <= 7; lvl++) {
      const hasLvl = legalBids.some((o) => o.level === lvl);
      const active = isMyTurn && hasLvl && bState.selectedLevel === lvl;
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn bridge-level-btn' + (active ? ' active' : '');
      b.setAttribute('aria-pressed', String(active));
      b.textContent = String(lvl);
      b.disabled = !hasLvl;
      b.onclick = () => {
        if (!hasLvl) return;
        bState.selectedLevel = lvl;
        syncAuctionPickerInPlace();
      };
      levelBtns.push({ lvl, btn: b, hasLvl });
      lvlRow.append(b);
    }
    bidBox.append(lvlRow);

    const strRow = document.createElement('div');
    strRow.className = 'bridge-strains';
    for (const [strainKey, sym, isRed] of STRAINS) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'bridge-strain-btn' + (isRed ? ' red' : '');
      b.textContent = `${bState.selectedLevel}${sym}`;
      b.disabled = !legalBidSet.has(`${bState.selectedLevel}:${strainKey}`);
      b.onclick = () => sendLocked(bidBox, { action: 'bid', level: bState.selectedLevel, strain: strainKey });
      strainBtns.push({ strainKey, sym, btn: b });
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
    passBtn.onclick = () => sendLocked(bidBox, { action: 'pass' });

    const xBtn = document.createElement('button');
    xBtn.type = 'button';
    xBtn.className = 'btn bridge-double';
    xBtn.disabled = !dblAction;
    xBtn.textContent = 'X';
    xBtn.onclick = () => sendLocked(bidBox, { action: 'double' });

    const xxBtn = document.createElement('button');
    xxBtn.type = 'button';
    xxBtn.className = 'btn bridge-redouble';
    xxBtn.disabled = !rdblAction;
    xxBtn.textContent = 'XX';
    xxBtn.onclick = () => sendLocked(bidBox, { action: 'redouble' });

    callRow.append(passBtn, xBtn, xxBtn);
    bidBox.append(callRow);
    split.append(bidBox);
    centerEl.append(split);
  } else if (view.phase === 'play') {
    for (const banner of tabletopBanners) centerEl.append(banner);

    if (dummyCols.length) {
      centerEl.className = 'bridge-play';
      const dummyWrap = document.createElement('div');
      dummyWrap.className = 'bridge-dummy-wrap' + (canPlayDummy ? ' is-active-hand' : '');
      const dLbl = document.createElement('span');
      dLbl.className = 'bridge-dummy-owner';
      const ownerName = dummySeat === me ? 'Your hand (Dummy)' : `${seatName(seats, dummySeat)} · Dummy`;
      dLbl.textContent = canPlayDummy ? `${seatName(seats, dummySeat)} · Play from dummy` : ownerName;
      dummyWrap.append(dLbl);

      const dummyEl = renderBridgeDummyColumns(dummyCols, {
        playableIds: playableSet,
        isDeclarerTurn: canPlayDummy,
        selectedIds: choice.selectedIds,
        choice: canPlayDummy ? choice : null,
      });
      dummyEl.classList.add('fch-hand-focus');
      // Use Pitch warm-paper waiting shade instead of grey .dimmed on unplayable dummy cards
      for (const dimCard of dummyEl.querySelectorAll('.fch-card.dimmed')) {
        dimCard.classList.remove('dimmed');
      }
      dummyWrap.append(dummyEl);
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
      note.textContent = `Trick ${lastTrick.number ?? ''} · Won by ${wName}`;
      stage.append(field, note);
    } else {
      field.innerHTML = `<span class="fch-felt-label">Trick ${st.trick_number || 1}</span>`;
    }
    if (!lastTrick) stage.append(field);

    // Quiet tabletop utility links below trick stage: Last trick review + Claim remaining for declarer
    // Patched cleanly in place so local toggles never tear down dummyEl or fanEl!
    const showLastTrickBtn = Boolean(trick.length && st.last_trick?.plays?.length);
    const showClaimControl = Boolean(!st.pending_claim && st.dummy_exposed && maxClaimTricks > 0 && declarerSeat === me);
    const lastTrickSlot = document.createElement('div');
    lastTrickSlot.style.display = 'contents';
    let syncLastTrickInPlace = null;
    let syncClaimInPlace = null;

    if (showLastTrickBtn || showClaimControl) {
      const quietBar = document.createElement('div');
      quietBar.className = 'fch-row bridge-quiet-bar';
      if (showLastTrickBtn) {
        const ltBtn = document.createElement('button');
        ltBtn.type = 'button';
        ltBtn.className = 'pill bridge-quiet-btn';
        syncLastTrickInPlace = () => {
          ltBtn.setAttribute('aria-pressed', String(bState.reviewingLastTrick));
          ltBtn.textContent = bState.reviewingLastTrick ? 'Hide last trick' : 'Last trick';
          if (bState.reviewingLastTrick && trick.length && st.last_trick?.plays?.length) {
            lastTrickSlot.replaceChildren(renderTrickReviewStrip(st.last_trick, seats, me));
          } else {
            lastTrickSlot.replaceChildren();
          }
        };
        ltBtn.onclick = () => {
          bState.reviewingLastTrick = !bState.reviewingLastTrick;
          syncLastTrickInPlace();
        };
        quietBar.append(ltBtn);
      }
      if (showClaimControl) {
        const claimSlot = document.createElement('div');
        claimSlot.style.display = 'contents';
        syncClaimInPlace = () => {
          if (!bState.claimOpen) {
            const clBtn = document.createElement('button');
            clBtn.type = 'button';
            clBtn.className = 'pill bridge-quiet-btn';
            clBtn.textContent = 'Claim remaining';
            clBtn.onclick = () => {
              bState.claimOpen = true;
              bState.claimTricks = maxClaimTricks;
              syncClaimInPlace();
            };
            claimSlot.replaceChildren(clBtn);
            return;
          }
          bState.claimTricks = Math.max(0, Math.min(maxClaimTricks, bState.claimTricks ?? maxClaimTricks));
          const claimRow = document.createElement('div');
          claimRow.className = 'fch-row bridge-claim-picker';
          const dec = document.createElement('button');
          dec.type = 'button';
          dec.className = 'btn subtle bridge-claim-step';
          dec.textContent = '−';
          dec.setAttribute('aria-label', 'Fewer claimed tricks');

          const inc = document.createElement('button');
          inc.type = 'button';
          inc.className = 'btn subtle bridge-claim-step';
          inc.textContent = '+';
          inc.setAttribute('aria-label', 'More claimed tricks');

          const submit = document.createElement('button');
          submit.type = 'button';
          submit.className = 'btn primary';

          const syncStepper = () => {
            const cur = Math.max(0, Math.min(maxClaimTricks, bState.claimTricks ?? maxClaimTricks));
            bState.claimTricks = cur;
            dec.disabled = cur <= 0;
            inc.disabled = cur >= maxClaimTricks;
            submit.textContent = `Claim ${cur} of ${maxClaimTricks}`;
          };

          dec.onclick = () => {
            bState.claimTricks = Math.max(0, (bState.claimTricks ?? maxClaimTricks) - 1);
            syncStepper();
          };
          inc.onclick = () => {
            bState.claimTricks = Math.min(maxClaimTricks, (bState.claimTricks ?? maxClaimTricks) + 1);
            syncStepper();
          };
          submit.onclick = () => {
            const tricks = Math.max(0, Math.min(maxClaimTricks, bState.claimTricks ?? maxClaimTricks));
            bState.claimOpen = false;
            sendLocked(claimRow, { action: 'propose_claim', tricks });
          };

          const cancel = document.createElement('button');
          cancel.type = 'button';
          cancel.className = 'btn subtle';
          cancel.textContent = 'Cancel';
          cancel.onclick = () => {
            bState.claimOpen = false;
            syncClaimInPlace();
          };

          syncStepper();
          claimRow.append(dec, submit, inc, cancel);
          claimSlot.replaceChildren(claimRow);
        };
        syncClaimInPlace();
        quietBar.append(claimSlot);
      }
      stage.append(quietBar);
    }

    syncLastTrickInPlace?.();
    stage.append(lastTrickSlot);
    sc.syncBridgeLocal = { syncLastTrickInPlace, syncClaimInPlace };

    centerEl.append(stage);
  } else if (view.phase === 'hand_summary' || view.phase === 'game_over') {
    const bd = st.last_breakdown;
    const wrap = document.createElement('div');
    wrap.style.width = '100%';
    wrap.style.maxWidth = '500px';
    wrap.style.display = 'grid';
    wrap.style.gap = '12px';
    wrap.style.justifyItems = 'center';

    // Trick 13 persistence: keep the closing trick readable above the deal score sheet
    if (st.last_trick?.plays?.length && !bd?.passed_out && !bd?.claimed) {
      wrap.append(renderTrickReviewStrip(st.last_trick, seats, me));
    }

    if (bd) {
      const hdr = document.createElement('div');
      hdr.style.textAlign = 'center';
      hdr.innerHTML = `
        <h3 style="margin:0;font-family:ui-serif,Georgia,serif">${bd.passed_out ? `Deal ${bd.deal_number} · Passed Out` : `Deal ${bd.deal_number} · ${escapeHtml(contractText)} ${bd.made ? 'Made' : `Down ${bd.undertricks ?? 0}`}`}</h3>
        ${!bd.passed_out ? `<div class="muted" style="font-size:.82rem;margin-top:3px">Declarer won ${bd.declarer_tricks} of 13 tricks${bd.claimed ? ' (claimed)' : ''}</div>` : ''}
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
      next.onclick = () => sendLocked(next, { action: 'next_hand' });
      wrap.append(next);
    }
    replayOnTable(wrap, view, ctx);
    centerEl.append(wrap);
  }

  const lastCallBySeat = new Map();
  for (const rec of auctionHistory) {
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

  sc.parlor.arenaCenter.replaceChildren(centerEl);
  sc.parlor.patchOpponents({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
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

  const iAmExposedDummy = view.phase === 'play' && dummySeat === me && Boolean(st.dummy_exposed);
  const fanEl = !iAmExposedDummy && orderedHand.length
    ? renderHeldFan(orderedHand, {
        prefs,
        playableIds: canPlayOwn ? playableSet : new Set(),
        selectedIds: canPlayOwn ? choice.selectedIds : null,
        dimNonPlayable: false,
        handFocus: true,
        choice: canPlayOwn ? choice : null,
        onCardClick: null,
      })
    : null;

  if (view.phase === 'play') {
    bindRootClear(root, () => {
      if (choice.getSelectedId() != null) {
        choice.clear();
        return true;
      }
      if (bState.claimOpen) {
        bState.claimOpen = false;
        sc.syncBridgeLocal?.syncClaimInPlace?.();
        return true;
      }
      if (bState.reviewingLastTrick) {
        bState.reviewingLastTrick = false;
        sc.syncBridgeLocal?.syncLastTrickInPlace?.();
        return true;
      }
      return false;
    });
  } else {
    bindRootClear(root, () => false);
  }

  const myCall = view.phase === 'auction' ? lastCallBySeat.get(me) : null;
  sc.dock.dock.classList.toggle('is-dummy-viewer', iAmExposedDummy);
  sc.dock.patchDock({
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
    utilityEl: null,
    prefs,
  });

  // Smooth card flight into the trick + hand reflow on state updates
  if (prevPositions.size > 0 && view.phase === 'play') {
    for (const el of root.querySelectorAll('.bridge-trick-cascade .fch-card[data-card]')) {
      const from = prevPositions.get(String(el.dataset.card));
      if (from) animateCardFlight(el, from, { duration: 320 });
    }
    if (fanEl) animateHandReflow(fanEl, prevPositions, { duration: 240 });
  }
}
