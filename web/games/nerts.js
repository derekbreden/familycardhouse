import { renderCardEl, renderScoreBar, seatName, SUIT_SYMBOLS, RANK_LABELS } from './common.js';

let selectedSource = null;

export function renderNerts(root, view, { seats, sendAction }) {
  const st = view.state || {};
  const me = view.seat;
  const players = st.players || [];
  const myBoard = players.find((p) => p.seat_id === me);
  const foundations = st.foundations || [];

  root.replaceChildren();
  root.append(renderScoreBar(view.scores, seats));

  if (view.phase === 'round_summary' || view.finished) {
    const panel = document.createElement('div');
    panel.className = 'fch-panel';
    const summary = st.last_round_summary;
    panel.innerHTML = `<h3>Round ${st.round || 1} finished</h3><p>${st.last_event || ''}</p>`;
    if (summary?.seats) {
      const ul = document.createElement('ul');
      for (const row of summary.seats) {
        const li = document.createElement('li');
        li.textContent = `${seatName(seats, row.seat_id)}: +${row.foundation_cards} foundation, −${row.remaining_nerts * 2} Nerts left → ${row.round_delta >= 0 ? '+' : ''}${row.round_delta} (total ${row.total_score})`;
        ul.append(li);
      }
      panel.append(ul);
    }
    if (!view.finished) {
      const nextBtn = document.createElement('button');
      nextBtn.type = 'button';
      nextBtn.className = 'btn primary';
      nextBtn.textContent = 'Deal next round';
      nextBtn.onclick = () => {
        selectedSource = null;
        sendAction({ action: 'next_round' });
      };
      panel.append(nextBtn);
    }
    root.append(panel);
    return;
  }

  // Shared center Ace foundation rivers
  const center = document.createElement('div');
  center.className = 'fch-panel';
  center.innerHTML = `<div class="fch-row" style="justify-content:space-between;margin-bottom:8px"><strong>Shared Ace Rivers (${foundations.length})</strong><span class="muted" style="color:#d6e3dd">Click a card in your board, then click a river or Start Ace Pile</span></div>`;
  const riverRow = document.createElement('div');
  riverRow.className = 'fch-row';

  const newAceBtn = document.createElement('button');
  newAceBtn.type = 'button';
  newAceBtn.className = 'btn subtle';
  newAceBtn.style.color = '#fff5d7';
  newAceBtn.textContent = '+ Start Ace pile';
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
  center.append(riverRow);
  root.append(center);

  // My board
  if (myBoard) {
    const mine = document.createElement('div');
    mine.className = 'fch-panel';
    mine.style.marginTop = '12px';

    const topControls = document.createElement('div');
    topControls.className = 'fch-row';
    topControls.style.justifyContent = 'space-between';
    topControls.style.marginBottom = '10px';
    topControls.innerHTML = `<strong>Your table · Nerts pile: ${myBoard.nerts_count} · Stock: ${myBoard.stock_count}</strong>`;

    const actions = document.createElement('div');
    actions.className = 'fch-row';

    const flipBtn = document.createElement('button');
    flipBtn.type = 'button';
    flipBtn.className = 'btn';
    flipBtn.textContent = myBoard.stock_count > 0 ? 'Flip 3' : 'Recycle waste';
    flipBtn.onclick = () => { selectedSource = null; sendAction({ action: 'flip_stock' }); };
    actions.append(flipBtn);

    const stuckBtn = document.createElement('button');
    stuckBtn.type = 'button';
    stuckBtn.className = 'btn subtle';
    stuckBtn.style.color = '#fff5d7';
    stuckBtn.textContent = myBoard.stuck_voted ? 'Stuck voted ✓' : 'Stuck?';
    stuckBtn.onclick = () => sendAction({ action: 'vote_stuck' });
    actions.append(stuckBtn);

    if (myBoard.can_call_nerts) {
      const nertsBtn = document.createElement('button');
      nertsBtn.type = 'button';
      nertsBtn.className = 'btn accent';
      nertsBtn.textContent = 'NERTS!';
      nertsBtn.onclick = () => sendAction({ action: 'call_nerts' });
      actions.append(nertsBtn);
    }
    topControls.append(actions);
    mine.append(topControls);

    const row = document.createElement('div');
    row.className = 'fch-row';
    row.style.alignItems = 'flex-start';
    row.style.gap = '16px';

    // Nerts top + Waste top
    const pilesBox = document.createElement('div');
    pilesBox.className = 'fch-row';
    if (myBoard.nerts_top) {
      const nWrap = document.createElement('div');
      nWrap.innerHTML = `<div class="muted" style="color:#f4d59a;text-align:center;margin-bottom:4px">Nerts (${myBoard.nerts_count})</div>`;
      nWrap.append(renderCardEl(myBoard.nerts_top, {
        playable: true,
        selected: selectedSource === 'nerts',
        onClick: () => { selectedSource = selectedSource === 'nerts' ? null : 'nerts'; renderNerts(root, view, { seats, sendAction }); },
      }));
      pilesBox.append(nWrap);
    }
    if (myBoard.waste_top) {
      const wWrap = document.createElement('div');
      wWrap.innerHTML = `<div class="muted" style="color:#d6e3dd;text-align:center;margin-bottom:4px">Waste (${myBoard.waste_count})</div>`;
      wWrap.append(renderCardEl(myBoard.waste_top, {
        playable: true,
        selected: selectedSource === 'waste',
        onClick: () => { selectedSource = selectedSource === 'waste' ? null : 'waste'; renderNerts(root, view, { seats, sendAction }); },
      }));
      pilesBox.append(wWrap);
    }
    row.append(pilesBox);

    // 4 work columns
    const workRow = document.createElement('div');
    workRow.className = 'fch-row';
    workRow.style.alignItems = 'flex-start';
    (myBoard.work_piles || []).forEach((col, colIdx) => {
      const colEl = document.createElement('div');
      colEl.style.display = 'grid';
      colEl.style.gap = '4px';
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
        empty.className = 'fch-card back playable';
        empty.textContent = 'Drop';
        empty.onclick = () => {
          if (selectedSource) {
            sendAction({ action: 'move_work', source: selectedSource, dest_col: colIdx });
            selectedSource = null;
          }
        };
        colEl.append(empty);
      } else {
        col.forEach((card, cardIdx) => {
          const count = col.length - cardIdx;
          const isSel = selectedSource && typeof selectedSource === 'object' && selectedSource.work === colIdx;
          colEl.append(renderCardEl(card, {
            playable: true,
            selected: isSel && cardIdx === col.length - 1,
            onClick: () => {
              if (selectedSource && !(typeof selectedSource === 'object' && selectedSource.work === colIdx)) {
                sendAction({ action: 'move_work', source: selectedSource, dest_col: colIdx });
                selectedSource = null;
              } else {
                selectedSource = { work: colIdx, count };
                renderNerts(root, view, { seats, sendAction });
              }
            },
          }));
        });
      }
      workRow.append(colEl);
    });
    row.append(workRow);
    mine.append(row);
    root.append(mine);
  }
}
