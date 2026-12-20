import { renderSeatPod, seatName, cleanSeatLabel, renderPaperScorePad, openPaperPadOverlay, escapeHtml } from './common.js';

let rackOrderIds = [];
let selectedTileId = null;
let pendingPlacements = [];
let blankPickTarget = null;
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
  const dictCheck = st.last_dictionary_check;
  const legal = view.legal_actions || {};
  const rackCounts = st.rack_counts || {};
  const onlineSet = new Set(onlineSeatIds || seats.map((s) => s.id));
  const orderedIds = st.seats || seats.map((s) => s.id);

  const moveKey = JSON.stringify([me, st.move_number, view.phase, st.current_turn]);
  if (ctx.newGame) {
    rackOrderIds = [];
    zoomed = false;
  }
  if (ctx.newGame || moveKey !== lastMoveKey) {
    lastMoveKey = moveKey;
    pendingPlacements = [];
    selectedTileId = null;
    confirmPass = false;
    blankPickTarget = null;
  }

  const rackIds = new Set(rack.map((t) => t.id));
  pendingPlacements = pendingPlacements.filter((p) => rackIds.has(p.tile_id));
  if (selectedTileId != null && !rackIds.has(selectedTileId)) selectedTileId = null;

  // Maintain user shuffle order cleanly
  rackOrderIds = rackOrderIds.filter((id) => rackIds.has(id));
  for (const t of rack) {
    if (!rackOrderIds.includes(t.id)) rackOrderIds.push(t.id);
  }
  const byId = new Map(rack.map((t) => [t.id, t]));
  const pendingIds = new Set(pendingPlacements.map((p) => p.tile_id));
  const visibleRack = rackOrderIds.filter((id) => !pendingIds.has(id)).map((id) => byId.get(id)).filter(Boolean);

  root.replaceChildren();

  const layout = document.createElement('div');
  layout.className = 'tiles-layout';

  // Left: 15x15 Board (ZERO live word validity checking!)
  const boardWrap = document.createElement('div');
  boardWrap.className = 'tiles-board-wrap';

  const boardHead = document.createElement('div');
  boardHead.className = 'fch-row';
  boardHead.style.justifyContent = 'space-between';
  boardHead.style.marginBottom = '8px';
  boardHead.innerHTML = `<span class="muted">${st.bag_count ?? 0} left · Move ${st.move_number ?? 0}</span>`;

  const buildTilesPad = () => {
    const maxScore = Math.max(...orderedIds.map((sid) => view.scores?.[sid] ?? 0), 0);
    const winnerSet = new Set(view.finished ? orderedIds.filter((sid) => (view.scores?.[sid] ?? 0) === maxScore) : []);
    const columns = orderedIds.map((sid) => ({
      id: sid,
      title: cleanSeatLabel(seats, sid, me),
      isSelf: sid === me,
      isWinner: winnerSet.has(sid),
    }));
    const perSeat = new Map(orderedIds.map((sid) => [sid, []]));
    for (const entry of st.score_history || []) {
      if (!perSeat.has(entry.seat)) perSeat.set(entry.seat, []);
      perSeat.get(entry.seat).push(entry);
    }
    const maxTurns = Math.max(...orderedIds.map((sid) => perSeat.get(sid)?.length || 0), 0);
    const rows = [];
    for (let t = 0; t < maxTurns; t++) {
      const cells = {};
      let allEnd = true;
      for (const sid of orderedIds) {
        const list = perSeat.get(sid) || [];
        if (t >= list.length) continue;
        const entry = list[t];
        if (!entry.is_endgame) allEnd = false;
        const isLatest = t === list.length - 1;
        cells[sid] = {
          cumulative: entry.cumulative_score,
          delta: entry.points,
          note: (entry.words && entry.words[0]) || '',
          isCrossedOff: !isLatest,
          isWinnerScore: Boolean(view.finished && isLatest && winnerSet.has(sid)),
        };
      }
      rows.push({
        marginLabel: allEnd && Object.keys(cells).length ? 'End' : String(t + 1),
        cells,
      });
    }
    return renderPaperScorePad({
      title: 'Tiles Score Pad',
      subtitle: 'Word Tally',
      columns,
      rows,
      emptyPrompt: 'Each word and running total will appear here as you play.',
      showSpareLines: !view.finished,
    });
  };

  const headBtns = document.createElement('div');
  headBtns.className = 'fch-row';
  const padBtn = document.createElement('button');
  padBtn.type = 'button';
  padBtn.className = 'pill';
  padBtn.textContent = 'Score Pad';
  padBtn.onclick = () => openPaperPadOverlay(buildTilesPad());
  const zoomBtn = document.createElement('button');
  zoomBtn.type = 'button';
  zoomBtn.className = 'pill';
  zoomBtn.setAttribute('aria-pressed', String(zoomed));
  zoomBtn.textContent = zoomed ? 'Reset Zoom' : 'Zoom In';
  zoomBtn.onclick = () => { zoomed = !zoomed; rerender(); };
  headBtns.append(padBtn, zoomBtn);
  boardHead.append(headBtns);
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
        const isBlank = Boolean(placed.is_blank || (!placed.letter && !placed.tile?.letter));
        if (isBlank) cls += ' blank-tile';
        const ch = (placed.assigned_letter || placed.letter || placed.tile?.letter || '').toUpperCase();
        const pts = placed.points ?? placed.tile?.points ?? 0;
        cell.className = cls;
        cell.innerHTML = `${escapeHtml(ch)}${!isBlank && pts > 0 ? `<span class="pts">${pts}</span>` : ''}`;
      } else if (pend) {
        if (!pend.letter) cls += ' blank-tile';
        const ch = (pend.assigned_letter || pend.letter || '').toUpperCase();
        cell.className = cls;
        cell.innerHTML = `${escapeHtml(ch)}${pend.letter && pend.points > 0 ? `<span class="pts">${pend.points}</span>` : ''}`;
        cell.title = 'Recall tile';
        cell.setAttribute('aria-label', `Recall ${ch} to rack`);
        cell.onclick = () => {
          confirmPass = false;
          selectedTileId = pend.tile_id;
          pendingPlacements = pendingPlacements.filter((p) => !(p.row === r && p.col === c));
          rerender();
        };
      } else {
        cell.className = cls;
        const bLabels = { start: '★', dl: '2L', tl: '3L', dw: '2W', tw: '3W' };
        cell.textContent = (r === 7 && c === 7) ? '★' : (bLabels[bonus.toLowerCase()] || '');
        cell.onclick = () => {
          if (!myTurn || selectedTileId == null) return;
          confirmPass = false;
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

  // Right Sidebar: Symmetric 4:3 Chairs + Challenge/Lookup + Single-Row Walnut Rack + Shuffle/Recall
  const sidebar = document.createElement('div');
  sidebar.className = 'tiles-sidebar';

  const chairsPanel = document.createElement('div');
  chairsPanel.className = 'fch-panel';
  const chairsRow = document.createElement('div');
  chairsRow.className = 'tiles-chairs-grid';
  for (const sid of orderedIds) {
    const seat = (seats || []).find((s) => s.id === sid) || { id: sid, name: sid };
    const isTurn = activeSeats.includes(sid) && !view.finished && (activeSeats.length === 1 || sid === me);
    chairsRow.append(renderSeatPod(seat, {
      isSelf: sid === me,
      isTurn,
      turnLabel: st.pending_challenge ? 'REVIEW' : sid === me ? 'YOUR TURN' : 'PLAYING',
      isOnline: onlineSet.has(sid),
      mediaState: video?.getSeatMediaState?.(sid),
      statText: `${view.scores?.[sid] ?? 0} pts · ${rackCounts[sid] ?? 0}t`,
    }));
  }
  chairsPanel.append(chairsRow);
  sidebar.append(chairsPanel);

  if ((view.phase === 'pending_challenge' || view.phase === 'pending_final_challenge') && st.pending_challenge) {
    const pc = st.pending_challenge;
    const cPanel = document.createElement('div');
    cPanel.className = 'fch-panel';
    const wordStr = (pc.words || []).map((w) => w.word).join(', ');
    cPanel.innerHTML = `<strong>${escapeHtml(seatName(seats, pc.played_by))} played ${escapeHtml(wordStr)} (+${pc.total_points})</strong>`;
    if (legal.can_challenge || legal.can_accept) {
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.marginTop = '8px';
      if (legal.can_challenge) {
        const ch = document.createElement('button');
        ch.type = 'button';
        ch.className = 'btn';
        ch.textContent = 'Challenge';
        ch.onclick = () => sendAction({ action: 'challenge' });
        row.append(ch);
      }
      if (legal.can_accept) {
        const acc = document.createElement('button');
        acc.type = 'button';
        acc.className = 'btn primary';
        acc.textContent = 'Accept';
        acc.onclick = () => sendAction({ action: 'accept' });
        row.append(acc);
      }
      cPanel.append(row);
    }
    sidebar.append(cPanel);
  }

  // Blank letter picker modal inline when placing a smooth blank tile
  if (blankPickTarget) {
    const bp = document.createElement('div');
    bp.className = 'fch-panel';
    bp.innerHTML = '<strong style="display:block;margin-bottom:8px">Choose Blank Letter</strong>';
    const grid = document.createElement('div');
    grid.className = 'fch-row';
    for (const ch of ALPHABET) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn subtle';
      b.style.padding = '4px 8px';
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
    bp.append(grid);
    sidebar.append(bp);
  }

  // Single-row sculpted walnut rack with smooth blank 0-pt tiles + Shuffle + Recall
  const rackPanel = document.createElement('div');
  rackPanel.className = 'fch-panel';
  const rackEl = document.createElement('div');
  rackEl.className = 'tile-rack';
  for (const tile of visibleRack) {
    const piece = document.createElement('button');
    piece.type = 'button';
    piece.className = 'tile-piece' + (selectedTileId === tile.id ? ' selected' : '');
    // Smooth blank 0-pt tile on rack (no "?" clutter!)
    if (tile.letter) {
      piece.innerHTML = `${escapeHtml(tile.letter.toUpperCase())}<span class="pts">${tile.points}</span>`;
    } else {
      piece.setAttribute('aria-label', 'Blank tile (0 points)');
    }
    piece.setAttribute('aria-pressed', String(selectedTileId === tile.id));
    piece.onclick = () => {
      confirmPass = false;
      selectedTileId = selectedTileId === tile.id ? null : tile.id;
      rerender();
    };
    rackEl.append(piece);
  }
  rackPanel.append(rackEl);

  const actRow = document.createElement('div');
  actRow.className = 'fch-row';
  actRow.style.marginTop = '10px';
  actRow.style.justifyContent = 'space-between';

  const shuffleBtn = document.createElement('button');
  shuffleBtn.type = 'button';
  shuffleBtn.className = 'btn subtle';
  shuffleBtn.textContent = 'Shuffle';
  shuffleBtn.onclick = () => {
    confirmPass = false;
    for (let i = rackOrderIds.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [rackOrderIds[i], rackOrderIds[j]] = [rackOrderIds[j], rackOrderIds[i]];
    }
    rerender();
  };
  actRow.append(shuffleBtn);

  if (pendingPlacements.length) {
    const recallBtn = document.createElement('button');
    recallBtn.type = 'button';
    recallBtn.className = 'btn subtle';
    recallBtn.textContent = 'Recall';
    recallBtn.onclick = () => { confirmPass = false; pendingPlacements = []; rerender(); };
    actRow.append(recallBtn);
  }

  const playBtn = document.createElement('button');
  playBtn.type = 'button';
  playBtn.className = 'btn primary';
  playBtn.disabled = !myTurn || !legal.can_play_tiles || !pendingPlacements.length;
  playBtn.textContent = 'Play Word';
  playBtn.onclick = () => {
    const placements = pendingPlacements.map((p) => {
      const obj = { tile_id: p.tile_id, row: p.row, col: p.col };
      if (!p.letter && p.assigned_letter) obj.assigned_letter = p.assigned_letter;
      return obj;
    });
    sendAction({ action: 'play_tiles', placements });
    pendingPlacements = [];
    selectedTileId = null;
  };
  actRow.append(playBtn);

  if (legal.can_pass) {
    const passBtn = document.createElement('button');
    passBtn.type = 'button';
    passBtn.className = 'btn subtle';
    passBtn.textContent = confirmPass ? 'Confirm Pass' : 'Pass';
    passBtn.onclick = () => {
      if (!confirmPass) { confirmPass = true; rerender(); return; }
      confirmPass = false;
      pendingPlacements = [];
      sendAction({ action: 'pass' });
    };
    actRow.append(passBtn);
  }
  rackPanel.append(actRow);
  sidebar.append(rackPanel);

  // Shared Dictionary Lookup (ENABLE1)
  if (legal.can_lookup_word) {
    const dictPanel = document.createElement('div');
    dictPanel.className = 'fch-panel';
    const form = document.createElement('form');
    form.className = 'row';
    const inp = document.createElement('input');
    inp.type = 'text';
    inp.placeholder = 'Check dictionary word';
    inp.style.minWidth = '140px';
    const btn = document.createElement('button');
    btn.type = 'submit';
    btn.className = 'btn subtle';
    btn.textContent = 'Look Up';
    form.onsubmit = (e) => {
      e.preventDefault();
      const w = inp.value.trim().toUpperCase();
      if (w) sendAction({ action: 'lookup_word', word: w });
      inp.value = '';
    };
    form.append(inp, btn);
    dictPanel.append(form);
    if (dictCheck) {
      const res = document.createElement('div');
      res.style.marginTop = '6px';
      res.style.fontSize = '.84rem';
      res.innerHTML = `<strong>${escapeHtml(dictCheck.word.toUpperCase())}</strong>: <span style="color:${dictCheck.valid ? 'var(--emerald)' : 'var(--coral)'}">${dictCheck.valid ? 'Valid' : 'Not in dictionary'}</span>`;
      dictPanel.append(res);
    }
    sidebar.append(dictPanel);
  }

  if (view.finished) {
    sidebar.append(buildTilesPad());
  }

  layout.append(sidebar);
  root.append(layout);
}
