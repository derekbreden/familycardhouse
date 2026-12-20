import {
  renderCardEl,
  renderSeatPod,
  seatsClockwiseFrom,
  seatName,
  cleanSeatLabel,
  renderPaperScorePad,
  renderPeekingScoreEdge,
  openPaperPadOverlay,
} from './common.js';

const picks = new WeakMap();

function sameSource(a, b) {
  if (!a || !b) return false;
  if (a === b) return true;
  return a.work != null && a.work === b.work && (a.count ?? 1) === (b.count ?? 1);
}

const DECK_SWATCH = {
  crimson: '#7a1e26',
  burgundy: '#7a1e26',
  navy: '#183462',
  midnight: '#183462',
  forest: '#16523e',
  pine: '#16523e',
  amber: '#8a4e18',
  ochre: '#8a4e18',
  plum: '#5a235e',
  teal: '#145866',
  copper: '#8c3b20',
  slate: '#38485a',
};

function deckKey(name) {
  const s = String(name || '').toLowerCase();
  if (s.includes('navy') || s.includes('midnight') || s.includes('blue')) return 'midnight';
  if (s.includes('forest') || s.includes('pine') || s.includes('green') || s.includes('emerald')) return 'pine';
  if (s.includes('amber') || s.includes('ochre') || s.includes('gold')) return 'ochre';
  if (s.includes('plum') || s.includes('purple')) return 'plum';
  if (s.includes('teal') || s.includes('cyan')) return 'teal';
  if (s.includes('copper') || s.includes('rust') || s.includes('bronze')) return 'copper';
  if (s.includes('slate') || s.includes('steel') || s.includes('gray')) return 'slate';
  return 'burgundy';
}

export function renderNerts(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const players = st.players || [];
  const myBoard = players.find((p) => p.seat_id === me);
  const foundations = st.foundations || [];
  const legal = view.legal_actions || {};
  const key = JSON.stringify([me, view.phase, st.round]);
  const held = source => {
    if (source === 'nerts') return myBoard?.nerts_top;
    if (source === 'waste') return myBoard?.waste_top;
    return myBoard?.work_piles?.[source.work]?.at(-source.count);
  };
  const pick = ctx.newGame ? null : picks.get(root);
  const selectedSource = pick?.key === key && held(pick.source)?.id === pick.id ? pick.source : null;
  if (!selectedSource) picks.delete(root);

  function choose(source) {
    const card = held(source);
    if (card && !sameSource(source, selectedSource)) picks.set(root, { key, source, id: card.id });
    else picks.delete(root);
    rerender();
  }

  function move(option) {
    if (!option || !selectedSource || picks.get(root) !== pick) return;
    picks.delete(root);
    const action = option.dest_col == null ? 'play_to_foundation' : 'move_work';
    sendAction({ action, ...option });
  }

  const foundationMove = index => legal.foundation_plays?.find(option =>
    option.foundation_index === index && sameSource(option.source, selectedSource));
  const orderedIds = players.length ? players.map((p) => p.seat_id) : seats.map((s) => s.id);
  const { opponents } = seatsClockwiseFrom(seats, orderedIds, me);
  const onlineSet = new Set(onlineSeatIds || seats.map((s) => s.id));
  const boardBySeat = new Map(players.map((p) => [p.seat_id, p]));

  root.replaceChildren();

  // Top Opponent Chairs — ZERO turn beacon! Deck-back swatch + bold Nerts countdown badge!
  if (opponents.length) {
    const topRow = document.createElement('div');
    topRow.className = 'fch-perimeter-top';
    for (const seat of opponents) {
      const p = boardBySeat.get(seat.id);
      const dk = deckKey(p?.deck_back);
      topRow.append(renderSeatPod(seat, {
        isTurn: false,
        isOnline: onlineSet.has(seat.id),
        mediaState: video?.getSeatMediaState?.(seat.id),
        statText: `${view.scores?.[seat.id] ?? p?.score ?? 0} pts`,
        nertsCount: p?.nerts_count ?? 13,
        deckSwatchColor: DECK_SWATCH[dk],
        calloutText: p?.stuck_voted ? 'Stuck' : '',
        calloutKind: 'subtle',
      }));
    }
    root.append(topRow);
  }

  const history = (st.round_history && st.round_history.length)
    ? st.round_history
    : (st.last_round_summary ? [st.last_round_summary] : []);

  const buildNertsPad = () => {
    const winnerSet = new Set(st.winners || []);
    const columns = players.map((p) => ({
      id: p.seat_id,
      title: cleanSeatLabel(seats, p.seat_id, me),
      isSelf: p.seat_id === me,
      isWinner: winnerSet.has(p.seat_id),
    }));
    const lastIdx = history.length - 1;
    const rows = history.map((r, idx) => {
      const isLatest = idx === lastIdx;
      const cells = {};
      for (const s of r.seat_scores || []) {
        cells[s.seat_id] = {
          cumulative: s.cumulative_score,
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && winnerSet.has(s.seat_id),
        };
      }
      return { cells };
    });
    return renderPaperScorePad({ columns, rows });
  };
  const openScore = () => openPaperPadOverlay(buildNertsPad());
  ctx.setScoreSheet?.(openScore);

  const scoring = view.phase === 'round_summary' || view.phase === 'game_over' || Boolean(view.finished);
  if (scoring) {
    const wrap = document.createElement('div');
    wrap.style.width = 'min(560px, 100%)';
    wrap.style.margin = '12px auto';
    wrap.style.display = 'grid';
    wrap.style.gap = '12px';
    wrap.style.justifyItems = 'center';
    wrap.append(buildNertsPad());
    if (!view.finished) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary';
      next.style.width = '100%';
      next.textContent = 'Deal Next Round';
      next.onclick = () => { picks.delete(root); sendAction({ action: 'next_round' }); };
      wrap.append(next);
    }
    root.append(wrap);
    return;
  }

  // Peeking-Edge Score Sheet (hidden during round summary / game over)
  const priorsFor = (sid) => history
    .map((r) => (r.seat_scores || []).find((s) => s.seat_id === sid)?.cumulative_score)
    .filter((v) => v != null)
    .slice(0, -1)
    .slice(-2);
  const nextOpp = opponents[0];
  root.append(renderPeekingScoreEdge({
    mode: 'individual',
    myLabel: cleanSeatLabel(seats, me, me),
    myScore: view.scores?.[me] ?? myBoard?.score ?? 0,
    myPriorScores: priorsFor(me),
    nextLabel: nextOpp ? cleanSeatLabel(seats, nextOpp.id, me) : '',
    nextScore: nextOpp ? (view.scores?.[nextOpp.id] ?? boardBySeat.get(nextOpp.id)?.score ?? 0) : null,
    nextPriorScores: nextOpp ? priorsFor(nextOpp.id) : [],
    onClick: openScore,
  }));

  // Bare-baize Shared Center Ace Foundations (no dark bordered tray box or title!)
  const aceArea = document.createElement('div');
  aceArea.className = 'nerts-ace-area';

  const riverRow = document.createElement('div');
  riverRow.className = 'fch-row nerts-ace-row';

  const newAce = document.createElement('button');
  newAce.type = 'button';
  const ace = foundationMove(null);
  newAce.className = ace ? 'btn primary' : 'btn subtle';
  newAce.disabled = !ace;
  newAce.textContent = '+ Start Ace';
  newAce.onclick = () => move(ace);
  riverRow.append(newAce);

  const lastPlayIdx = st.last_foundation_play?.foundation_index ?? null;
  for (const pile of foundations) {
    const top = pile.cards?.[pile.cards.length - 1]?.card;
    if (!top) continue;
    const option = foundationMove(pile.index);
    const card = renderCardEl(top, {
      compact: true,
      playable: Boolean(option),
      onClick: option ? () => move(option) : null,
    });
    if (option) card.classList.add('accepts-card');
    if (lastPlayIdx === pile.index) card.classList.add('just-landed');
    riverRow.append(card);
  }
  aceArea.append(riverRow);
  root.append(aceArea);

  if (!myBoard) return;
  const myDeckKey = deckKey(myBoard.deck_back);

  // Personal Tableau: Nerts Pile + 4 Vertical `.cascade-top` Work Columns!
  const split = document.createElement('div');
  split.className = 'nerts-board-split';

  const nertsCol = document.createElement('div');
  nertsCol.className = 'nerts-work-col';
  nertsCol.innerHTML = `<span class="muted" style="font-weight:800">NERTS · ${myBoard.nerts_count}</span>`;
  if (myBoard.nerts_top) {
    const isSel = selectedSource === 'nerts';
    nertsCol.append(renderCardEl(myBoard.nerts_top, {
      compact: true,
      playable: true,
      selected: isSel,
      onClick: () => choose('nerts'),
    }));
  } else {
    const callBtn = document.createElement('button');
    callBtn.type = 'button';
    callBtn.className = 'btn primary';
    callBtn.textContent = 'NERTS!';
    callBtn.onclick = () => sendAction({ action: 'call_nerts' });
    nertsCol.append(callBtn);
  }
  split.append(nertsCol);

  const workGrid = document.createElement('div');
  workGrid.className = 'nerts-work-grid';
  (myBoard.work_piles || []).slice(0, 4).forEach((pile, colIdx) => {
    const col = document.createElement('div');
    col.className = 'nerts-work-col';

    const drop = legal.work_moves?.find(option =>
      option.dest_col === colIdx && sameSource(option.source, selectedSource));
    if (!pile.length) {
      const empty = document.createElement('button');
      empty.type = 'button';
      empty.className = 'fch-card cascade-top dimmed';
      empty.style.background = 'var(--chrome-bg)';
      empty.style.border = '1px dashed var(--chrome-hairline)';
      empty.disabled = !drop;
      if (drop) empty.classList.add('accepts-card');
      empty.onclick = () => move(drop);
      col.append(empty);
    } else {
      const stack = document.createElement('div');
      stack.className = 'nerts-work-stack';
      pile.forEach((card, cardIdx) => {
        const countFromHere = pile.length - cardIdx;
        const isSel = typeof selectedSource === 'object'
          && selectedSource?.work === colIdx
          && cardIdx >= pile.length - (selectedSource.count || 1);
        const source = { work: colIdx, count: countFromHere };
        const target = drop && countFromHere === 1;
        const face = renderCardEl(card, {
          displayMode: 'cascadeTop',
          playable: true,
          selected: isSel,
          onClick: () => target ? move(drop) : choose(source),
        });
        if (target) face.classList.add('accepts-card');
        stack.append(face);
      });
      col.append(stack);
    }
    workGrid.append(col);
  });
  split.append(workGrid);
  root.append(split);

  // Bottom Row: Symmetric 4:3 Self-Chair (NO Turn Beacon!) + Stock Flip + 3-Card Overlapped Waste Fan
  const bottom = document.createElement('div');
  bottom.className = 'fch-row';
  bottom.style.justifyContent = 'space-between';
  bottom.style.alignItems = 'flex-end';
  bottom.style.padding = '8px 12px 4px';

  bottom.append(renderSeatPod(
    { id: me, name: seatName(seats, me) },
    {
      isSelf: true,
      isTurn: false,
      isOnline: true,
      mediaState: video?.getSeatMediaState?.(me),
      statText: `${view.scores?.[me] ?? myBoard.score ?? 0} pts`,
      nertsCount: null,
      deckSwatchColor: DECK_SWATCH[myDeckKey],
    },
  ));

  const swGroup = document.createElement('div');
  swGroup.className = 'fch-row';
  swGroup.style.gap = '16px';

  const stockWrap = document.createElement('div');
  stockWrap.className = 'fch-trick-slot';
  if (myBoard.stock_count > 0) {
    stockWrap.append(renderCardEl(null, {
      back: true,
      compact: true,
      deckBack: myDeckKey,
      playable: legal.can_flip_stock,
      onClick: legal.can_flip_stock ? () => { picks.delete(root); sendAction({ action: 'flip_stock' }); } : null,
    }));
  } else {
    const rec = document.createElement('button');
    rec.type = 'button';
    rec.className = 'fch-card compact nerts-recycle-slot';
    rec.disabled = !legal.can_flip_stock;
    rec.textContent = '↻';
    rec.title = 'Recycle waste to stock';
    rec.setAttribute('aria-label', 'Recycle waste to stock');
    rec.onclick = legal.can_flip_stock ? () => { picks.delete(root); sendAction({ action: 'flip_stock' }); } : null;
    stockWrap.append(rec);
  }
  const stLbl = document.createElement('span');
  stLbl.className = 'muted';
  stLbl.textContent = myBoard.stock_count > 0 ? `Stock ${myBoard.stock_count}` : 'Recycle';
  stockWrap.append(stLbl);
  swGroup.append(stockWrap);

  const wasteWrap = document.createElement('div');
  wasteWrap.className = 'fch-trick-slot';
  const fan = document.createElement('div');
  fan.className = 'nerts-waste-fan';
  const wasteCards = myBoard.waste_fan?.length ? myBoard.waste_fan : (myBoard.waste_top ? [myBoard.waste_top] : []);
  if (!wasteCards.length) {
    const empty = document.createElement('div');
    empty.className = 'fch-card compact dimmed';
    empty.style.background = 'var(--chrome-bg)';
    empty.style.border = '1px solid var(--chrome-hairline)';
    fan.append(empty);
  } else {
    wasteCards.forEach((card, idx) => {
      const isTop = idx === wasteCards.length - 1;
      fan.append(renderCardEl(card, {
        compact: true,
        playable: isTop,
        selected: isTop && selectedSource === 'waste',
        onClick: isTop ? () => choose('waste') : null,
      }));
    });
  }
  wasteWrap.append(fan);
  const wLbl = document.createElement('span');
  wLbl.className = 'muted';
  wLbl.textContent = `Waste ${myBoard.waste_count}`;
  wasteWrap.append(wLbl);
  swGroup.append(wasteWrap);

  const stuckBtn = document.createElement('button');
  stuckBtn.type = 'button';
  stuckBtn.className = myBoard.stuck_voted ? 'pill nerts-stuck-btn' : 'btn subtle nerts-stuck-btn';
  if (myBoard.stuck_voted) {
    stuckBtn.setAttribute('aria-pressed', 'true');
    stuckBtn.disabled = true;
  }
  stuckBtn.textContent = myBoard.stuck_voted ? 'Stuck ✓' : 'Stuck?';
  stuckBtn.onclick = () => { if (!myBoard.stuck_voted) sendAction({ action: 'vote_stuck' }); };
  swGroup.append(stuckBtn);

  bottom.append(swGroup);
  root.append(bottom);
}
