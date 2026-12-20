import {
  renderCardEl,
  renderSeatPod,
  seatsClockwiseFrom,
  seatName,
  cleanSeatLabel,
  renderPaperScorePad,
  openPaperPadOverlay,
  escapeHtml,
} from './common.js';

const picks = new WeakMap();

function sameSource(a, b) {
  if (!a || !b) return false;
  if (a === b) return true;
  return a.work != null && a.work === b.work && (a.count ?? 1) === (b.count ?? 1);
}

const DECK_SWATCH = {
  burgundy: '#7a1e26',
  midnight: '#183462',
  pine: '#16523e',
  ochre: '#8a4e18',
};

function deckKey(name) {
  const s = String(name || '').toLowerCase();
  if (s.includes('blue') || s.includes('midnight') || s.includes('navy')) return 'midnight';
  if (s.includes('green') || s.includes('pine') || s.includes('emerald')) return 'pine';
  if (s.includes('gold') || s.includes('ochre') || s.includes('amber')) return 'ochre';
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

  const buildNertsPad = () => {
    const winnerSet = new Set(st.winners || []);
    const columns = players.map((p) => ({
      id: p.seat_id,
      title: cleanSeatLabel(seats, p.seat_id, me),
      isSelf: p.seat_id === me,
      isWinner: winnerSet.has(p.seat_id),
    }));
    const history = (st.round_history && st.round_history.length)
      ? st.round_history
      : (st.last_round_summary ? [st.last_round_summary] : []);
    const lastIdx = history.length - 1;
    const rows = history.map((r, idx) => {
      const isLatest = idx === lastIdx;
      const cells = {};
      for (const s of r.seat_scores || []) {
        cells[s.seat_id] = {
          cumulative: s.cumulative_score,
          delta: s.round_delta,
          note: s.seat_id === r.caller_seat ? '★ Nerts' : '',
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && winnerSet.has(s.seat_id),
        };
      }
      return { marginLabel: String(r.round ?? (idx + 1)), cells };
    });
    return renderPaperScorePad({
      title: 'Nerts Score Pad',
      subtitle: `Round ${st.round || 1}`,
      targetLabel: `to ${st.rules?.target_score ?? 100}`,
      columns,
      rows,
      emptyPrompt: 'Scores will be tallied here when someone calls Nerts.',
      showSpareLines: !view.finished,
    });
  };

  if (view.phase === 'round_summary' || view.finished) {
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

  // Shared Center Ace Rivers
  const aceTray = document.createElement('div');
  aceTray.className = 'nerts-ace-tray';
  const head = document.createElement('div');
  head.className = 'fch-row';
  head.style.justifyContent = 'space-between';
  head.style.marginBottom = '8px';
  head.innerHTML = `<strong>Center Ace Rivers (${foundations.length})</strong>`;

  const headRight = document.createElement('div');
  headRight.className = 'fch-row';
  if (myBoard) {
    const stuckBtn = document.createElement('button');
    stuckBtn.type = 'button';
    stuckBtn.className = myBoard.stuck_voted ? 'pill' : 'btn subtle';
    if (myBoard.stuck_voted) stuckBtn.setAttribute('aria-pressed', 'true');
    stuckBtn.textContent = myBoard.stuck_voted ? 'Stuck ✓' : 'Stuck?';
    stuckBtn.onclick = () => sendAction({ action: 'vote_stuck' });
    headRight.append(stuckBtn);

    if (myBoard.can_call_nerts) {
      const callBtn = document.createElement('button');
      callBtn.type = 'button';
      callBtn.className = 'btn primary';
      callBtn.textContent = 'CALL NERTS!';
      callBtn.onclick = () => sendAction({ action: 'call_nerts' });
      headRight.append(callBtn);
    }
  }
  const padBtn = document.createElement('button');
  padBtn.type = 'button';
  padBtn.className = 'pill';
  padBtn.textContent = 'Score Pad';
  padBtn.onclick = () => openPaperPadOverlay(buildNertsPad());
  headRight.append(padBtn);
  head.append(headRight);
  aceTray.append(head);

  const riverRow = document.createElement('div');
  riverRow.className = 'fch-row';
  riverRow.style.justifyContent = 'center';

  const newAce = document.createElement('button');
  newAce.type = 'button';
  const ace = foundationMove(null);
  newAce.className = ace ? 'btn primary' : 'btn subtle';
  newAce.disabled = !ace;
  newAce.textContent = '+ Start Ace';
  newAce.onclick = () => move(ace);
  riverRow.append(newAce);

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
    riverRow.append(card);
  }
  aceTray.append(riverRow);
  root.append(aceTray);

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
    col.innerHTML = `<span class="muted">Col ${colIdx + 1}</span>`;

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
      nertsCount: myBoard.nerts_count,
      deckSwatchColor: DECK_SWATCH[myDeckKey],
    },
  ));

  const swGroup = document.createElement('div');
  swGroup.className = 'fch-row';
  swGroup.style.gap = '16px';

  const stockWrap = document.createElement('div');
  stockWrap.className = 'fch-trick-slot';
  stockWrap.append(renderCardEl(null, {
    back: true,
    compact: true,
    deckBack: myDeckKey,
    playable: legal.can_flip_stock,
    onClick: legal.can_flip_stock ? () => { picks.delete(root); sendAction({ action: 'flip_stock' }); } : null,
  }));
  const stLbl = document.createElement('span');
  stLbl.className = 'muted';
  stLbl.textContent = `Stock ${myBoard.stock_count}`;
  stockWrap.append(stLbl);
  swGroup.append(stockWrap);

  const wasteWrap = document.createElement('div');
  wasteWrap.className = 'fch-trick-slot';
  const fan = document.createElement('div');
  fan.className = 'nerts-waste-fan';
  const wasteCards = (myBoard.waste_fan || (myBoard.waste_top ? [myBoard.waste_top] : [])).slice(-3);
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

  bottom.append(swGroup);
  root.append(bottom);
}
