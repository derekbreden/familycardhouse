import {
  cardParts,
  orderCribbageHand,
  renderCardEl,
} from './cards.js';
import { applyPlayerNameSizing, playerNameGroupHtml } from '../player-name.js';
import {
  renderHeldFan,
  createCardChoice,
  bindRootClear,
  captureCardPositions,
  animateCardFlight,
  animateHandReflow,
} from './hand.js';
import {
  renderPaperScorePad,
  openPaperPadOverlay,
  replayOnTable,
} from './scorepad.js';
import {
  seatName,
  cleanSeatLabel,
  possessiveSeatLabel,
  escapeHtml,
  getRootState,
  lockActionButtons,
  mountTableScaffold,
  showTableToast,
} from './table.js';

// Peg colors appear ONLY as small dots beside player names and on the walnut board (NEVER amber / video border!)
const PEG_COLORS = ['#d6443e', '#faf6ee', '#4ade80', '#60a5fa'];

const ACE_LOW_ORD = {
  ace: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7,
  eight: 8, nine: 9, ten: 10, jack: 11, queen: 12, king: 13,
};

function cribStateFor(root) {
  return getRootState(root, () => ({
    selectedCribIds: new Set(),
    claimedPoints: 0,
    lastPhaseKey: '',
    activeComboKey: null,
    comboClearers: [],
    lastVersion: -1,
  }), 'cribbage');
}

function cardShortLabel(card) {
  const p = cardParts(card);
  return `${p.label}${p.suit}`;
}

// Deterministic client-side combo breakdown for VerifiedAuto Show only (NEVER used in CountAloud).
function computeCribbageShowItems(hand4, starter, isCrib) {
  if (!Array.isArray(hand4) || hand4.length !== 4 || !starter) return [];
  const all = [...hand4, starter];
  const ord = (c) => ACE_LOW_ORD[cardParts(c).rankKey] || 0;
  const pipVal = (c) => Math.min(10, ord(c));
  const items = [];

  // 1. Fifteens
  for (let mask = 1; mask < 32; mask++) {
    let bits = 0;
    let sum = 0;
    const subset = [];
    for (let i = 0; i < 5; i++) {
      if (mask & (1 << i)) {
        bits++;
        sum += pipVal(all[i]);
        subset.push(all[i]);
      }
    }
    if (bits >= 2 && sum === 15) {
      subset.sort((a, b) => ord(a) - ord(b));
      items.push({
        category: 'fifteen',
        points: 2,
        label: `15 (${subset.map(cardShortLabel).join('+')}) +2`,
        card_ids: subset.map((c) => c.id),
      });
    }
  }

  // 2. Pairs
  for (let i = 0; i < 5; i++) {
    for (let j = i + 1; j < 5; j++) {
      if (ord(all[i]) === ord(all[j])) {
        items.push({
          category: 'pair',
          points: 2,
          label: `Pair (${cardShortLabel(all[i])}+${cardShortLabel(all[j])}) +2`,
          card_ids: [all[i].id, all[j].id],
        });
      }
    }
  }

  // 3. Maximal runs (length 5, 4, or 3)
  let bestRunLen = 0;
  const runs = [];
  for (let mask = 1; mask < 32; mask++) {
    const subset = [];
    for (let i = 0; i < 5; i++) {
      if (mask & (1 << i)) subset.push(all[i]);
    }
    if (subset.length < 3) continue;
    const sorted = [...subset].sort((a, b) => ord(a) - ord(b));
    let ok = true;
    for (let i = 1; i < sorted.length; i++) {
      if (ord(sorted[i]) !== ord(sorted[i - 1]) + 1) { ok = false; break; }
    }
    if (ok) {
      if (sorted.length > bestRunLen) {
        bestRunLen = sorted.length;
        runs.length = 0;
      }
      if (sorted.length === bestRunLen) runs.push(sorted);
    }
  }
  for (const run of runs) {
    items.push({
      category: 'run',
      points: run.length,
      label: `Run (${run.map((c) => cardParts(c).label).join('-')}) +${run.length}`,
      card_ids: run.map((c) => c.id),
    });
  }

  // 4. Flush (4 in hand unless crib; 5 with starter)
  const handSuit = cardParts(hand4[0]).suitKey;
  if (handSuit && hand4.every((c) => cardParts(c).suitKey === handSuit)) {
    const withStarter = cardParts(starter).suitKey === handSuit;
    if (withStarter) {
      items.push({
        category: 'flush',
        points: 5,
        label: 'Flush (5) +5',
        card_ids: all.map((c) => c.id),
      });
    } else if (!isCrib) {
      items.push({
        category: 'flush',
        points: 4,
        label: 'Flush (4) +4',
        card_ids: hand4.map((c) => c.id),
      });
    }
  }

  // 5. His Nobs (Jack in hand matching starter suit)
  const starterSuit = cardParts(starter).suitKey;
  const nobs = hand4.find((c) => {
    const p = cardParts(c);
    return p.rankKey === 'jack' && p.suitKey === starterSuit;
  });
  if (nobs) {
    items.push({
      category: 'nobs',
      points: 1,
      label: `His Nobs (${cardShortLabel(nobs)}) +1`,
      card_ids: [nobs.id, starter.id],
    });
  }

  return items;
}

function attachComboChips(parent, cardsRow, items, showKey, cState) {
  const wrap = document.createElement('div');
  wrap.className = 'crib-combo-list';
  if (!items || !items.length) {
    const empty = document.createElement('div');
    empty.className = 'crib-felt-breakdown';
    empty.textContent = 'Nineteen (0 points)';
    parent.append(empty);
    return;
  }

  const applyHighlight = (activeIds) => {
    const hasFilter = activeIds && activeIds.size > 0;
    cardsRow.classList.toggle('has-combo-focus', Boolean(hasFilter));
    for (const el of cardsRow.querySelectorAll('.fch-card[data-card]')) {
      const hit = hasFilter && activeIds.has(Number(el.dataset.card));
      el.classList.toggle('is-combo-hit', hit);
    }
  };

  let pinnedKey = cState.activeComboKey?.startsWith(`${showKey}:`) ? cState.activeComboKey : null;
  let pinnedIds = null;
  const fineHover = typeof window !== 'undefined'
    && typeof window.matchMedia === 'function'
    && window.matchMedia('(hover: hover) and (pointer: fine)').matches;
  let suppressNextFocus = false;
  let unpinnedChip = null;

  items.forEach((item, idx) => {
    const chipKey = `${showKey}:${idx}`;
    const ids = new Set(item.card_ids || []);
    const chip = document.createElement('button');
    chip.type = 'button';
    chip.className = 'crib-combo-chip';
    chip.textContent = item.label;
    const isPinned = pinnedKey === chipKey;
    if (isPinned) {
      chip.classList.add('active');
      pinnedIds = ids;
    }
    chip.setAttribute('aria-pressed', String(isPinned));
    chip.onpointerdown = () => {
      suppressNextFocus = true;
    };
    if (fineHover) {
      chip.onmouseenter = () => {
        if (unpinnedChip === chip) return;
        applyHighlight(ids);
      };
      chip.onmouseleave = () => {
        if (unpinnedChip === chip) unpinnedChip = null;
        applyHighlight(pinnedIds);
      };
    }
    chip.onfocus = () => {
      if (suppressNextFocus) return;
      applyHighlight(ids);
    };
    chip.onblur = () => {
      suppressNextFocus = false;
      applyHighlight(pinnedIds);
    };
    chip.onclick = (e) => {
      const wasPointer = Boolean(suppressNextFocus || e.detail);
      suppressNextFocus = false;
      if (pinnedKey === chipKey) {
        pinnedKey = null;
        pinnedIds = null;
        cState.activeComboKey = null;
        if (wasPointer) {
          unpinnedChip = chip;
          chip.blur();
        }
      } else {
        pinnedKey = chipKey;
        pinnedIds = ids;
        cState.activeComboKey = chipKey;
        unpinnedChip = null;
      }
      for (const b of wrap.querySelectorAll('.crib-combo-chip')) {
        const active = b === chip && pinnedKey === chipKey;
        b.classList.toggle('active', active);
        b.setAttribute('aria-pressed', String(active));
      }
      applyHighlight(pinnedIds);
    };
    wrap.append(chip);
  });

  cState.comboClearers.push(() => {
    if (!pinnedKey) return false;
    pinnedKey = null;
    pinnedIds = null;
    unpinnedChip = null;
    for (const b of wrap.querySelectorAll('.crib-combo-chip')) {
      b.classList.remove('active');
      b.setAttribute('aria-pressed', 'false');
    }
    applyHighlight(null);
    return true;
  });

  if (pinnedIds) applyHighlight(pinnedIds);
  parent.append(wrap);
}

export function renderCribbage(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const isSummaryPhase = view.phase === 'hand_summary' || view.phase === 'game_over' || view.phase === 'finished';
  const myTurn = !view.finished && !isSummaryPhase && activeSeats.includes(me);
  const handRaw = st.my_hand || st.your_hand || st.hand || [];
  // Strict Ace-Low Ascending Order (`A=1, 2, 3, ..., 10, J, Q, K`)
  const orderedHand = orderCribbageHand(handRaw);
  const target = st.rules?.target_score || 121;
  const legal = view.legal_actions || {};
  const discardedMap = st.discarded || {};
  const orderedSeats = st.seats || seats.map((s) => s.id);
  const handCounts = st.hand_counts || {};
  const cState = cribStateFor(root);
  cState.comboClearers = [];

  const phaseKey = `${me}:${st.hand_number || 0}:${view.phase}:${st.current_show?.owner || ''}:${st.current_show?.is_crib ? 'c' : 'h'}:${st.current_show?.claimed_points ?? ''}`;
  const versionChanged = cState.lastVersion !== view.version;
  const prevPositions = !ctx.newGame && versionChanged ? captureCardPositions(root) : new Map();

  if (ctx.newGame || phaseKey !== cState.lastPhaseKey) {
    cState.lastPhaseKey = phaseKey;
    cState.selectedCribIds.clear();
    cState.claimedPoints = 0;
    cState.activeComboKey = null;
  }
  cState.lastVersion = view.version;

  // Prune any selected crib ids no longer in hand
  const handIdSet = new Set(handRaw.map((c) => c.id));
  for (const id of [...cState.selectedCribIds]) {
    if (!handIdSet.has(id)) cState.selectedCribIds.delete(id);
  }

  const tracks = Array.isArray(st.tracks) && st.tracks.length
    ? st.tracks.map((t, idx) => ({
        teamId: t.team_id,
        members: t.members || t.seats || [],
        label: (t.members || t.seats || []).map((sid) => seatName(seats, sid)).join(' & ') || t.team_id,
        frontPeg: t.front_peg ?? t.score ?? 0,
        backPeg: t.back_peg ?? 0,
        skunkStatus: t.skunk_status || 'none',
        color: PEG_COLORS[idx % PEG_COLORS.length],
      }))
    : Object.entries(view.scores || {}).map(([key, score], idx) => ({
        teamId: key,
        members: [key],
        label: seatName(seats, key),
        frontPeg: score,
        backPeg: 0,
        skunkStatus: 'none',
        color: PEG_COLORS[idx % PEG_COLORS.length],
      }));

  const pegColorFor = (sid) => {
    const found = tracks.find((t) => t.members.includes(sid));
    return found ? found.color : PEG_COLORS[0];
  };

  const sendLocked = (container, payload) => {
    lockActionButtons(container);
    sendAction(payload);
  };

  const buildPegTallyPad = () => {
    const rawTracks = st.tracks || [];
    const columns = rawTracks.map((t) => ({
      id: t.team_id,
      title: (t.members || []).map((sid) => cleanSeatLabel(seats, sid, me)).join(' / '),
      isSelf: (t.members || []).includes(me),
      isWinner: st.winner_team === t.team_id,
    }));
    const events = st.recent_peg_events || [];
    const lastIdxByTeam = new Map();
    events.forEach((ev, idx) => lastIdxByTeam.set(ev.team_id, idx));

    // Pack peg events cleanly into shared rows instead of sparse single-cell zigzag rows
    const rows = [];
    let currentCells = {};
    events.forEach((ev, idx) => {
      let note = String(ev.reason || '').replace(/\s*\(?(?:claimed\s*)?\+\d+\)?$/, '');
      const apIdx = note.indexOf("'s ");
      if (apIdx >= 0) {
        const tail = note.slice(apIdx + 3);
        note = tail.charAt(0).toUpperCase() + tail.slice(1);
      }
      if (currentCells[ev.team_id]) {
        rows.push({ cells: currentCells });
        currentCells = {};
      }
      currentCells[ev.team_id] = {
        cumulative: ev.to_score,
        note,
        isCrossedOff: lastIdxByTeam.get(ev.team_id) !== idx,
        isWinnerScore: st.winner_team === ev.team_id && lastIdxByTeam.get(ev.team_id) === idx,
      };
    });
    if (Object.keys(currentCells).length) rows.push({ cells: currentCells });
    return renderPaperScorePad({ columns, rows });
  };

  const openTally = () => openPaperPadOverlay(buildPegTallyPad(), ctx.previousGames);
  ctx.setScoreSheet?.(openTally);

  const rosterKey = JSON.stringify([me, orderedSeats]);
  const sc = mountTableScaffold(root, 'cribbage', ({ parlor, dock }) => {
    const board = document.createElement('div');
    board.className = 'crib-walnut';
    board.setAttribute('role', 'button');
    board.setAttribute('tabindex', '0');
    board.setAttribute('aria-label', 'Open cribbage peg tally');
    board.title = 'Tap board to view peg tally';
    const p = parlor({
      seats,
      orderedSeatIds: orderedSeats,
      mySeatId: me,
      onlineSeatIds,
      video,
    });
    const d = dock({
      mySeatId: me,
      myName: seatName(seats, me),
      video,
      prefs,
    });
    const shell = {
      nodes: [board, p.table, d.dock],
      anchor: p.table,
      board,
      parlor: p,
      dock: d,
      lastBoardSig: '',
      latest: null,
    };
    board.onclick = () => shell.latest?.openTally?.();
    board.onkeydown = (e) => {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        shell.latest?.openTally?.();
      }
    };
    return shell;
  }, { key: rosterKey, reset: Boolean(ctx.newGame) });

  sc.latest = { openTally };

  // 2-Peg Leapfrog Walnut Board — patch lanes in place when target or peg positions change
  const boardSig = JSON.stringify([target, tracks.map((t) => [t.label, t.color, t.frontPeg, t.backPeg])]);
  if (sc.lastBoardSig !== boardSig) {
    sc.lastBoardSig = boardSig;
    const isShort = target <= 65;
    sc.board.innerHTML = isShort
      ? `<div class="crib-streets-head"><span>START</span><span>15</span><span class="skunk">30 · S</span><span>45</span><span>${target}</span></div>`
      : `<div class="crib-streets-head"><span>START</span><span>30</span><span>60</span><span class="skunk">90 · S</span><span>${target}</span></div>`;

    // Distinct position for 0 vs 1 and safe left/right bounds (>= 1.2% .. <= 98%)
    const pegPct = (score) => {
      const s = Math.min(target, Math.max(0, score));
      if (s === 0) return 2.0;
      return 3.4 + ((s - 1) / Math.max(1, target - 1)) * 94.6;
    };
    for (const laneData of tracks) {
      const fPct = pegPct(laneData.frontPeg);
      const rawBackPct = pegPct(laneData.backPeg);
      const bPct = laneData.backPeg === laneData.frontPeg
        ? Math.max(1.2, fPct - 1.1)
        : Math.max(1.2, Math.min(fPct - 1.1, rawBackPct));
      const lane = document.createElement('div');
      lane.className = 'crib-lane';
      const memberNames = laneData.members.length
        ? laneData.members.map((sid) => seatName(seats, sid))
        : [laneData.label];
      lane.innerHTML = `
        <span class="crib-lane-name" title="${escapeHtml(laneData.label)}"><span class="crib-peg-dot" style="background:${laneData.color}"></span><span class="crib-lane-name-text">${playerNameGroupHtml(memberNames, escapeHtml, ' & ')}</span></span>
        <div class="crib-track${isShort ? ' is-short' : ''}">
          <span class="crib-peg back" style="left:${bPct.toFixed(2)}%;background:${laneData.color}"></span>
          <span class="crib-peg front" style="left:${fPct.toFixed(2)}%;background:${laneData.color}"></span>
        </div>
        <span class="crib-lane-score">${laneData.frontPeg}</span>
      `;
      sc.board.append(lane);
    }
  }

  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  centerEl.style.gap = '10px';
  let discardCountEl = null;
  let discardBtnEl = null;
  let discardCribOwner = '';
  const discardNeed = legal.required_discards || (orderedSeats.length === 2 ? 2 : 1);

  if (view.phase === 'cut_for_dealer') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.textAlign = 'center';
    const cuts = (st.current_cuts && st.current_cuts.length) ? st.current_cuts : (st.last_cut_result || []);
    if (cuts.length) {
      const cutRow = document.createElement('div');
      cutRow.className = 'fch-row';
      cutRow.style.justifyContent = 'center';
      cutRow.style.marginBottom = '10px';
      for (const rec of cuts) {
        const slot = document.createElement('div');
        slot.className = 'fch-trick-slot';
        slot.append(renderCardEl(rec.card, { compact: true }));
        const who = document.createElement('span');
        who.className = 'fch-felt-label';
        const label = rec.seat === me ? 'You' : seatName(seats, rec.seat);
        who.textContent = label;
        applyPlayerNameSizing(who, label);
        slot.append(who);
        cutRow.append(slot);
      }
      well.append(cutRow);
    }
    if (myTurn) {
      const h = document.createElement('h3');
      h.style.marginBottom = '10px';
      h.textContent = 'Cut for First Deal';
      well.append(h);
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.textContent = 'Cut Deck';
      b.onclick = () => sendLocked(b, { action: 'cut_for_dealer' });
      well.append(b);
      centerEl.append(well);
    } else {
      showTableToast(root, 'Waiting for dealer cut', {
        key: `crib:cutwait:${st.hand_number || 1}`,
        duration: 3400,
      });
    }
  } else if (view.phase === 'discard_to_crib') {
    if ((st.hand_number || 1) === 1 && Array.isArray(st.last_cut_result) && st.last_cut_result.length) {
      const pieces = st.last_cut_result.map((rec) => {
        const who = rec.seat === me ? 'You' : cleanSeatLabel(seats, rec.seat, me);
        return `${who} ${cardShortLabel(rec.card)}`;
      });
      const dealerName = st.dealer === me ? 'You deal' : `${cleanSeatLabel(seats, st.dealer, me)} deals`;
      showTableToast(root, dealerName, {
        key: `crib:cutres:${st.hand_number || 1}:${pieces.join(',')}`,
        detail: `Cut: ${pieces.join(' · ')}`,
        duration: 4400,
      });
    }

    const need = discardNeed;
    const cribOwner = st.dealer === me ? 'Your Crib' : `${seatName(seats, st.dealer)}'s Crib`;
    discardCribOwner = cribOwner;
    if (myTurn) {
      const well = document.createElement('div');
      well.className = 'fch-panel bid-well';
      const head = document.createElement('div');
      head.className = 'bid-well-head';
      const title = document.createElement('h3');
      title.textContent = `Build ${cribOwner}`;
      const countSpan = document.createElement('span');
      countSpan.className = 'muted';
      countSpan.textContent = `${cState.selectedCribIds.size}/${need}`;
      discardCountEl = countSpan;
      head.append(title, countSpan);
      well.append(head);

      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.style.width = '100%';
      b.disabled = cState.selectedCribIds.size !== need;
      b.textContent = `Send ${cState.selectedCribIds.size}/${need} to ${cribOwner}`;
      b.onclick = () => {
        if (cState.selectedCribIds.size !== need) return;
        const ids = [...cState.selectedCribIds];
        cState.selectedCribIds.clear();
        sendLocked(b, { action: 'discard_to_crib', card_ids: ids });
      };
      discardBtnEl = b;
      well.append(b);
      centerEl.append(well);
    } else {
      showTableToast(root, 'Waiting for others to discard to crib', {
        key: `crib:discwait:${st.hand_number || 1}`,
        duration: 3400,
      });
    }
  } else if (view.phase === 'cut_starter') {
    if (myTurn) {
      const well = document.createElement('div');
      well.className = 'fch-panel bid-well';
      well.style.textAlign = 'center';
      well.innerHTML = '<h3 style="margin-bottom:10px">Cut Starter Card</h3>';
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.textContent = 'Cut Deck';
      b.onclick = () => sendLocked(b, { action: 'cut_starter' });
      well.append(b);
      centerEl.append(well);
    } else {
      showTableToast(root, 'Waiting for starter cut', {
        key: `crib:starterwait:${st.hand_number || 1}`,
        duration: 3400,
      });
    }
  } else if (view.phase === 'pegging') {
    const pegRow = document.createElement('div');
    pegRow.className = 'fch-row crib-peg-row';

    // Starter physically ON TOP of Stock Deck
    const stockSlot = document.createElement('div');
    stockSlot.className = 'fch-trick-slot';
    const stack = document.createElement('div');
    stack.className = 'crib-stock-stack';
    stack.append(renderCardEl(null, { back: true, compact: true }));
    if (st.starter) {
      const topStarter = renderCardEl(st.starter, { compact: true });
      topStarter.classList.add('starter-top');
      stack.append(topStarter);
    }
    stockSlot.append(stack);
    const sLbl = document.createElement('span');
    sLbl.className = 'fch-felt-label';
    sLbl.textContent = st.starter ? 'Starter' : 'Stock';
    if (st.his_heels_event) {
      const heelsDealer = st.his_heels_event.dealer === me ? 'You' : seatName(seats, st.his_heels_event.dealer);
      showTableToast(root, `His Heels +${st.his_heels_event.points}`, {
        key: `crib:heels:${st.hand_number || 1}`,
        detail: heelsDealer,
        tone: 'warning',
        duration: 4200,
      });
    }
    stockSlot.append(sLbl);
    pegRow.append(stockSlot);

    // Owner-offset played pegging stream (connected last-sequence residue after 31 / Go until next lead)
    const stream = document.createElement('div');
    stream.className = 'crib-peg-stream';
    const pile = st.pegging_pile || [];
    const residue = !pile.length && st.last_pegging_sequence?.plays?.length ? st.last_pegging_sequence : null;
    if (pile.length) {
      for (const item of pile) {
        const wrap = document.createElement('div');
        wrap.className = 'peg-card-wrap ' + (item.seat === me ? 'mine' : 'opp');
        wrap.append(renderCardEl(item.card, { compact: true }));
        stream.append(wrap);
      }
    } else if (residue) {
      stream.classList.add('is-residue');
      for (const item of residue.plays) {
        const wrap = document.createElement('div');
        wrap.className = 'peg-card-wrap ' + (item.seat === me ? 'mine' : 'opp');
        wrap.append(renderCardEl(item.card, { compact: true }));
        stream.append(wrap);
      }
      const who = residue.winner_seat === me ? 'You' : seatName(seats, residue.winner_seat);
      const detail = (residue.reasons || []).join(', ') || `Count ${residue.count}`;
      showTableToast(root, `${who} · ${detail}`, {
        key: `crib:res:${st.hand_number || 1}:${residue.winner_seat}:${residue.count}:${residue.plays.length}`,
        duration: 3200,
      });
    } else if (myTurn) {
      showTableToast(root, 'Lead any card', {
        key: `crib:lead:${st.hand_number || 1}:${st.running_count ?? 0}`,
        duration: 2800,
      });
    }
    pegRow.append(stream);

    // Quiet smoked-baize COUNT / 31 dial
    const dial = document.createElement('div');
    dial.className = 'crib-count-dial';
    dial.innerHTML = `<small>COUNT</small><strong>${st.running_count ?? 0}</strong><small>of 31</small>`;
    pegRow.append(dial);
    centerEl.append(pegRow);

    if (legal.can_go) {
      const goBtn = document.createElement('button');
      goBtn.type = 'button';
      goBtn.className = 'btn primary';
      goBtn.textContent = 'Say Go';
      goBtn.onclick = () => sendLocked(goBtn, { action: 'go' });
      centerEl.append(goBtn);
    }
  } else if (view.phase === 'show') {
    const stage = document.createElement('div');
    stage.className = 'crib-show-stage';
    const cur = st.current_show;
    let showCardsRow = null;
    if (cur) {
      const ownerLabel = possessiveSeatLabel(seats, cur.owner, me, cur.is_crib ? 'Crib' : 'Hand');
      const h = document.createElement('h3');
      h.style.margin = '0';
      h.style.fontFamily = 'ui-serif, Georgia, serif';
      h.textContent = ownerLabel;
      stage.append(h);

      if (cur.cards?.length) {
        showCardsRow = document.createElement('div');
        showCardsRow.className = 'fch-row crib-show-cards';
        for (const item of orderCribbageHand(cur.cards)) {
          showCardsRow.append(renderCardEl(item.card, { compact: false }));
        }
        if (st.starter) {
          const sep = document.createElement('div');
          sep.className = 'crib-starter-sep crib-starter-sep-lg';
          showCardsRow.append(sep);
          showCardsRow.append(renderCardEl(st.starter, { compact: false }));
        }
        stage.append(showCardsRow);

        // VerifiedAuto mode: show interactive combo chips highlighting participating card_ids
        if (st.rules?.scoring_mode !== 'count_aloud' && st.starter) {
          const items = computeCribbageShowItems(cur.cards, st.starter, Boolean(cur.is_crib));
          attachComboChips(stage, showCardsRow, items, `show:${cur.owner}:${cur.is_crib ? 'c' : 'h'}`, cState);
        }
      }

      // CountAloud claim status: announce as unobtrusive toast instead of persistent banner
      if (cur.claimed_points != null) {
        const who = cur.owner === me ? 'You' : seatName(seats, cur.owner);
        const pts = cur.claimed_points;
        showTableToast(root, `${who} claimed ${pts} ${pts === 1 ? 'point' : 'points'}`, {
          key: `crib:claim:${st.hand_number || 1}:${cur.owner}:${cur.is_crib ? 'c' : 'h'}:${pts}`,
          detail: cur.is_crib ? 'For the crib' : 'For this hand',
          duration: 4000,
        });
      }
    }

    if (legal.can_claim_count) {
      const form = document.createElement('form');
      form.className = 'fch-row crib-claim-controls';
      const inp = document.createElement('input');
      inp.type = 'number';
      inp.inputMode = 'numeric';
      inp.className = 'crib-claim-input';
      inp.min = '0';
      inp.max = '29';
      inp.value = String(cState.claimedPoints);
      inp.setAttribute('aria-label', 'Claimed hand points (0 to 29)');
      inp.oninput = () => {
        const parsed = Number.parseInt(inp.value, 10);
        cState.claimedPoints = Number.isNaN(parsed) ? 0 : Math.max(0, Math.min(29, parsed));
      };
      const btn = document.createElement('button');
      btn.type = 'submit';
      btn.className = 'btn primary';
      btn.textContent = 'Claim Points';
      form.onsubmit = (e) => {
        e.preventDefault();
        if (form.getAttribute('aria-busy') === 'true' || !form.isConnected) return;
        const parsed = Number.parseInt(inp.value, 10);
        const pts = Number.isNaN(parsed) ? 0 : Math.max(0, Math.min(29, parsed));
        cState.claimedPoints = pts;
        sendLocked(form, { action: 'claim_count', points: pts });
      };
      form.append(inp, btn);
      stage.append(form);
    } else if (legal.can_accept_count || legal.can_muggins) {
      const row = document.createElement('div');
      row.className = 'fch-row crib-claim-controls';
      if (legal.can_accept_count) {
        const acc = document.createElement('button');
        acc.type = 'button';
        acc.className = 'btn primary';
        acc.textContent = `Accept ${cur?.claimed_points ?? 0}`;
        acc.onclick = () => sendLocked(row, { action: 'accept_count' });
        row.append(acc);
      }
      if (legal.can_muggins) {
        const mug = document.createElement('button');
        mug.type = 'button';
        mug.className = 'btn';
        mug.textContent = 'Muggins!';
        mug.onclick = () => sendLocked(row, { action: 'muggins' });
        row.append(mug);
      }
      stage.append(row);
    } else if (legal.can_advance_show) {
      const adv = document.createElement('button');
      adv.type = 'button';
      adv.className = 'btn primary';
      adv.textContent = cur ? `Count ${possessiveSeatLabel(seats, cur.owner, me, cur.is_crib ? 'Crib' : 'Hand')}` : 'Count Hand';
      adv.onclick = () => sendLocked(adv, { action: 'advance_show' });
      stage.append(adv);
    }
    centerEl.append(stage);
  } else if (isSummaryPhase) {
    const feltSummary = document.createElement('div');
    feltSummary.className = 'crib-felt-summary';
    const scoredShows = st.scored_shows || [];
    if (view.finished && st.winner_team) {
      const winTrack = (st.tracks || []).find((t) => t.team_id === st.winner_team);
      const winNames = winTrack
        ? (winTrack.members || []).map((sid) => cleanSeatLabel(seats, sid, me)).join(' & ')
        : st.winner_team;
      const winScore = winTrack?.front_peg ?? winTrack?.score ?? target;
      const skunkTrack = (st.tracks || []).find((t) => t.skunk_status === 'double_skunk')
        || (st.tracks || []).find((t) => t.skunk_status === 'skunk');
      const skunkLabel = skunkTrack?.skunk_status === 'double_skunk'
        ? ' · Double Skunk'
        : (skunkTrack?.skunk_status === 'skunk' ? ' · Skunk' : '');
      const banner = document.createElement('div');
      banner.className = 'crib-felt-row';
      banner.innerHTML = `<div class="crib-felt-row-head"><span>${escapeHtml(winNames)} won${escapeHtml(skunkLabel)}</span><strong>${winScore}</strong></div>`;
      if (!scoredShows.length) {
        const lastWinEv = [...(st.recent_peg_events || [])].reverse().find((ev) => ev.team_id === st.winner_team);
        const pegOutText = st.his_heels_event
          ? `Pegged out — His Heels (+${st.his_heels_event.points})`
          : (lastWinEv?.reason ? `Pegged out — ${lastWinEv.reason}` : (view.summary || 'Pegged out before the Show'));
        const sub = document.createElement('div');
        sub.className = 'crib-felt-breakdown';
        sub.textContent = pegOutText;
        banner.append(sub);
      }
      feltSummary.append(banner);
    }

    scoredShows.forEach((sc, idx) => {
      const row = document.createElement('div');
      row.className = 'crib-felt-row';
      const lbl = possessiveSeatLabel(seats, sc.owner, me, sc.is_crib ? 'Crib' : 'Hand');
      row.innerHTML = `<div class="crib-felt-row-head"><span>${escapeHtml(lbl)}</span><strong>+${sc.awarded_points}</strong></div>`;

      if (sc.claimed_points != null) {
        const claimMeta = document.createElement('div');
        claimMeta.className = 'crib-claim-meta';
        if (sc.muggins_points > 0 && sc.muggins_by) {
          const mugName = cleanSeatLabel(seats, sc.muggins_by, me);
          claimMeta.textContent = `Claimed ${sc.claimed_points} · Muggins by ${mugName} (+${sc.muggins_points})`;
        } else if (sc.claimed_points !== sc.awarded_points) {
          claimMeta.textContent = `Claimed ${sc.claimed_points} · Scored ${sc.awarded_points}`;
        } else {
          claimMeta.textContent = `Claimed ${sc.claimed_points} · Accepted`;
        }
        row.append(claimMeta);
      }

      let cardsRow = null;
      if (sc.cards?.length) {
        cardsRow = document.createElement('div');
        cardsRow.className = 'fch-row crib-show-cards';
        for (const item of orderCribbageHand(sc.cards)) {
          cardsRow.append(renderCardEl(item.card, { compact: true }));
        }
        if (sc.starter) {
          const sep = document.createElement('div');
          sep.className = 'crib-starter-sep';
          cardsRow.append(sep, renderCardEl(sc.starter, { compact: true }));
        }
        row.append(cardsRow);
      }

      if (cardsRow && Array.isArray(sc.score?.items)) {
        attachComboChips(row, cardsRow, sc.score.items, `sum:${idx}:${sc.owner}:${sc.is_crib ? 'c' : 'h'}`, cState);
      } else {
        const bd = document.createElement('div');
        bd.className = 'crib-felt-breakdown';
        bd.textContent = sc.score?.breakdown?.length ? sc.score.breakdown.join(' · ') : 'Nineteen (0 points)';
        row.append(bd);
      }
      feltSummary.append(row);
    });
    centerEl.append(feltSummary);
    if (legal.can_next_hand) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary';
      next.style.width = 'min(420px, 100%)';
      next.textContent = 'Deal Next Hand';
      next.onclick = () => sendLocked(next, { action: 'next_hand' });
      centerEl.append(next);
    }
    replayOnTable(centerEl, view, ctx);
  }

  const turnLabel = {
    cut_for_dealer: 'CUTTING',
    discard_to_crib: 'TO CRIB',
    cut_starter: 'CUTTING',
    pegging: 'PEGGING',
    show: 'COUNTING',
  }[view.phase] || 'TURN';

  sc.parlor.arenaCenter.replaceChildren(centerEl);
  sc.parlor.patchOpponents({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
    seatProps: (seat) => {
      const isDealer = st.dealer === seat.id;
      const cribNote = isDealer && st.crib_count > 0 ? `Crib (${st.crib_count})` : '';
      return {
        isTurn: !view.finished && !isSummaryPhase && activeSeats.includes(seat.id),
        turnLabel,
        isDealer,
        pegDotColor: pegColorFor(seat.id),
        statText: '',
        cardCount: handCounts[seat.id] ?? 0,
        calloutText: cribNote || (view.phase === 'discard_to_crib' && discardedMap[seat.id] ? 'Ready' : ''),
        calloutKind: cribNote ? 'brass' : 'subtle',
      };
    },
  });

  // Bottom Player Dock: Pitch handFocus elevation across pegging & discard_to_crib
  const isDiscard = view.phase === 'discard_to_crib' && myTurn;
  const isPeg = view.phase === 'pegging' && myTurn;
  const pegPlayableSet = new Set(isPeg ? (legal.playable_card_ids || []) : []);
  const discardPlayableSet = new Set(isDiscard ? handRaw.map((c) => c.id) : []);

  const choice = isPeg
    ? createCardChoice(root, view, ctx, handRaw, pegPlayableSet, { showFallbackButton: false })
    : null;

  let fanEl = null;
  const syncCribDiscardInPlace = () => {
    if (!isDiscard) return;
    const full = discardNeed > 1 && cState.selectedCribIds.size >= discardNeed;
    if (fanEl) {
      for (const btn of fanEl.querySelectorAll('.fch-card[data-card]')) {
        const cid = Number(btn.dataset.card);
        const sel = cState.selectedCribIds.has(cid);
        const canTap = sel || !full;
        btn.classList.toggle('selected', sel);
        btn.classList.toggle('playable', canTap);
        btn.disabled = !canTap;
        btn.closest('.fch-fan-slot')?.classList.toggle('is-selected', sel);
        btn.setAttribute('aria-pressed', String(sel));
      }
    }
    if (discardCountEl) discardCountEl.textContent = `${cState.selectedCribIds.size}/${discardNeed}`;
    if (discardBtnEl) {
      discardBtnEl.disabled = cState.selectedCribIds.size !== discardNeed;
      discardBtnEl.textContent = `Send ${cState.selectedCribIds.size}/${discardNeed} to ${discardCribOwner}`;
    }
  };

  fanEl = orderedHand.length
    ? renderHeldFan(orderedHand, {
        prefs,
        playableIds: isDiscard ? discardPlayableSet : (isPeg ? pegPlayableSet : new Set()),
        selectedIds: isDiscard ? cState.selectedCribIds : (choice ? choice.selectedIds : null),
        dimNonPlayable: false,
        handFocus: true,
        choice: isPeg ? choice : null,
        onCardClick: isDiscard
          ? (card) => {
              if (cState.selectedCribIds.has(card.id)) {
                cState.selectedCribIds.delete(card.id);
              } else if (cState.selectedCribIds.size < discardNeed) {
                cState.selectedCribIds.add(card.id);
              } else if (discardNeed === 1) {
                cState.selectedCribIds.clear();
                cState.selectedCribIds.add(card.id);
              } else {
                return;
              }
              syncCribDiscardInPlace();
            }
          : null,
      })
    : null;

  if (isDiscard) {
    syncCribDiscardInPlace();
    bindRootClear(root, () => {
      if (!cState.selectedCribIds.size) return false;
      cState.selectedCribIds.clear();
      syncCribDiscardInPlace();
      return true;
    });
  } else if (view.phase === 'show' || isSummaryPhase) {
    bindRootClear(root, () => {
      if (!cState.activeComboKey) return false;
      cState.activeComboKey = null;
      let cleared = false;
      for (const fn of cState.comboClearers) {
        if (fn()) cleared = true;
      }
      return cleared;
    });
  } else if (!isPeg || !choice || !fanEl || pegPlayableSet.size === 0) {
    bindRootClear(root, () => false);
  }

  let selfCompanionEl = null;
  if (st.dealer === me && st.crib_count > 0) {
    const crib = document.createElement('div');
    crib.className = 'fch-trick-slot';
    crib.append(renderCardEl(null, { back: true, compact: true }));
    const lbl = document.createElement('span');
    lbl.className = 'fch-felt-label';
    lbl.textContent = `Crib (${st.crib_count})`;
    crib.append(lbl);
    selfCompanionEl = crib;
  }

  sc.dock.patchDock({
    mySeatId: me,
    myName: seatName(seats, me),
    video,
    isTurn: myTurn,
    turnLabel: view.phase === 'discard_to_crib' ? 'TO CRIB' : view.phase === 'show' ? 'COUNT' : 'YOUR TURN',
    isDealer: st.dealer === me,
    pegDotColor: pegColorFor(me),
    statText: '',
    calloutText: st.dealer === me && !(st.crib_count > 0) ? 'Your Crib' : '',
    calloutKind: 'subtle',
    selfCompanionEl,
    fanEl,
    utilityEl: null,
    prefs,
  });

  if (prevPositions.size > 0 && view.phase === 'pegging') {
    for (const el of root.querySelectorAll('.crib-peg-stream .fch-card[data-card]')) {
      const from = prevPositions.get(String(el.dataset.card));
      if (from) animateCardFlight(el, from, { duration: 300 });
    }
    if (fanEl) animateHandReflow(fanEl, prevPositions, { duration: 240 });
  }
}
