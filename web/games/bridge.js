import { isKeyboardModality } from '../settings.js';
import {
  SUIT_SYMBOLS,
  actionCardHtml,
  cardAccessibleName,
  orderBridgeHand,
  bridgeDummyColumns,
  renderCardEl,
  suitChipHtml,
  withTextPresentation,
} from './cards.js';
import { applyPlayerNameSizing, playerNameHtml } from '../player-name.js';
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
import { mountBetweenHands, cleanupBetweenHands, mountWhileWeVisit } from './between.js';
import {
  seatName,
  cleanSeatLabel,
  applyTrickCascadeSlot,
  escapeHtml,
  getRootState,
  lockActionButtons,
  mountTableScaffold,
  showTableToast,
} from './table.js';

const STRAINS = [
  ['clubs', '♣', false],
  ['diamonds', '♦', true],
  ['hearts', '♥', true],
  ['spades', '♠', false],
  ['notrump', 'NT', false],
];

const COMPASS_SHORT = { north: 'N', east: 'E', south: 'S', west: 'W' };
const COMPASS_FULL = { N: 'North', E: 'East', S: 'South', W: 'West' };

function bridgeStateFor(root) {
  return getRootState(root, () => ({
    selectedLevel: 1,
    lastDealKey: '',
    lastTurnKey: '',
    lastVersion: -1,
    reviewingLastTrick: false,
    claimOpen: false,
    claimTricks: null,
    visitCtrl: null,
  }), 'bridge');
}

function getAllowed(view, name) {
  const allowed = view.legal_actions?.allowed;
  if (!Array.isArray(allowed)) return null;
  return allowed.find((a) => a.action === name) || null;
}

function formatStrainChip(level, strain, { showSuitColor = true, className = '' } = {}) {
  const key = String(strain || '').toLowerCase();
  if (key === 'notrump') {
    const extra = className ? ` ${className}` : '';
    return `<span class="fch-card-token is-notrump${extra}"><span class="fch-card-rank">${escapeHtml(level)}NT</span></span>`;
  }
  if (SUIT_SYMBOLS[key]) {
    return suitChipHtml(String(level), key, { showSuitColor, className });
  }
  return escapeHtml(withTextPresentation(`${level}${strain || ''}`));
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
  const red = strain === 'hearts' || strain === 'diamonds';
  return `<span class="bridge-bid-chip${red ? ' red' : ''}">${formatStrainChip(lvl, strain, { showSuitColor: true })}</span>`;
}

function formatContractShort(c) {
  if (!c) return '';
  const sym = c.strain === 'notrump' ? 'NT' : (SUIT_SYMBOLS[c.strain] || c.strain);
  const dbl = c.doubling === 'redoubled' ? 'XX' : c.doubling === 'doubled' ? 'X' : '';
  return withTextPresentation(`${c.level}${sym}${dbl}`);
}

function formatContractHtml(c) {
  if (!c) return '';
  const key = String(c.strain || '').toLowerCase();
  const isRed = key === 'hearts' || key === 'diamonds';
  const dbl = c.doubling === 'redoubled' ? 'XX' : c.doubling === 'doubled' ? 'X' : '';
  const suitCls = `bridge-contract-suit${isRed ? ' is-red' : ''}${key ? ` ${key}` : ''}`;
  return `${formatStrainChip(c.level, key, { showSuitColor: false, className: suitCls })}${dbl ? `<span class="bridge-contract-dbl">${escapeHtml(dbl)}</span>` : ''}`;
}

function playButtonMarkup(card) {
  return actionCardHtml('Play', card, { showSuitColor: true });
}

function vulnerabilityLabel(vul) {
  const ns = Boolean(vul?.ns);
  const ew = Boolean(vul?.ew);
  if (ns && ew) return 'Both vulnerable';
  if (ns) return 'NS vulnerable';
  if (ew) return 'EW vulnerable';
  return 'Neither vulnerable';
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

function wireArrowKeyNavigation(container) {
  if (!container) return;
  container.addEventListener('keydown', (e) => {
    if (!e.key.startsWith('Arrow')) return;
    const card = e.target?.closest?.('.fch-card.playable');
    if (!card || !container.contains(card)) return;
    const options = [...container.querySelectorAll('.fch-card.playable:not(:disabled)')];
    if (options.length < 2) return;
    e.preventDefault();
    const idx = options.indexOf(card);
    if (idx < 0) return;
    const step = (e.key === 'ArrowLeft' || e.key === 'ArrowUp') ? -1 : 1;
    options[(idx + options.length + step) % options.length].focus({ preventScroll: true });
  });
}

function buildHandHeader({
  name,
  role = '',
  extraClass = '',
  turnText = '',
  canPlay = false,
  handOrigin = 'your hand',
  choice = null,
  cardMap = null,
}) {
  const head = document.createElement('div');
  head.className = 'bridge-hand-head' + (extraClass ? ` ${extraClass}` : '');

  const identity = document.createElement('span');
  identity.className = 'bridge-hand-identity';
  const nameEl = document.createElement('strong');
  nameEl.className = 'bridge-seat-name';
  nameEl.innerHTML = playerNameHtml(name, escapeHtml);
  identity.append(nameEl);

  let roleEl = null;
  if (role) {
    const sep = document.createElement('span');
    sep.className = 'bridge-hand-dot';
    sep.setAttribute('aria-hidden', 'true');
    sep.textContent = '·';
    roleEl = document.createElement('small');
    roleEl.className = 'bridge-seat-role';
    roleEl.textContent = role;
    identity.append(sep, roleEl);
  }
  head.append(identity);

  const turnGroup = document.createElement('span');
  turnGroup.className = 'bridge-turn-group';

  const turnEl = document.createElement('span');
  turnEl.className = 'bridge-turn';
  turnEl.textContent = turnText || '';
  turnGroup.append(turnEl);

  let playBtn = null;
  if (canPlay && choice && cardMap) {
    playBtn = document.createElement('button');
    playBtn.type = 'button';
    playBtn.className = 'bridge-play-btn';
    playBtn.hidden = true;
    playBtn.disabled = true;
    playBtn.onclick = () => {
      const cid = choice.getSelectedId();
      const card = cid != null ? cardMap.get(cid) : null;
      if (!card) return;
      playBtn.disabled = true;
      playBtn.hidden = true;
      choice.commit(card, null);
    };
    turnGroup.append(playBtn);
  }
  head.append(turnGroup);

  const syncCard = (card, { submitting = false } = {}) => {
    const ready = Boolean(canPlay && card && !submitting && !choice?.isLocked?.());
    head.classList.toggle('has-primed', ready);
    turnEl.classList.toggle('is-ready', ready);
    if (ready) {
      turnEl.textContent = '';
      if (playBtn) {
        playBtn.innerHTML = playButtonMarkup(card);
        playBtn.setAttribute('aria-label', `Play ${cardAccessibleName(card)} from ${handOrigin}`);
        playBtn.disabled = false;
        playBtn.hidden = false;
      }
      turnGroup.hidden = false;
    } else {
      const nextText = submitting ? '' : (turnText || '');
      turnEl.textContent = nextText;
      if (playBtn) {
        playBtn.disabled = true;
        playBtn.hidden = true;
      }
      turnGroup.hidden = !nextText;
    }
  };

  if (canPlay && choice && cardMap) {
    const initialId = choice.getSelectedId();
    syncCard(initialId != null ? cardMap.get(initialId) || null : null);
  } else {
    turnGroup.hidden = !turnText;
  }

  return { el: head, syncCard };
}

function patchPodStatus(pod, { turnText = '', noteText = '' } = {}) {
  const identity = pod?.querySelector?.('.fch-seat-identity');
  if (!identity) return;
  let slot = identity.querySelector('.bridge-pod-status');
  if (!turnText && !noteText) {
    if (slot) slot.replaceChildren();
    return;
  }
  if (!slot) {
    slot = document.createElement('span');
    slot.className = 'bridge-pod-status';
    identity.append(slot);
  }
  if (turnText) {
    let turn = slot.querySelector('.bridge-turn');
    if (!turn || slot.childNodes.length !== 1) {
      turn = document.createElement('span');
      turn.className = 'bridge-turn bridge-pod-turn';
      slot.replaceChildren(turn);
    }
    if (turn.textContent !== turnText) turn.textContent = turnText;
  } else {
    let note = slot.querySelector('.bridge-pod-note');
    if (!note || slot.childNodes.length !== 1) {
      note = document.createElement('span');
      note.className = 'bridge-pod-note';
      slot.replaceChildren(note);
    }
    if (note.textContent !== noteText) note.textContent = noteText;
  }
}

function renderTrickReviewStrip(lastTrick, seats, me) {
  const box = document.createElement('div');
  box.className = 'bridge-last-trick-review';
  const wName = lastTrick.winner === me ? 'You' : seatName(seats, lastTrick.winner);
  const head = document.createElement('div');
  head.className = 'bridge-last-trick-head';
  head.innerHTML = `<span>Trick ${lastTrick.number ?? ''}</span><span>Won by <strong>${playerNameHtml(wName, escapeHtml)}</strong></span>`;
  box.append(head);
  const row = document.createElement('div');
  row.className = 'fch-row bridge-last-trick-cards';
  for (const play of lastTrick.plays || []) {
    const slot = document.createElement('div');
    slot.className = 'fch-trick-slot';
    slot.append(renderCardEl(play.card, { compact: true, winner: play.seat === lastTrick.winner }));
    const who = document.createElement('span');
    who.className = 'fch-felt-label';
    const label = play.seat === me ? 'You' : cleanSeatLabel(seats, play.seat, me);
    who.textContent = label;
    applyPlayerNameSizing(who, label);
    slot.append(who);
    row.append(slot);
  }
  box.append(row);
  return box;
}

export function renderBridge(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const bState = bridgeStateFor(root);
  if (bState.visitCtrl) {
    bState.visitCtrl.destroy();
    bState.visitCtrl = null;
  }
  const isSummaryPhase = view.phase === 'hand_summary' || view.phase === 'game_over';
  const canBetweenHands = Boolean(isSummaryPhase && getAllowed(view, 'next_hand') && !view.finished);
  if (!canBetweenHands) {
    cleanupBetweenHands(root);
  }
  const dealKey = `${me}:${st.deal_number || 1}`;
  const contractObj = st.contract || null;
  const declarerSeat = contractObj?.declarer || st.declarer;
  const dummySeat = contractObj?.dummy || st.dummy_seat;
  const actor = view.phase === 'play'
    ? (st.pending_claim ? null : st.controlling_seat)
    : activeSeats.length === 1 ? activeSeats[0] : null;
  const turnSeat = view.phase === 'play'
    ? (st.pending_claim ? null : (st.turn_hand_seat || actor))
    : (view.phase === 'auction' ? (st.turn_hand_seat || actor) : null);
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
  const lastTrick = !trick.length && st.last_trick?.plays?.length ? st.last_trick : null;
  const tricksWon = st.tricks_won || {};
  const playAction = view.phase === 'play' && actor === me ? getAllowed(view, 'play_card') : null;
  const fromDummy = Boolean(st.dummy_exposed && turnSeat === dummySeat);
  const canPlayDummy = Boolean(fromDummy && playAction?.from_seat === dummySeat);
  const canPlayOwn = Boolean(view.phase === 'play' && !fromDummy && playAction?.from_seat === me);
  const playableSet = new Set(playAction?.playable_card_ids || []);
  const activeHandCards = canPlayDummy ? (st.dummy_hand || []) : ownHand;
  const activeHandMap = new Map(activeHandCards.map((c) => [c.id, c]));

  let syncActivePlayControls = null;
  const choice = createCardChoice(
    root,
    view,
    ctx,
    activeHandCards,
    playableSet,
    {
      showFallbackButton: false,
      useCardPlayTab: false,
      actionBuilder: (card) => {
        syncActivePlayControls?.(null, { submitting: true });
        return { action: 'play_card', card_id: card.id };
      },
      onSelectionChange: (_nextId, card) => {
        syncActivePlayControls?.(card || null);
      },
    },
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
  const myDisplayName = cleanSeatLabel(seats, me, me);
  const rosterKey = JSON.stringify([me, orderedSeats]);
  const sc = mountTableScaffold(root, 'bridge', ({ parlor, dock }) => {
    const p = parlor({
      seats,
      orderedSeatIds: orderedSeats,
      mySeatId: me,
      onlineSeatIds,
      video,
      extraClass: 'bridge-parlor',
      uniformLayout: 'top-strip',
    });
    const d = dock({
      mySeatId: me,
      myName: myDisplayName,
      myFloorName: myDisplayName,
      video,
      prefs,
      extraClass: 'bridge-dock',
      externalSelfSlot: true,
    });
    if (p.seatsGrid) {
      p.seatsGrid.classList.add('bridge-seats');
      p.seatsGrid.append(d.selfSlot);
    }
    return { nodes: [p.table, d.dock], anchor: p.table, parlor: p, dock: d };
  }, { key: rosterKey, reset: Boolean(ctx.newGame) });

  const scoring = view.phase === 'hand_summary' || view.phase === 'game_over' || Boolean(view.finished);
  const vulText = vulnerabilityLabel(st.vulnerability);
  const hasVul = Boolean(st.vulnerability?.ns || st.vulnerability?.ew);
  const contractShort = formatContractShort(contractObj);
  const isRedContract = Boolean(contractObj && (contractObj.strain === 'hearts' || contractObj.strain === 'diamonds'));
  const nsTricks = tricksWon.ns ?? tricksWon.NS ?? 0;
  const ewTricks = tricksWon.ew ?? tricksWon.EW ?? 0;
  const weAreNS = myCompass === 'N' || myCompass === 'S';
  const weTricks = weAreNS ? nsTricks : ewTricks;
  const theyTricks = weAreNS ? ewTricks : nsTricks;

  // Compact brass-rimmed Deal & Vulnerability Plaque directly on felt
  const vulNS = Boolean(st.vulnerability?.ns);
  const vulEW = Boolean(st.vulnerability?.ew);
  const vulPlaqueHtml = `
    <span class="bridge-vul-compass" aria-label="${escapeHtml(vulText)}">
      <span class="bridge-vul-side${vulNS ? ' is-vul' : ''}" aria-hidden="true">NS</span>
      <span class="bridge-vul-side${vulEW ? ' is-vul' : ''}" aria-hidden="true">EW</span>
    </span>
  `;
  let headerEl = null;
  if (!scoring && view.phase === 'play' && contractObj) {
    const declName = declarerSeat === me ? 'You' : seatName(seats, declarerSeat);
    headerEl = document.createElement('div');
    headerEl.className = 'bridge-header';
    headerEl.innerHTML = `
      <div class="bridge-vul-plaque">
        <span class="bridge-contract-main">
          <strong class="bridge-contract-bid">${formatContractHtml(contractObj)}</strong>
          <span class="bridge-contract-by">by ${playerNameHtml(declName, escapeHtml)}</span>
        </span>
        <span class="bridge-plaque-sep" aria-hidden="true"></span>
        ${vulPlaqueHtml}
        <span class="bridge-plaque-sep" aria-hidden="true"></span>
        <span class="bridge-header-tricks" aria-label="North-South ${nsTricks} tricks, East-West ${ewTricks} tricks">NS <strong>${nsTricks}</strong> · EW <strong>${ewTricks}</strong></span>
      </div>
    `;
  } else if (!scoring && view.phase === 'auction') {
    headerEl = document.createElement('div');
    headerEl.className = 'bridge-header is-auction';
    headerEl.innerHTML = `
      <div class="bridge-vul-plaque">
        <span class="bridge-contract-main"><strong class="bridge-contract-bid">Deal ${st.deal_number || 1}</strong></span>
        <span class="bridge-plaque-sep" aria-hidden="true"></span>
        ${vulPlaqueHtml}
        <span class="bridge-header-vul${hasVul ? ' is-vul' : ''}">${escapeHtml(vulText)}</span>
      </div>
    `;
  }
  sc.syncSlot('contextBar', headerEl, sc.getSlot('scorePeek') || sc.parlor.table);

  // Contract & vulnerability sit calmly in `.bridge-header` at the top; reserve toasts for transient beats (trick wins, etc.)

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
      const fullName = seatName(seats, sid);
      th.innerHTML = `<span class="bridge-auction-compass">${COMPASS_SHORT[c]}</span>${playerNameHtml(fullName, escapeHtml)}`;
      applyPlayerNameSizing(th, fullName);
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

    const showClaimControl = Boolean(view.phase === 'play' && !st.pending_claim && st.dummy_exposed && maxClaimTricks > 0 && declarerSeat === me);
    if (showClaimControl) {
      const claimBtn = document.createElement('button');
      claimBtn.type = 'button';
      claimBtn.dataset.menuIcon = 'hand';
      claimBtn.dataset.menuDetail = `Up to ${maxClaimTricks} remaining`;
      claimBtn.textContent = 'Claim remaining tricks';
      claimBtn.onclick = () => {
        bState.claimOpen = true;
        bState.claimTricks = maxClaimTricks;
        ctx.closeTableMenu?.();
        sc.syncBridgeLocal?.syncClaimInPlace?.();
      };
      tools.push(claimBtn);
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
    const bridgeDetail = view.phase === 'play' && contractObj
      ? `${contractShort} · ${weTricks}–${theyTricks}`
      : (hasVul ? vulText : '');
    sc.syncSlot('scorePeek', renderPeekingScoreEdge({
      mode: 'bridge',
      weScore: weTotal,
      theyScore: theyTotal,
      bridgeDetail,
      bridgeDetailRed: Boolean(view.phase === 'play' ? isRedContract : hasVul),
      onClick: openScore,
    }), sc.parlor.table);
  } else {
    sc.syncSlot('scorePeek', null, sc.parlor.table);
  }

  const centerEl = document.createElement('div');
  centerEl.className = 'bridge-arena';
  let pendingBetweenMount = null;
  let dummyColsEl = null;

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
    histBox.className = 'bridge-auction-pad';
    histBox.append(buildAuction());
    split.append(histBox);

    const bidBox = document.createElement('div');
    bidBox.className = 'bridge-bidding-box';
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
      for (const { strainKey, btn } of strainBtns) {
        btn.innerHTML = formatStrainChip(bState.selectedLevel, strainKey, { showSuitColor: false });
        btn.setAttribute('aria-label', `Bid ${bState.selectedLevel} ${strainKey === 'notrump' ? 'No Trump' : strainKey}`);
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
      b.className = 'bridge-strain-btn' + (isRed ? ' red' : '') + ` strain-${strainKey}`;
      b.innerHTML = formatStrainChip(bState.selectedLevel, strainKey, { showSuitColor: false });
      b.setAttribute('aria-label', `Bid ${bState.selectedLevel} ${strainKey === 'notrump' ? 'No Trump' : strainKey}`);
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
    passBtn.className = 'btn bridge-pass-btn';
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

    const playArea = document.createElement('div');
    playArea.className = 'bridge-play' + (dummyCols.length ? ' has-dummy' : ' no-dummy');

    if (dummyCols.length) {
      const dummyWrap = document.createElement('div');
      dummyWrap.className = 'bridge-dummy-wrap' + (canPlayDummy ? ' is-active-hand' : '');

      const dummyName = dummySeat === me ? myDisplayName : seatName(seats, dummySeat);
      const dummyTurnText = fromDummy
        ? (canPlayDummy ? 'Your play from dummy' : 'Play from dummy')
        : '';
      const dummyHead = buildHandHeader({
        name: dummyName,
        role: 'Dummy',
        extraClass: 'is-dummy',
        turnText: dummyTurnText,
        canPlay: canPlayDummy,
        handOrigin: 'dummy',
        choice: canPlayDummy ? choice : null,
        cardMap: canPlayDummy ? activeHandMap : null,
      });
      if (canPlayDummy) {
        syncActivePlayControls = dummyHead.syncCard;
      }
      dummyWrap.append(dummyHead.el);

      const dummyEl = renderBridgeDummyColumns(dummyCols, {
        playableIds: playableSet,
        isDeclarerTurn: canPlayDummy,
        selectedIds: choice.selectedIds,
        choice: canPlayDummy ? choice : null,
      });
      dummyEl.classList.add('fch-hand-focus');
      const maxColLen = dummyCols.reduce((m, c) => Math.max(m, c.cards.length), 1);
      dummyEl.style.setProperty('--max-col-len', String(maxColLen));
      dummyEl.dataset.maxColLen = String(maxColLen);

      const stacks = dummyEl.querySelectorAll('.bridge-dummy-stack');
      dummyCols.forEach((col, idx) => {
        const stack = stacks[idx];
        if (!stack) return;
        const len = col.cards.length;
        stack.style.setProperty('--col-len', String(len));
        stack.style.setProperty('--col-steps', String(Math.max(1, len - 1)));
        stack.dataset.colLen = String(len);
        if (len >= 5) stack.classList.add('is-tall');
        if (len >= 7) stack.classList.add('is-very-tall');
      });

      // Use warm-paper waiting shade instead of grey .dimmed on unplayable dummy cards
      for (const dimCard of dummyEl.querySelectorAll('.fch-card.dimmed')) {
        dimCard.classList.remove('dimmed');
      }
      if (canPlayDummy) wireArrowKeyNavigation(dummyEl);
      dummyColsEl = dummyEl;
      dummyWrap.append(dummyEl);
      playArea.append(dummyWrap);
    }

    const stage = document.createElement('div');
    stage.className = 'pt-stage bridge-trick-stage';
    const field = document.createElement('div');
    field.className = 'pt-field fch-trick-cascade bridge-trick-cascade';
    field.style.setProperty('--total-slots', '4');
    field.setAttribute('role', 'group');
    field.setAttribute('aria-label', `Trick ${st.trick_number || 1}`);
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
        applyPlayerNameSizing(who, whoText);
        slot.append(who);
        field.append(slot);
      });
    } else if (lastTrick) {
      // Connected transient residue: completed trick lingers neatly gathered until the next trick leads.
      field.classList.add('is-residue');
      lastTrick.plays.forEach((play, idx) => {
        const slot = document.createElement('div');
        const isWin = play.seat === lastTrick.winner;
        slot.className = 'pt-spot' + (isWin ? ' is-winner' : '');
        applyTrickCascadeSlot(slot, idx);
        const whoText = play.seat === me ? 'You' : seatName(seats, play.seat);
        const cardEl = renderCardEl(play.card, { compact: true, winner: isWin });
        slot.append(cardEl);
        const who = document.createElement('span');
        who.className = 'pt-owner';
        who.textContent = whoText;
        who.title = whoText;
        applyPlayerNameSizing(who, whoText);
        slot.append(who);
        field.append(slot);
      });
      const wName = lastTrick.winner === me ? 'You' : seatName(seats, lastTrick.winner);
      showTableToast(root, `Trick ${lastTrick.number ?? ''} · Won by ${wName}`, {
        key: `bridge:trick:${st.deal_number || 1}:${lastTrick.number ?? ''}`,
        duration: 3000,
      });
    } else {
      field.classList.add('is-empty');
      field.innerHTML = `<span class="bridge-trick-waiting">Trick ${st.trick_number || 1}</span>`;
    }
    stage.append(field);

    // Active-choice floating claim stepper (opened from Menu -> Claim remaining tricks; zero resting footprint)
    const showClaimControl = Boolean(!st.pending_claim && st.dummy_exposed && maxClaimTricks > 0 && declarerSeat === me);
    const claimSlot = document.createElement('div');
    claimSlot.className = 'bridge-claim-floating';
    claimSlot.hidden = true;
    const syncClaimInPlace = () => {
      if (!showClaimControl || !bState.claimOpen) {
        claimSlot.hidden = true;
        claimSlot.replaceChildren();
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
      claimSlot.hidden = false;
    };
    syncClaimInPlace();
    stage.append(claimSlot);
    sc.syncBridgeLocal = { syncClaimInPlace };

    playArea.append(stage);
    centerEl.append(playArea);
  } else if (view.phase === 'hand_summary' || view.phase === 'game_over') {
    const bd = st.last_breakdown;
    const wrap = document.createElement('div');
    wrap.className = 'bridge-summary-wrap';

    // Trick 13 persistence: keep the closing trick readable above the deal score sheet
    if (st.last_trick?.plays?.length && !bd?.passed_out && !bd?.claimed) {
      wrap.append(renderTrickReviewStrip(st.last_trick, seats, me));
    }

    if (view.finished) {
      const rubber = st.rubber || {};
      const weSide = weAreNS ? 'NS' : 'EW';
      const theySide = weAreNS ? 'EW' : 'NS';
      const sideScore = (side) => {
        if (view.scores && typeof view.scores[side] === 'number') return view.scores[side];
        const rep = (st.partnerships?.[side] || [])[0];
        if (rep && view.scores && typeof view.scores[rep] === 'number') return view.scores[rep];
        return side === 'NS'
          ? ((rubber.ns_below_total ?? 0) + (rubber.ns_above_total ?? 0))
          : ((rubber.ew_below_total ?? 0) + (rubber.ew_above_total ?? 0));
      };
      const weScore = sideScore(weSide);
      const theyScore = sideScore(theySide);
      const victory = document.createElement('h2');
      victory.className = 'fch-finish-victory';
      victory.textContent = weScore === theyScore
        ? `Match tied · ${weScore}`
        : (weScore > theyScore ? `We won · ${weScore}` : `They won · ${theyScore}`);
      wrap.append(victory);
    }

    if (bd) {
      const hdr = document.createElement('div');
      hdr.className = 'bridge-summary-head';
      const bdContractHtml = formatContractHtml(bd.contract || contractObj);
      hdr.innerHTML = `
        <h3>${bd.passed_out ? `Deal ${bd.deal_number} · Passed Out` : `Deal ${bd.deal_number} · ${bdContractHtml} ${bd.made ? 'Made' : `Down ${bd.undertricks ?? 0}`}`}</h3>
        ${!bd.passed_out ? `<div class="muted">Declarer won ${bd.declarer_tricks} of 13 tricks${bd.claimed ? ' (claimed)' : ''}</div>` : ''}
      `;
      wrap.append(hdr);
    }

    const tPad = renderBridgeTPad({
      state: st,
      scores: view.scores || {},
      seats,
      mySeatId: me,
      isFinished: Boolean(view.finished),
    });
    wrap.append(tPad);

    if (canBetweenHands) {
      const dealerIdx = orderedSeats.indexOf(st.dealer);
      const nextDealerId = orderedSeats.length
        ? orderedSeats[(dealerIdx >= 0 ? dealerIdx + 1 : 0) % orderedSeats.length]
        : me;
      const nextName = cleanSeatLabel(seats, nextDealerId, me);
      const nextDealNum = (st.deal_number || 1) + 1;
      const nextLabel = nextDealerId === me
        ? `You deal Deal ${nextDealNum}`
        : `${nextName} deals Deal ${nextDealNum}`;
      const onlineSet = new Set(onlineSeatIds || []);
      const shouldLeadAdvance = !ctx.video || nextDealerId === me || !onlineSet.has(nextDealerId);
      pendingBetweenMount = () => {
        mountBetweenHands(wrap, {
          root,
          transitionKey: `bridge:d${st.deal_number || 1}:v${view.version}`,
          nextLabel,
          shufflingLabel: `Shuffling · ${nextLabel}`,
          settleMs: 5400,
          readSurface: tPad,
          shouldLeadAdvance,
          onAdvance: () => sendAction({ action: 'next_hand' }),
        });
      };
    } else {
      replayOnTable(wrap, view, ctx);
      if (view.finished) {
        bState.visitCtrl = mountWhileWeVisit(wrap, { compact: true, showToggle: true });
      }
    }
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
      lastCallBySeat.set(rec.seat, { text: withTextPresentation(`${c.level}${sym}`), kind: 'brass' });
    }
  }

  sc.parlor.arenaCenter.replaceChildren(centerEl);
  pendingBetweenMount?.();
  sc.parlor.patchOpponents({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
    seatProps: (seat) => {
      const isTurn = turnSeat === seat.id;
      const isDummy = dummySeat === seat.id && Boolean(st.dummy_exposed);
      const isDecl = view.phase === 'play' && declarerSeat === seat.id;
      const comp = seatCompass.get(seat.id) || '';
      let calloutText = '';
      let calloutKind = 'brass';
      if (view.phase === 'auction') {
        const lc = lastCallBySeat.get(seat.id);
        if (lc) { calloutText = lc.text; calloutKind = lc.kind; }
      }
      const statText = isDummy
        ? `${comp} · Dummy`
        : isDecl
          ? `${comp} · Declarer`
          : comp;
      return {
        isTurn,
        turnLabel: '',
        isDealer: st.dealer === seat.id,
        statText,
        cardCount: isDummy ? null : (handCounts[seat.id] ?? 0),
        calloutText,
        calloutKind,
      };
    },
  });

  // Patch quiet Brand turn dot / trick lead note beneath opponent video pods (never duplicating dummy header)
  for (const opp of sc.parlor.opponents) {
    const pod = sc.pods.get(opp.id);
    if (!pod) continue;
    const isExposedDummyOpp = view.phase === 'play' && Boolean(st.dummy_exposed) && dummySeat === opp.id;
    const isTurn = turnSeat === opp.id && !isExposedDummyOpp;
    let podTurnText = '';
    let podNoteText = '';
    if (isTurn) {
      if (view.phase === 'auction') podTurnText = 'Bid';
      else if (view.phase === 'play') podTurnText = trick.length === 0 ? 'Lead' : 'Play';
    } else if (view.phase === 'play' && !isExposedDummyOpp) {
      if (trick.length > 0 && trick[0].seat === opp.id) podNoteText = 'Led';
      else if (!trick.length && lastTrick?.winner === opp.id) podNoteText = 'Won';
    }
    patchPodStatus(pod, { turnText: podTurnText, noteText: podNoteText });
  }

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
  if (fanEl && canPlayOwn) wireArrowKeyNavigation(fanEl);

  let ownHeadEl = null;
  if (!iAmExposedDummy && !scoring && orderedHand.length) {
    const myRole = view.phase === 'play' && declarerSeat === me
      ? 'Declarer'
      : view.phase === 'play' && dummySeat === me
        ? 'Dummy'
        : (COMPASS_FULL[myCompass] || myCompass);
    let myTurnText = '';
    if (view.phase === 'auction' && turnSeat === me) {
      myTurnText = 'Your bid';
    } else if (canPlayOwn) {
      myTurnText = trick.length === 0 ? 'Your lead' : 'Your play';
    }
    const ownHead = buildHandHeader({
      name: myDisplayName,
      role: myRole,
      extraClass: 'is-own',
      turnText: myTurnText,
      canPlay: canPlayOwn,
      handOrigin: 'your hand',
      choice: canPlayOwn ? choice : null,
      cardMap: canPlayOwn ? activeHandMap : null,
    });
    if (canPlayOwn) {
      syncActivePlayControls = ownHead.syncCard;
    }
    ownHeadEl = ownHead.el;
  }

  if (view.phase === 'play') {
    bindRootClear(root, () => {
      const selId = choice.getSelectedId();
      if (selId != null) {
        const returnFocus = Boolean(document.activeElement?.classList?.contains('bridge-play-btn'));
        choice.clear();
        if (returnFocus && isKeyboardModality()) {
          root.querySelector(`.fch-card.playable[data-card="${selId}"]`)?.focus({ preventScroll: true });
        }
        return true;
      }
      if (bState.claimOpen) {
        bState.claimOpen = false;
        sc.syncBridgeLocal?.syncClaimInPlace?.();
        return true;
      }
      return false;
    });
  } else {
    bindRootClear(root, () => false);
  }

  const myCall = view.phase === 'auction' ? lastCallBySeat.get(me) : null;
  const selfIsTurn = turnSeat === me;
  sc.dock.dock.classList.toggle('is-dummy-viewer', iAmExposedDummy);
  sc.dock.dock.classList.toggle('is-own-turn', canPlayOwn || (view.phase === 'auction' && turnSeat === me));
  sc.dock.patchDock({
    mySeatId: me,
    myName: myDisplayName,
    myFloorName: myDisplayName,
    video,
    isTurn: selfIsTurn,
    turnLabel: '',
    isDealer: st.dealer === me,
    statText: iAmExposedDummy ? `${myCompass} · Dummy` : myCompass,
    calloutText: myCall?.text || '',
    calloutKind: myCall?.kind || 'brass',
    fanEl,
    utilityEl: ownHeadEl,
    prefs,
  });

  // Smooth card flight into the trick + hand & dummy column reflow on state updates
  if (prevPositions.size > 0 && view.phase === 'play') {
    for (const el of root.querySelectorAll('.bridge-trick-cascade .fch-card[data-card]')) {
      const from = prevPositions.get(String(el.dataset.card));
      if (from) animateCardFlight(el, from, { duration: 320 });
    }
    if (fanEl) animateHandReflow(fanEl, prevPositions, { duration: 240 });
    if (dummyColsEl) animateHandReflow(dummyColsEl, prevPositions, { duration: 240 });
  }
}
