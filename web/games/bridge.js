import {
  SUIT_SYMBOLS,
  orderBridgeHand,
  bridgeDummyColumns,
  renderCardEl,
  renderHeldFan,
  renderBridgeDummyColumns,
  renderParlorTable,
  renderPlayerDock,
  seatName,
  renderBridgeTPad,
  openPaperPadOverlay,
  escapeHtml,
} from './common.js';

let selectedLevel = 1;
let inspectedCardId = null;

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

const COMPASS_ORDER = ['N', 'E', 'S', 'W'];

function renderVulnerabilityCompass(vul, myCompass = 'S') {
  const ns = Boolean(vul?.ns);
  const ew = Boolean(vul?.ew);
  const myIdx = Math.max(0, COMPASS_ORDER.indexOf(myCompass));
  const bot = COMPASS_ORDER[myIdx];
  const left = COMPASS_ORDER[(myIdx + 1) % 4];
  const top = COMPASS_ORDER[(myIdx + 2) % 4];
  const right = COMPASS_ORDER[(myIdx + 3) % 4];
  const isVul = (c) => ((c === 'N' || c === 'S') ? ns : ew);
  const vulText = ns && ew ? 'All Vul' : (ns ? 'NS Vul' : (ew ? 'EW Vul' : 'None Vul'));

  const wrap = document.createElement('div');
  wrap.className = 'bridge-vul-wrap';
  const box = document.createElement('div');
  box.className = 'bridge-vul-compass';
  box.title = `${vulText} (Bottom: ${bot})`;
  box.innerHTML = `
    <span class="vn${isVul(top) ? ' vul' : ''}">${top}</span>
    <span class="vs${isVul(bot) ? ' vul' : ''}">${bot}</span>
    <span class="vw${isVul(left) ? ' vul' : ''}">${left}</span>
    <span class="ve${isVul(right) ? ' vul' : ''}">${right}</span>
  `;
  const cap = document.createElement('span');
  cap.className = 'bridge-vul-caption';
  cap.textContent = vulText;
  wrap.append(box, cap);
  return wrap;
}

export function renderBridge(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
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
  const turnHandSeat = (view.phase === 'play' && st.turn_hand_seat) ? st.turn_hand_seat : activeSeats[0];
  const isMySelfTurn = turnHandSeat === me;
  const orderedSeats = st.seats || seats.map((s) => s.id);
  const handCounts = st.hand_counts || {};

  const seatCompass = new Map();
  for (const [comp, sid] of Object.entries(st.compass_seats || {})) {
    seatCompass.set(sid, COMPASS_SHORT[comp.toLowerCase()] || comp.toUpperCase());
  }

  root.replaceChildren();

  // Compact context bar (ZERO gold; red suit colored crimson!)
  const myCompass = seatCompass.get(me) || 'S';
  const contractShort = contractObj
    ? `${contractObj.level}${contractObj.strain === 'notrump' ? 'NT' : (SUIT_SYMBOLS[contractObj.strain] || contractObj.strain)}${contractObj.doubling === 'redoubled' ? 'XX' : contractObj.doubling === 'doubled' ? 'X' : ''}`
    : '';
  const isRedContract = contractObj && (contractObj.strain === 'hearts' || contractObj.strain === 'diamonds');
  const contractText = contractObj
    ? `${contractShort} by ${declarerSeat === me ? 'You' : seatName(seats, declarerSeat)}`
    : `Deal ${st.deal_number || 1}`;
  const ctxBar = document.createElement('div');
  ctxBar.className = 'fch-context-bar';
  if (contractObj) {
    ctxBar.innerHTML = `
      <span><strong style="color:${isRedContract ? '#f58890' : 'var(--text)'}">${escapeHtml(contractShort)}</strong> by ${escapeHtml(declarerSeat === me ? 'You' : seatName(seats, declarerSeat))}</span>
      <span class="muted">·</span>
      <span>Tricks NS ${tricksWon.ns ?? tricksWon.NS ?? 0} / EW ${tricksWon.ew ?? tricksWon.EW ?? 0}</span>
    `;
  } else {
    ctxBar.innerHTML = `
      <strong>Deal ${st.deal_number || 1}</strong>
      <span class="muted">·</span>
      <span>Tricks NS ${tricksWon.ns ?? tricksWon.NS ?? 0} / EW ${tricksWon.ew ?? tricksWon.EW ?? 0}</span>
    `;
  }
  const scorePadBtn = document.createElement('button');
  scorePadBtn.type = 'button';
  scorePadBtn.className = 'pill';
  scorePadBtn.textContent = 'Score Pad';
  scorePadBtn.onclick = () => openPaperPadOverlay(renderBridgeTPad({
    state: st,
    scores: view.scores || {},
    seats,
    mySeatId: me,
    isFinished: Boolean(view.finished),
  }));
  ctxBar.append(scorePadBtn);
  root.append(ctxBar);

  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  centerEl.style.gap = '10px';

  if (view.phase === 'auction') {
    const split = document.createElement('div');
    split.className = 'bridge-auction-split';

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
    if (!padded.length) {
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
    histBox.append(tbl);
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
    const playAction = getAllowed(view, 'play_card');
    const playableSet = new Set(playAction?.playable_card_ids || []);
    const playFromSeat = playAction?.from_seat;

    if (dummyCols.length) {
      centerEl.append(renderBridgeDummyColumns(dummyCols, {
        playableIds: playableSet,
        isDeclarerTurn: playFromSeat === dummySeat,
        onCardClick: (card) => sendAction({ action: 'play_card', card_id: card.id }),
      }));
    }

    const arena = document.createElement('div');
    arena.className = 'fch-trick-arena';
    if (!trick.length) {
      arena.innerHTML = `<span class="fch-felt-label">Trick ${st.trick_number || 1}</span>`;
    } else {
      for (const play of trick) {
        const slot = document.createElement('div');
        slot.className = 'fch-trick-slot';
        slot.append(renderCardEl(play.card, { compact: true }));
        const who = document.createElement('span');
        who.className = 'fch-trick-who';
        who.textContent = play.seat === me ? 'You' : seatName(seats, play.seat);
        slot.append(who);
        arena.append(slot);
      }
    }
    centerEl.append(arena);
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
      const isTurn = turnHandSeat === seat.id;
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
        turnLabel: isDummy && st.controlling_seat === me ? 'PLAY DUMMY' : (view.phase === 'auction' ? 'BIDDING' : 'PLAYING'),
        isDealer: st.dealer === seat.id,
        statText: isDummy ? `${comp} · Dummy` : comp,
        cardCount: isDummy ? null : (handCounts[seat.id] ?? 0),
        calloutText,
        calloutKind,
      };
    },
  });
  root.append(table);

  // Bottom Player Dock: Symmetric 4:3 Self-Chair + Single-Row 13-Card Void-Aware Fan + Vulnerability Compass
  const playAction = getAllowed(view, 'play_card');
  const canPlayOwn = view.phase === 'play' && playAction?.from_seat === me;
  const isControllingDummyNow = view.phase === 'play' && playAction?.from_seat === dummySeat && dummySeat !== me;
  const ownPlayableSet = new Set(canPlayOwn ? (playAction?.playable_card_ids || []) : []);

  const fanEl = orderedHand.length
    ? renderHeldFan(orderedHand, {
        prefs,
        playableIds: canPlayOwn ? ownPlayableSet : null,
        selectedIds: inspectedCardId ? new Set([inspectedCardId]) : null,
        dimNonPlayable: canPlayOwn || isControllingDummyNow,
        onCardClick: (card) => {
          if (canPlayOwn && ownPlayableSet.has(card.id)) {
            inspectedCardId = null;
            sendAction({ action: 'play_card', card_id: card.id });
          } else {
            inspectedCardId = inspectedCardId === card.id ? null : card.id;
            rerender();
          }
        },
      })
    : null;

  const myCall = view.phase === 'auction' ? lastCallBySeat.get(me) : null;
  root.append(renderPlayerDock({
    mySeatId: me,
    myName: `${seatName(seats, me)} (${myCompass})`,
    video,
    isTurn: isMySelfTurn,
    turnLabel: view.phase === 'auction' ? 'YOUR BID' : 'YOUR TURN',
    isDealer: st.dealer === me,
    statText: `${orderedHand.length} cards`,
    calloutText: myCall?.text || '',
    calloutKind: myCall?.kind || 'brass',
    fanEl,
    utilityEl: renderVulnerabilityCompass(st.vulnerability, myCompass),
    prefs,
  }));
}
