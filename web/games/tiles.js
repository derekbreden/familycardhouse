import { renderScoreBar, seatName, escapeHtml } from './common.js';

let selectedTileId = null;
let pendingPlacements = []; // [{ tile_id, letter, points, row, col, assigned_letter }]

export function renderTiles(root, view, { seats, sendAction }) {
  const st = view.state || {};
  const me = view.seat;
  const myTurn = (view.active_seats || []).includes(me);
  const rack = st.my_rack || st.your_rack || st.rack || [];
  const board = st.board || [];
  const lookup = st.last_challenge_lookup || st.last_lookup;

  // Drop pending placements whose tile_ids are no longer in rack
  const rackIds = new Set(rack.map((t) => t.id));
  pendingPlacements = pendingPlacements.filter((p) => rackIds.has(p.tile_id));

  root.replaceChildren();
  root.append(renderScoreBar(view.scores, seats));

  // Shared dictionary lookup banner (visible to ALL players!)
  if (lookup) {
    const box = document.createElement('div');
    box.className = 'fch-panel';
    box.style.marginBottom = '10px';
    const wordsHtml = (lookup.words || [])
      .map((w) => `<strong>${escapeHtml(w.word.toUpperCase())}</strong> ${w.valid ? '✓ in dictionary' : '✗ not found'}`)
      .join(' · ');
    box.innerHTML = `<div><strong>Word lookup (${escapeHtml(seatName(seats, lookup.played_by || ''))}):</strong> ${wordsHtml} — <em>${escapeHtml(lookup.outcome || '')}</em></div>`;
    root.append(box);
  }

  // Pending challenge banner (when auto_challenge_all_words is off)
  if (view.phase === 'pending_challenge') {
    const cPanel = document.createElement('div');
    cPanel.className = 'fch-panel';
    cPanel.style.marginBottom = '10px';
    const row = document.createElement('div');
    row.className = 'fch-row';
    row.innerHTML = `<span>Word submitted — challenge for free or accept:</span>`;
    const chalBtn = document.createElement('button');
    chalBtn.type = 'button';
    chalBtn.className = 'btn accent';
    chalBtn.textContent = 'Challenge & look up (free)';
    chalBtn.onclick = () => sendAction({ action: 'challenge' });
    const accBtn = document.createElement('button');
    accBtn.type = 'button';
    accBtn.className = 'btn primary';
    accBtn.textContent = 'Accept word';
    accBtn.onclick = () => sendAction({ action: 'accept' });
    row.append(chalBtn, accBtn);
    cPanel.append(row);
    root.append(cPanel);
  }

  // 15x15 board (zero live validity checking while placing tiles!)
  const boardEl = document.createElement('div');
  boardEl.className = 'tiles-board';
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
      cell.className = cls;

      if (placed) {
        const ch = (placed.assigned_letter || placed.letter || placed.tile?.letter || '?').toUpperCase();
        const pts = placed.points ?? placed.tile?.points ?? '';
        cell.innerHTML = `${ch}<span class="pts">${pts}</span>`;
      } else if (pend) {
        const ch = (pend.assigned_letter || pend.letter || '?').toUpperCase();
        cell.innerHTML = `${ch}<span class="pts">${pend.points ?? 0}</span>`;
        cell.onclick = () => {
          pendingPlacements = pendingPlacements.filter((p) => !(p.row === r && p.col === c));
          renderTiles(root, view, { seats, sendAction });
        };
      } else {
        cell.textContent = (r === 7 && c === 7) ? '★' : String(bonus || '').toUpperCase();
        cell.onclick = () => {
          if (!myTurn || !selectedTileId) return;
          const tile = rack.find((t) => t.id === selectedTileId);
          if (!tile) return;
          let assigned_letter = null;
          if (!tile.letter) {
            const picked = (prompt('Choose letter A–Z for blank tile:') || 'E').trim().toUpperCase()[0] || 'E';
            assigned_letter = picked;
          }
          pendingPlacements.push({
            tile_id: tile.id,
            letter: tile.letter,
            points: tile.points,
            row: r,
            col: c,
            assigned_letter,
          });
          selectedTileId = null;
          renderTiles(root, view, { seats, sendAction });
        };
      }
      boardEl.append(cell);
    }
  }
  root.append(boardEl);

  // Rack + actions
  const placedIds = new Set(pendingPlacements.map((p) => p.tile_id));
  const rackEl = document.createElement('div');
  rackEl.className = 'tile-rack';
  for (const tile of rack) {
    if (placedIds.has(tile.id)) continue;
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'tile-piece' + (selectedTileId === tile.id ? ' selected' : '');
    btn.innerHTML = `${tile.letter ? String(tile.letter).toUpperCase() : '★'}<span class="pts">${tile.points}</span>`;
    btn.onclick = () => {
      selectedTileId = selectedTileId === tile.id ? null : tile.id;
      renderTiles(root, view, { seats, sendAction });
    };
    rackEl.append(btn);
  }
  root.append(rackEl);

  if (myTurn && !view.finished) {
    const bar = document.createElement('div');
    bar.className = 'fch-row';
    bar.style.justifyContent = 'center';
    bar.style.marginTop = '12px';

    const playBtn = document.createElement('button');
    playBtn.type = 'button';
    playBtn.className = 'btn primary';
    playBtn.textContent = `Submit word (${pendingPlacements.length} tiles)`;
    playBtn.disabled = pendingPlacements.length === 0;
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
    recallBtn.style.color = '#fff5d7';
    recallBtn.textContent = 'Recall tiles';
    recallBtn.onclick = () => {
      pendingPlacements = [];
      renderTiles(root, view, { seats, sendAction });
    };

    const passBtn = document.createElement('button');
    passBtn.type = 'button';
    passBtn.className = 'btn subtle';
    passBtn.style.color = '#fff5d7';
    passBtn.textContent = 'Pass turn';
    passBtn.onclick = () => { pendingPlacements = []; sendAction({ action: 'pass' }); };

    bar.append(playBtn, recallBtn, passBtn);
    root.append(bar);
  }
}
