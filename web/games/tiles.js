import { renderSeatPod, seatName, escapeHtml } from './common.js';

let selectedTileId = null;
let pendingPlacements = []; // [{ tile_id, letter, points, row, col, assigned_letter }]
let blankPickTarget = null; // { tile, row, col }
let zoomed = false;
let confirmPass = false;
let lastMoveKey = '';

const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('');

export function renderTiles(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const myTurn = activeSeats.includes(me) && view.phase === 'playing';
  const rack = st.my_rack || st.your_rack || st.rack || [];
  const board = st.board || [];
  const lookup = st.last_challenge_lookup || st.last_lookup;
  const dictCheck = st.last_dictionary_check;
  const legal = view.legal_actions || {};
  const rackCounts = st.rack_counts || {};
  const onlineSet = new Set(onlineSeatIds || seats.map((s) => s.id));
  const orderedIds = st.seats || seats.map((s) => s.id);

  // Drop stale local state when move advances
  const moveKey = `${st.move_number || 0}:${view.phase}`;
  if (moveKey !== lastMoveKey) {
    lastMoveKey = moveKey;
    confirmPass = false;
    blankPickTarget = null;
  }
  const rackIds = new Set(rack.map((t) => t.id));
  pendingPlacements = pendingPlacements.filter((p) => rackIds.has(p.tile_id));
  if (selectedTileId && !rackIds.has(selectedTileId)) selectedTileId = null;

  root.replaceChildren();

  const layout = document.createElement('div');
  layout.className = 'tiles-layout';

  // Left Column: 15x15 Board with Zoom Toggle
  const boardWrap = document.createElement('div');
  boardWrap.className = 'tiles-board-wrap';

  const boardHead = document.createElement('div');
  boardHead.className = 'fch-row';
  boardHead.style.justifyContent = 'space-between';
  boardHead.style.marginBottom = '8px';
  boardHead.innerHTML = `<span class="muted" style="font-weight:700">Bag: ${st.bag_count ?? 0} tiles · Move ${st.move_number ?? 0}</span>`;

  const zoomBtn = document.createElement('button');
  zoomBtn.type = 'button';
  zoomBtn.className = 'pill';
  zoomBtn.setAttribute('aria-pressed', String(zoomed));
  zoomBtn.textContent = zoomed ? 'Reset Zoom' : 'Zoom In';
  zoomBtn.onclick = () => {
    zoomed = !zoomed;
    rerender();
  };
  boardHead.append(zoomBtn);
  boardWrap.append(boardHead);

  const boardEl = document.createElement('div');
  boardEl.className = 'tiles-board' + (zoomed ? ' zoomed' : '');
  for (let r = 0; r < 15; r++) {
    for (let c = 0; c < 15; c++) {
      const cellData = board[r]?.[c];
      const placed = cellData?.tile !== undefined ? cellData.tile : cellData;
      const bonusRaw = cellData?.bonus || '';
      const bonus = typeof bonusRaw === 'string' && bonusRaw !== 'none' ? bonusRaw : '';
      const pend = pendingPlacements.find((p) => p.row === r && p.col === c);

      const cell = document.createElement('button');
      cell.type = 'button';
      let cls = 'tiles-cell';
      if (bonus) cls += ' ' + bonus.toLowerCase();
      if (placed || pend) cls += ' has-tile';
      if (pend) cls += ' pending-tile';

      if (placed) {
        const isBlank = !placed.letter && !placed.tile?.letter;
        if (isBlank) cls += ' blank-tile';
        const ch = (placed.assigned_letter || placed.letter || placed.tile?.letter || '?').toUpperCase();
        const pts = placed.points ?? placed.tile?.points ?? 0;
        cell.className = cls;
        cell.innerHTML = `${escapeHtml(ch)}<span class="pts">${pts}</span>`;
      } else if (pend) {
        if (!pend.letter) cls += ' blank-tile';
        const ch = (pend.assigned_letter || pend.letter || '?').toUpperCase();
        cell.className = cls;
        cell.innerHTML = `${escapeHtml(ch)}<span class="pts">${pend.points ?? 0}</span>`;
        cell.title = 'Click to recall tile';
        cell.onclick = () => {
          pendingPlacements = pendingPlacements.filter((p) => !(p.row === r && p.col === c));
          rerender();
        };
      } else {
        cell.className = cls;
        cell.textContent = (r === 7 && c === 7) ? '★' : String(bonus || '').toUpperCase();
        cell.onclick = () => {
          if (!myTurn || !selectedTileId) return;
          const tile = rack.find((t) => t.id === selectedTileId);
          if (!tile) return;
          if (!tile.letter) {
            blankPickTarget = { tile, row: r, col: c };
            rerender();
            return;
          }
          pendingPlacements.push({
            tile_id: tile.id,
            letter: tile.letter,
            points: tile.points,
            row: r,
            col: c,
            assigned_letter: null,
          });
          selectedTileId = null;
          rerender();
        };
      }
      boardEl.append(cell);
    }
  }
  boardWrap.append(boardEl);
  layout.append(boardWrap);

  // Right Column (Sidebar): Seated Family + Challenge/Lookup + Rack + Actions
  const sidebar = document.createElement('div');
  sidebar.className = 'tiles-sidebar';

  // Family chairs with single unoverloaded turn halo
  const chairsPanel = document.createElement('div');
  chairsPanel.className = 'fch-panel';
  chairsPanel.style.padding = '12px';
  const chairsRow = document.createElement('div');
  chairsRow.className = 'tiles-chairs-grid';
  for (const sid of orderedIds) {
    const seat = (seats || []).find((s) => s.id === sid) || { id: sid, name: sid };
    const isTurn = activeSeats.includes(sid) && !view.finished;
    chairsRow.append(renderSeatPod(seat, {
      isTurn,
      turnLabel: sid === me ? 'Your Turn' : 'Turn',
      isOnline: onlineSet.has(sid),
      mediaState: video?.getSeatMediaState?.(sid),
      statText: `${view.scores?.[sid] ?? 0} pts · ${rackCounts[sid] ?? 0}t`,
      calloutText: sid === me ? 'You' : '',
      calloutKind: 'subtle',
    }));
  }
  chairsPanel.append(chairsRow);
  sidebar.append(chairsPanel);

  // Pending Challenge Banner (only when awaiting challenge/accept)
  if ((view.phase === 'pending_challenge' || view.phase === 'pending_final_challenge') && st.pending_challenge) {
    const pc = st.pending_challenge;
    const cPanel = document.createElement('div');
    cPanel.className = 'fch-panel';
    const canAct = activeSeats.includes(me) && pc.played_by !== me;
    cPanel.innerHTML = `
      <strong style="color:var(--brass)">${escapeHtml(seatName(seats, pc.played_by))} played ${(pc.words || []).map((w) => escapeHtml(String(w).toUpperCase())).join(', ')} (+${pc.total_points})</strong>
    `;
    if (canAct) {
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.marginTop = '8px';
      const chalBtn = document.createElement('button');
      chalBtn.type = 'button';
      chalBtn.className = 'btn accent';
      chalBtn.textContent = 'Challenge (Free)';
      chalBtn.onclick = () => sendAction({ action: 'challenge' });
      const accBtn = document.createElement('button');
      accBtn.type = 'button';
      accBtn.className = 'btn primary';
      accBtn.textContent = 'Accept Word';
      accBtn.onclick = () => sendAction({ action: 'accept' });
      row.append(chalBtn, accBtn);
      cPanel.append(row);
    }
    sidebar.append(cPanel);
  }

  // Inline Blank Tile Letter Picker (replaces window.prompt!)
  if (blankPickTarget) {
    const pickPanel = document.createElement('div');
    pickPanel.className = 'fch-panel';
    pickPanel.innerHTML = `<div class="bid-well-head" style="margin-bottom:8px"><h3 style="font-size:1rem">Blank Tile Letter</h3><button type="button" class="pill" id="cancel-blank">Cancel</button></div>`;
    const grid = document.createElement('div');
    grid.style.display = 'grid';
    grid.style.gridTemplateColumns = 'repeat(7, 1fr)';
    grid.style.gap = '4px';
    for (const ch of ALPHABET) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn subtle';
      b.style.padding = '5px 0';
      b.style.fontSize = '.85rem';
      b.textContent = ch;
      b.onclick = () => {
        pendingPlacements.push({
          tile_id: blankPickTarget.tile.id,
          letter: null,
          points: 0,
          row: blankPickTarget.row,
          col: blankPickTarget.col,
          assigned_letter: ch,
        });
        blankPickTarget = null;
        selectedTileId = null;
        rerender();
      };
      grid.append(b);
    }
    pickPanel.append(grid);
    pickPanel.querySelector('#cancel-blank').onclick = () => {
      blankPickTarget = null;
      rerender();
    };
    sidebar.append(pickPanel);
  }

  // Rack + Turn Actions (or calm spectator note if 5th family member is watching a 4-player game)
  const isSeatedPlayer = orderedIds.includes(me);
  const rackPanel = document.createElement('div');
  rackPanel.className = 'fch-panel';
  if (!isSeatedPlayer) {
    rackPanel.innerHTML = `
      <div class="fch-row" style="justify-content:space-between">
        <strong>Watching Table</strong>
        <span class="muted">${orderedIds.length} players seated · ${escapeHtml(seatName(seats, activeSeats[0]))}'s turn</span>
      </div>
    `;
  } else {
    rackPanel.innerHTML = `
      <div class="fch-row" style="justify-content:space-between;margin-bottom:8px">
        <strong>Your Rack</strong>
        <span class="${myTurn ? 'fch-self-turn' : 'muted'}">${view.finished ? 'Match complete' : myTurn ? 'Your turn' : `${escapeHtml(seatName(seats, activeSeats[0]))}'s turn`}</span>
      </div>
    `;

    const placedIds = new Set(pendingPlacements.map((p) => p.tile_id));
    const rackEl = document.createElement('div');
    rackEl.className = 'tile-rack';
    for (const tile of rack) {
      if (placedIds.has(tile.id)) continue;
      const isBlank = !tile.letter;
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'tile-piece' + (isBlank ? ' blank' : '') + (selectedTileId === tile.id ? ' selected' : '');
      btn.innerHTML = `${isBlank ? 'BLANK' : escapeHtml(String(tile.letter).toUpperCase())}<span class="pts">${tile.points ?? 0}</span>`;
      btn.onclick = () => {
        selectedTileId = selectedTileId === tile.id ? null : tile.id;
        rerender();
      };
      rackEl.append(btn);
    }
    rackPanel.append(rackEl);
  }

  if (myTurn && !view.finished) {
    const actGrid = document.createElement('div');
    actGrid.style.display = 'grid';
    actGrid.style.gap = '7px';
    actGrid.style.marginTop = '10px';

    const topRow = document.createElement('div');
    topRow.className = 'bid-actions-row';

    const playBtn = document.createElement('button');
    playBtn.type = 'button';
    playBtn.className = 'btn primary';
    playBtn.disabled = pendingPlacements.length === 0;
    playBtn.textContent = pendingPlacements.length > 0 ? `Play Word (${pendingPlacements.length})` : 'Play Word';
    playBtn.onclick = () => {
      const placements = pendingPlacements.map(({ tile_id, row, col, assigned_letter }) => ({
        tile_id, row, col, assigned_letter,
      }));
      pendingPlacements = [];
      sendAction({ action: 'play_tiles', placements });
    };

    const recallBtn = document.createElement('button');
    recallBtn.type = 'button';
    recallBtn.className = 'btn subtle';
    recallBtn.disabled = pendingPlacements.length === 0;
    recallBtn.textContent = 'Recall';
    recallBtn.onclick = () => {
      pendingPlacements = [];
      blankPickTarget = null;
      rerender();
    };
    topRow.append(playBtn, recallBtn);
    actGrid.append(topRow);

    const botRow = document.createElement('div');
    botRow.className = 'fch-row';
    botRow.style.justifyContent = 'space-between';

    if (legal.can_exchange) {
      const swapBtn = document.createElement('button');
      swapBtn.type = 'button';
      swapBtn.className = 'btn subtle';
      swapBtn.disabled = !selectedTileId;
      swapBtn.textContent = 'Swap Selected';
      swapBtn.onclick = () => {
        if (!selectedTileId) return;
        const id = selectedTileId;
        selectedTileId = null;
        pendingPlacements = [];
        sendAction({ action: 'exchange', tile_ids: [id] });
      };
      botRow.append(swapBtn);
    }

    if (!confirmPass) {
      const passBtn = document.createElement('button');
      passBtn.type = 'button';
      passBtn.className = 'btn subtle';
      passBtn.textContent = 'Pass Turn';
      passBtn.onclick = () => {
        confirmPass = true;
        rerender();
      };
      botRow.append(passBtn);
    } else {
      const yes = document.createElement('button');
      yes.type = 'button';
      yes.className = 'btn accent';
      yes.textContent = 'Confirm Pass';
      yes.onclick = () => {
        confirmPass = false;
        pendingPlacements = [];
        sendAction({ action: 'pass' });
      };
      const no = document.createElement('button');
      no.type = 'button';
      no.className = 'btn subtle';
      no.textContent = 'Cancel';
      no.onclick = () => {
        confirmPass = false;
        rerender();
      };
      botRow.append(yes, no);
    }
    actGrid.append(botRow);
    rackPanel.append(actGrid);
  }
  sidebar.append(rackPanel);

  // Shared Table Dictionary Check + Borderless Last Move Log
  const logBox = document.createElement('div');
  logBox.style.padding = '4px 6px';
  logBox.style.display = 'grid';
  logBox.style.gap = '6px';

  if (lookup) {
    const wordsText = (lookup.words || [])
      .map((w) => `${w.word.toUpperCase()} ${w.valid ? '✓' : '✗'}`)
      .join(' · ');
    const p = document.createElement('div');
    p.className = 'muted';
    p.innerHTML = `<strong style="color:var(--text-2)">Lookup (${escapeHtml(seatName(seats, lookup.played_by || ''))}):</strong> ${escapeHtml(wordsText)} — ${escapeHtml(lookup.outcome || '')}`;
    logBox.append(p);
  } else if (dictCheck) {
    const p = document.createElement('div');
    p.className = 'muted';
    p.innerHTML = `<strong style="color:var(--text-2)">Dictionary:</strong> ${escapeHtml(String(dictCheck.word || '').toUpperCase())} ${dictCheck.valid ? '✓ valid word' : '✗ not listed'}`;
    logBox.append(p);
  }

  if (legal.can_lookup_word !== false && view.phase === 'playing') {
    const form = document.createElement('form');
    form.className = 'row';
    const inp = document.createElement('input');
    inp.type = 'text';
    inp.placeholder = 'Check word…';
    inp.maxLength = 20;
    inp.style.minWidth = '140px';
    const btn = document.createElement('button');
    btn.type = 'submit';
    btn.className = 'btn subtle';
    btn.textContent = 'Check';
    form.onsubmit = (e) => {
      e.preventDefault();
      const w = inp.value.trim();
      if (!w) return;
      sendAction({ action: 'lookup_word', word: w });
      inp.value = '';
    };
    form.append(inp, btn);
    logBox.append(form);
  }
  sidebar.append(logBox);

  layout.append(sidebar);
  root.append(layout);
}
