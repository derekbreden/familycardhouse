import {
  SUIT_SYMBOLS,
  RANK_LABELS,
  renderCardEl,
  renderSeatPod,
  renderSelfSeatRow,
  seatsClockwiseFrom,
  seatName,
  escapeHtml,
} from './common.js';

let selectedSource = null;

export function renderNerts(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const players = st.players || [];
  const myBoard = players.find((p) => p.seat_id === me);
  const foundations = st.foundations || [];
  const orderedIds = players.length ? players.map((p) => p.seat_id) : seats.map((s) => s.id);
  const { opponents } = seatsClockwiseFrom(seats, orderedIds, me);
  const onlineSet = new Set(onlineSeatIds || seats.map((s) => s.id));
  const boardBySeat = new Map(players.map((p) => [p.seat_id, p]));

  root.replaceChildren();

  // Parlor Table Shell with Top Opponent Arc + Stitched Center Ace Piles
  const table = document.createElement('div');
  table.className = 'fch-parlor-table';
  table.style.minHeight = 'auto';

  if (opponents.length) {
    const topRow = document.createElement('div');
    topRow.className = 'fch-perimeter-top';
    for (const seat of opponents) {
      const p = boardBySeat.get(seat.id);
      const nertsLeft = p?.nerts_count ?? 0;
      const score = view.scores?.[seat.id] ?? p?.score ?? 0;
      topRow.append(renderSeatPod(seat, {
        isOnline: onlineSet.has(seat.id),
        mediaState: video?.getSeatMediaState?.(seat.id),
        statText: `${nertsLeft} Nerts · ${score} pts`,
        calloutText: p?.stuck_voted ? 'Stuck?' : (nertsLeft <= 3 && view.phase !== 'round_summary' ? `${nertsLeft} left!` : ''),
        calloutKind: p?.stuck_voted ? 'subtle' : 'alert',
      }));
    }
    table.append(topRow);
  }

  // Round Summary (continuous seated table!)
  if (view.phase === 'round_summary' || view.finished) {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.margin = '0 auto';
    const summary = st.last_round_summary;
    well.innerHTML = `
      <div class="bid-well-head">
        <h3>${view.finished ? 'Match Complete' : `Round ${st.round || 1} Complete`}</h3>
        <span class="muted">${escapeHtml(st.last_event || '')}</span>
      </div>
    `;
    if (summary?.seats) {
      const tbl = document.createElement('table');
      tbl.className = 'ledger-table';
      tbl.innerHTML = `<thead><tr><th>Player</th><th class="num">Aces</th><th class="num">Nerts Left</th><th class="num">Round</th><th class="num">Total</th></tr></thead><tbody></tbody>`;
      const tbody = tbl.querySelector('tbody');
      for (const row of summary.seats) {
        const tr = document.createElement('tr');
        if (row.seat_id === me) tr.className = 'is-me';
        const dCls = row.round_delta >= 0 ? 'pos' : 'neg';
        tr.innerHTML = `
          <td>${escapeHtml(seatName(seats, row.seat_id))}</td>
          <td class="num pos">+${row.foundation_cards}</td>
          <td class="num neg">−${row.remaining_nerts * 2}</td>
          <td class="num ${dCls}">${row.round_delta >= 0 ? '+' : ''}${row.round_delta}</td>
          <td class="num">${row.total_score}</td>
        `;
        tbody.append(tr);
      }
      well.append(tbl);
    }
    if (!view.finished) {
      const nextBtn = document.createElement('button');
      nextBtn.type = 'button';
      nextBtn.className = 'btn primary';
      nextBtn.style.width = '100%';
      nextBtn.style.marginTop = '12px';
      nextBtn.textContent = 'Deal Next Round';
      nextBtn.onclick = () => {
        selectedSource = null;
        sendAction({ action: 'next_round' });
      };
      well.append(nextBtn);
    }
    table.append(well);
    root.append(table);
    return;
  }

  // Center Ace Piles Tray (stitched felt tray)
  const aceTray = document.createElement('div');
  aceTray.className = 'nerts-ace-tray';

  const trayHead = document.createElement('div');
  trayHead.className = 'fch-row';
  trayHead.style.justifyContent = 'space-between';
  trayHead.style.marginBottom = '10px';
  trayHead.innerHTML = `<strong>Center Ace Piles (${foundations.length})</strong>`;

  const trayRight = document.createElement('div');
  trayRight.className = 'fch-row';

  const myScoreChip = document.createElement('span');
  myScoreChip.className = 'muted';
  myScoreChip.style.fontWeight = '700';
  myScoreChip.textContent = `Score: ${view.scores?.[me] ?? myBoard?.score ?? 0}`;
  trayRight.append(myScoreChip);

  if (myBoard) {
    const stuckBtn = document.createElement('button');
    stuckBtn.type = 'button';
    stuckBtn.className = myBoard.stuck_voted ? 'pill' : 'btn subtle';
    if (myBoard.stuck_voted) stuckBtn.setAttribute('aria-pressed', 'true');
    stuckBtn.style.padding = '5px 11px';
    stuckBtn.style.fontSize = '.82rem';
    stuckBtn.textContent = myBoard.stuck_voted ? 'Stuck ✓' : 'Stuck?';
    stuckBtn.onclick = () => sendAction({ action: 'vote_stuck' });
    trayRight.append(stuckBtn);

    if (myBoard.can_call_nerts) {
      const nertsBtn = document.createElement('button');
      nertsBtn.type = 'button';
      nertsBtn.className = 'btn accent';
      nertsBtn.textContent = 'CALL NERTS!';
      nertsBtn.onclick = () => sendAction({ action: 'call_nerts' });
      trayRight.append(nertsBtn);
    }
  }
  trayHead.append(trayRight);
  aceTray.append(trayHead);

  const riverRow = document.createElement('div');
  riverRow.className = 'fch-row';
  riverRow.style.justifyContent = 'center';

  const newAceBtn = document.createElement('button');
  newAceBtn.type = 'button';
  newAceBtn.className = selectedSource ? 'btn primary' : 'btn subtle';
  newAceBtn.disabled = !selectedSource;
  newAceBtn.textContent = '+ Start Ace';
  newAceBtn.onclick = () => {
    if (!selectedSource) return;
    sendAction({ action: 'play_to_foundation', source: selectedSource, foundation_index: null });
    selectedSource = null;
  };
  riverRow.append(newAceBtn);

  for (const pile of foundations) {
    const topCard = pile.cards?.[pile.cards.length - 1]?.card || {
      face: { kind: 'standard', suit: pile.suit, rank: pile.top_rank },
    };
    const btn = renderCardEl(topCard, {
      compact: true,
      playable: Boolean(selectedSource),
      onClick: () => {
        if (!selectedSource) return;
        sendAction({ action: 'play_to_foundation', source: selectedSource, foundation_index: pile.index });
        selectedSource = null;
      },
    });
    btn.title = `${SUIT_SYMBOLS[pile.suit] || ''} ${RANK_LABELS[pile.top_rank] || pile.top_rank} (${pile.count} cards)`;
    riverRow.append(btn);
  }
  aceTray.append(riverRow);
  table.append(aceTray);
  root.append(table);

  // Self Seat Anchor (Nerts is simultaneous real-time, so no single-seat turn beacon!)
  root.append(renderSelfSeatRow({
    mySeatId: me,
    myName: seatName(seats, me),
    isTurn: false,
    statText: myBoard ? `Nerts: ${myBoard.nerts_count} · Stock: ${myBoard.stock_count}` : '',
    statusText: selectedSource ? 'Tap Ace pile or column' : 'Real-time solitaire',
  }));

  // My Personal Nerts Board
  if (myBoard) {
    const mine = document.createElement('div');
    mine.className = 'fch-panel nerts-board-split';

    // Left cluster: Nerts Pile + Stock + Waste
    const leftPiles = document.createElement('div');
    leftPiles.className = 'fch-row';
    leftPiles.style.alignItems = 'flex-start';
    leftPiles.style.gap = '12px';

    // Nerts Pile
    const nSlot = document.createElement('div');
    nSlot.className = 'fch-trick-slot';
    nSlot.innerHTML = `<span class="fch-trick-who" style="color:var(--brass)">Nerts (${myBoard.nerts_count})</span>`;
    if (myBoard.nerts_top) {
      nSlot.append(renderCardEl(myBoard.nerts_top, {
        playable: true,
        selected: selectedSource === 'nerts',
        onClick: () => {
          selectedSource = selectedSource === 'nerts' ? null : 'nerts';
          rerender();
        },
      }));
    } else {
      const done = document.createElement('button');
      done.type = 'button';
      done.className = 'btn accent';
      done.style.minHeight = '92px';
      done.textContent = 'NERTS!';
      done.onclick = () => sendAction({ action: 'call_nerts' });
      nSlot.append(done);
    }
    leftPiles.append(nSlot);

    // Stock (click card back directly to flip 3 / recycle!)
    const sSlot = document.createElement('div');
    sSlot.className = 'fch-trick-slot';
    sSlot.innerHTML = `<span class="fch-trick-who">${myBoard.stock_count > 0 ? `Flip 3 (${myBoard.stock_count})` : 'Recycle'}</span>`;
    sSlot.append(renderCardEl(null, {
      back: true,
      playable: true,
      onClick: () => {
        selectedSource = null;
        sendAction({ action: 'flip_stock' });
      },
    }));
    leftPiles.append(sSlot);

    // Waste Top
    const wSlot = document.createElement('div');
    wSlot.className = 'fch-trick-slot';
    wSlot.innerHTML = `<span class="fch-trick-who">Waste (${myBoard.waste_count})</span>`;
    if (myBoard.waste_top) {
      wSlot.append(renderCardEl(myBoard.waste_top, {
        playable: true,
        selected: selectedSource === 'waste',
        onClick: () => {
          selectedSource = selectedSource === 'waste' ? null : 'waste';
          rerender();
        },
      }));
    } else {
      const empty = document.createElement('div');
      empty.className = 'fch-card dimmed';
      empty.style.background = 'rgba(6, 25, 20, 0.45)';
      empty.style.border = '1.5px dashed var(--hairline)';
      empty.style.fontSize = '12px';
      empty.style.color = 'var(--text-muted)';
      empty.textContent = 'Empty';
      wSlot.append(empty);
    }
    leftPiles.append(wSlot);
    mine.append(leftPiles);

    // Right cluster: 4 Work Columns
    const workGrid = document.createElement('div');
    workGrid.className = 'nerts-work-grid';
    (myBoard.work_piles || []).forEach((col, colIdx) => {
      const colEl = document.createElement('div');
      colEl.style.display = 'flex';
      colEl.style.flexDirection = 'column';
      colEl.style.alignItems = 'center';
      colEl.style.gap = '6px';

      const head = document.createElement('button');
      head.type = 'button';
      head.className = 'pill';
      head.textContent = `Col ${colIdx + 1}`;
      head.onclick = () => {
        if (selectedSource) {
          sendAction({ action: 'move_work', source: selectedSource, dest_col: colIdx });
          selectedSource = null;
        }
      };
      colEl.append(head);

      if (col.length === 0) {
        const empty = document.createElement('button');
        empty.type = 'button';
        empty.className = 'fch-card compact';
        empty.style.background = 'rgba(6, 25, 20, 0.45)';
        empty.style.border = '1.5px dashed var(--hairline-strong)';
        empty.style.color = selectedSource ? 'var(--brass)' : 'var(--text-muted)';
        empty.style.fontSize = '12px';
        empty.textContent = selectedSource ? 'Drop' : 'Open';
        empty.onclick = () => {
          if (selectedSource) {
            sendAction({ action: 'move_work', source: selectedSource, dest_col: colIdx });
            selectedSource = null;
          }
        };
        colEl.append(empty);
      } else {
        const stack = document.createElement('div');
        stack.style.display = 'flex';
        stack.style.flexDirection = 'column';
        stack.style.alignItems = 'center';
        col.forEach((card, cardIdx) => {
          const count = col.length - cardIdx;
          const isSel = selectedSource && typeof selectedSource === 'object'
            && selectedSource.work === colIdx
            && cardIdx >= col.length - selectedSource.count;
          const node = renderCardEl(card, {
            compact: true,
            playable: true,
            selected: isSel,
            onClick: () => {
              if (selectedSource && !(typeof selectedSource === 'object' && selectedSource.work === colIdx)) {
                sendAction({ action: 'move_work', source: selectedSource, dest_col: colIdx });
                selectedSource = null;
              } else if (isSel && cardIdx === col.length - 1) {
                selectedSource = null;
                rerender();
              } else {
                selectedSource = { work: colIdx, count };
                rerender();
              }
            },
          });
          if (cardIdx > 0) node.style.marginTop = '-42px';
          stack.append(node);
        });
        colEl.append(stack);
      }
      workGrid.append(colEl);
    });
    mine.append(workGrid);
    root.append(mine);
  }
}
