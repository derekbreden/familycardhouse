import {
  renderSeatPod,
  seatsClockwiseFrom,
  seatName,
  cleanSeatLabel,
  renderPaperScorePad,
  renderPeekingScoreEdge,
  openPaperPadOverlay,
  escapeHtml,
  replayOnTable,
  getRootState,
  lockActionButtons,
} from './common.js';

const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('');
const BONUS_LABELS = { start: '★', dl: '2L', tl: '3L', dw: '2W', tw: '3W' };
const BONUS_NAMES = {
  start: 'Start',
  dl: 'Double letter',
  tl: 'Triple letter',
  dw: 'Double word',
  tw: 'Triple word',
};

function tilesStateFor(root) {
  return getRootState(root, () => ({
    rackOrderIds: [],
    selectedTileId: null,
    pendingPlacements: [],
    blankPickTarget: null,
    zoomed: false,
    confirmPass: false,
    swapMode: false,
    swapTileIds: new Set(),
    lastBoardKey: '',
    scrollLeft: 0,
    scrollTop: 0,
  }), 'tiles');
}

function boardSignature(board) {
  if (!Array.isArray(board)) return '';
  let out = '';
  for (let r = 0; r < board.length; r++) {
    const row = board[r];
    if (!Array.isArray(row)) continue;
    for (let c = 0; c < row.length; c++) {
      const cell = row[c];
      const placed = cell?.tile !== undefined ? cell.tile : cell;
      if (placed?.id != null) out += `${r},${c}:${placed.id};`;
    }
  }
  return out;
}

export function renderTiles(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const myTurn = activeSeats.includes(me) && (view.phase === 'playing' || view.phase === 'pending_challenge');
  const rack = st.my_rack || st.your_rack || st.rack || [];
  const board = st.board || [];
  const dictCheck = st.last_dictionary_check;
  const legal = view.legal_actions || {};
  const canPlayTiles = Boolean(myTurn && legal.can_play_tiles && !view.finished);
  const counting = Boolean(st.rules?.manual_count_aloud && !view.finished);
  const rackCounts = st.rack_counts || {};
  const onlineSet = new Set(onlineSeatIds || seats.map((s) => s.id));
  const orderedIds = st.seats || seats.map((s) => s.id);
  const tState = tilesStateFor(root);

  // Save current board scroll offset BEFORE replacing DOM so zoomed phone play never jumps back to left edge
  const existingBoardWrap = root.querySelector('.tiles-board-wrap');
  if (existingBoardWrap) {
    tState.scrollLeft = existingBoardWrap.scrollLeft;
    tState.scrollTop = existingBoardWrap.scrollTop;
  }

  // Key draft resets on move_number + board_hash (NOT view.phase) so resolving a prior pending_challenge preserves staged tiles!
  const boardKey = `${me}:${st.move_number || 0}:${boardSignature(board)}`;
  if (ctx.newGame) {
    tState.rackOrderIds = [];
    tState.zoomed = false;
    tState.scrollLeft = 0;
    tState.scrollTop = 0;
  }
  if (ctx.newGame || boardKey !== tState.lastBoardKey) {
    tState.lastBoardKey = boardKey;
    tState.pendingPlacements = [];
    tState.selectedTileId = null;
    tState.confirmPass = false;
    tState.blankPickTarget = null;
    tState.swapMode = false;
    tState.swapTileIds.clear();
  }

  const rackIds = new Set(rack.map((t) => t.id));
  tState.pendingPlacements = tState.pendingPlacements.filter((p) => {
    if (!rackIds.has(p.tile_id)) return false;
    const cellData = board[p.row]?.[p.col];
    const placed = cellData?.tile !== undefined ? cellData.tile : cellData;
    return !placed;
  });
  if (tState.selectedTileId != null && (!rackIds.has(tState.selectedTileId) || !canPlayTiles)) {
    tState.selectedTileId = null;
  }
  for (const id of [...tState.swapTileIds]) {
    if (!rackIds.has(id)) tState.swapTileIds.delete(id);
  }
  if (!canPlayTiles || !legal.can_exchange || tState.pendingPlacements.length > 0) {
    tState.swapMode = false;
    tState.swapTileIds.clear();
  }

  // Maintain user shuffle order cleanly
  tState.rackOrderIds = tState.rackOrderIds.filter((id) => rackIds.has(id));
  for (const t of rack) {
    if (!tState.rackOrderIds.includes(t.id)) tState.rackOrderIds.push(t.id);
  }
  const byId = new Map(rack.map((t) => [t.id, t]));
  const pendingIds = new Set(tState.pendingPlacements.map((p) => p.tile_id));
  const visibleRack = tState.rackOrderIds
    .filter((id) => !pendingIds.has(id))
    .map((id) => byId.get(id))
    .filter(Boolean);

  const sendLocked = (container, payload) => {
    lockActionButtons(container);
    sendAction(payload);
  };

  root.replaceChildren();

  const perSeat = new Map(orderedIds.map((sid) => [sid, []]));
  for (const entry of st.score_history || []) {
    if (!perSeat.has(entry.seat)) perSeat.set(entry.seat, []);
    perSeat.get(entry.seat).push(entry);
  }

  function writeScore(entry, button) {
    const pad = button.closest('.paper-pad');
    if (!pad) return;
    pad.querySelector('.paper-pen')?.remove();
    const last = pad.querySelector('.paper-write:disabled');
    if (last) {
      last.disabled = false;
      if (!last.firstElementChild) last.textContent = 'Write';
    }
    button.disabled = true;
    const prevBtnText = button.textContent;
    if (entry.written_total == null) button.textContent = '—';
    const form = document.createElement('form');
    form.className = 'paper-pen';
    const label = document.createElement('label');
    const wordsText = (entry.words || []).join(', ');
    label.textContent = `${cleanSeatLabel(seats, entry.seat, me)}${wordsText ? ` · ${wordsText}` : ''} · Running total`;
    const total = document.createElement('input');
    total.type = 'number';
    total.inputMode = 'numeric';
    total.min = '-9999';
    total.max = '99999';
    total.required = true;
    total.value = entry.written_total ?? '';
    label.append(total);

    const submit = document.createElement('button');
    submit.type = 'submit';
    submit.textContent = entry.written_total == null ? 'Write' : 'Correct';

    const cancel = document.createElement('button');
    cancel.type = 'button';
    cancel.className = 'paper-pen-cancel';
    cancel.textContent = 'Cancel';
    cancel.onclick = () => {
      form.remove();
      button.disabled = false;
      if (!button.firstElementChild) button.textContent = prevBtnText || 'Write';
    };

    form.append(label, submit, cancel);
    form.onsubmit = (event) => {
      event.preventDefault();
      if (Number.isNaN(total.valueAsNumber)) return;
      sendAction({ action: 'record_score', move_number: entry.move_number, total: total.valueAsNumber });
      button.closest('dialog')?.close();
    };
    pad.append(form);
    total.focus();
    total.select();
  }

  const buildTilesPad = () => {
    const maxScore = orderedIds.length
      ? Math.max(...orderedIds.map((sid) => view.scores?.[sid] ?? 0))
      : 0;
    const winnerSet = new Set(view.finished ? orderedIds.filter((sid) => (view.scores?.[sid] ?? 0) === maxScore) : []);
    const columns = orderedIds.map((sid) => ({
      id: sid,
      title: cleanSeatLabel(seats, sid, me),
      isSelf: sid === me,
      isWinner: winnerSet.has(sid),
    }));
    const maxTurns = Math.max(...orderedIds.map((sid) => perSeat.get(sid)?.length || 0), 0);
    const rows = [];
    for (let t = 0; t < maxTurns; t++) {
      const cells = {};
      for (const sid of orderedIds) {
        const list = perSeat.get(sid) || [];
        if (t >= list.length) continue;
        const entry = list[t];
        const isLatest = !list.slice(t + 1).some((e) => !counting || e.written_total != null);
        const wordsStr = (entry.words || []).join(', ');
        cells[sid] = {
          cumulative: entry.cumulative_score,
          write: legal.can_record_score ? (button) => writeScore(entry, button) : null,
          writeLabel: `Write total for ${cleanSeatLabel(seats, sid, me)}${wordsStr ? ` after ${wordsStr}` : ''}`,
          blank: counting && entry.written_total == null,
          note: wordsStr,
          isCrossedOff: !isLatest,
          isWinnerScore: Boolean(view.finished && isLatest && winnerSet.has(sid)),
        };
      }
      rows.push({ cells });
    }
    return renderPaperScorePad({ columns, rows });
  };
  const openScore = () => openPaperPadOverlay(buildTilesPad(), ctx.previousGames);
  ctx.setScoreSheet?.(openScore);

  const buildDictionaryLookup = () => {
    const box = document.createElement('div');
    box.className = 'tiles-dict-box';
    const form = document.createElement('form');
    form.className = 'row';
    const inp = document.createElement('input');
    inp.type = 'text';
    inp.placeholder = 'Enter a word';
    inp.setAttribute('aria-label', 'Dictionary word');
    inp.style.minWidth = '140px';
    const btn = document.createElement('button');
    btn.type = 'submit';
    btn.className = 'btn subtle';
    btn.textContent = 'Look up';
    form.onsubmit = (e) => {
      e.preventDefault();
      const w = inp.value.trim().toUpperCase();
      if (w) sendAction({ action: 'lookup_word', word: w });
      inp.value = '';
    };
    form.append(inp, btn);
    box.append(form);
    if (dictCheck) {
      const res = document.createElement('div');
      res.style.marginTop = '6px';
      res.style.fontSize = '.84rem';
      res.innerHTML = `<strong>${escapeHtml(dictCheck.word.toUpperCase())}</strong>: <span style="color:${dictCheck.valid ? 'var(--emerald)' : 'var(--coral)'}">${dictCheck.valid ? 'Valid' : 'Not in dictionary'}</span>`;
      box.append(res);
    }
    return box;
  };

  if (legal.can_lookup_word && ctx.setTableMenuContent) {
    ctx.setTableMenuContent('Check a word', [buildDictionaryLookup()]);
  }

  // Peeking-Edge Score Sheet (hidden when full score sheet is already visible at match end)
  if (!view.finished) {
    const priorsFor = (sid) => (perSeat.get(sid) || [])
      .filter((e) => !counting || e.written_total != null)
      .map((e) => (counting ? e.written_total : e.cumulative_score))
      .filter((v) => v != null)
      .slice(0, -1)
      .slice(-2);
    const { opponents } = seatsClockwiseFrom(seats, orderedIds, me);
    const nextOpp = opponents[0];
    root.append(renderPeekingScoreEdge({
      mode: 'individual',
      myLabel: cleanSeatLabel(seats, me, me),
      myScore: view.scores?.[me] ?? 0,
      myPriorScores: priorsFor(me),
      nextLabel: nextOpp ? cleanSeatLabel(seats, nextOpp.id, me) : '',
      nextScore: nextOpp ? (view.scores?.[nextOpp.id] ?? 0) : null,
      nextPriorScores: nextOpp ? priorsFor(nextOpp.id) : [],
      onClick: openScore,
    }));
  }

  const layout = document.createElement('div');
  layout.className = 'tiles-layout';

  // Left: 15x15 Walnut Board resting directly on bare baize
  const boardWrap = document.createElement('div');
  boardWrap.className = 'tiles-board-wrap';
  boardWrap.addEventListener('scroll', () => {
    tState.scrollLeft = boardWrap.scrollLeft;
    tState.scrollTop = boardWrap.scrollTop;
  }, { passive: true });

  const boardHead = document.createElement('div');
  boardHead.className = 'fch-row tiles-board-head';
  const bagCount = st.bag_count ?? 0;
  boardHead.innerHTML = `<span class="muted">${bagCount} ${bagCount === 1 ? 'tile' : 'tiles'} in bag</span>`;

  const zoomBtn = document.createElement('button');
  zoomBtn.type = 'button';
  zoomBtn.className = 'pill tiles-zoom-btn';
  zoomBtn.setAttribute('aria-pressed', String(tState.zoomed));
  zoomBtn.textContent = tState.zoomed ? 'Reset Zoom' : 'Zoom In';
  zoomBtn.onclick = () => {
    tState.zoomed = !tState.zoomed;
    if (!tState.zoomed) {
      tState.scrollLeft = 0;
      tState.scrollTop = 0;
    }
    rerender();
  };
  boardHead.append(zoomBtn);
  boardWrap.append(boardHead);

  const boardEl = document.createElement('div');
  boardEl.className = 'tiles-board' + (tState.zoomed ? ' zoomed' : '');
  const returned = new Map((st.returned_tiles || []).map(tile => [tile.row * 15 + tile.col, tile]));
  const traces = [];
  function showReturnedLetters() {
    const placing = tState.selectedTileId != null || tState.pendingPlacements.length > 0;
    for (const { cell, mark, label, description } of traces) {
      mark.hidden = placing;
      cell.setAttribute('aria-label', placing ? label : description);
    }
  }
  for (let r = 0; r < 15; r++) {
    for (let c = 0; c < 15; c++) {
      const cellData = board[r]?.[c];
      const placed = cellData?.tile !== undefined ? cellData.tile : cellData;
      const bonusRaw = cellData?.bonus || '';
      const bonus = typeof bonusRaw === 'string' && bonusRaw !== 'none' ? bonusRaw : '';
      const pend = tState.pendingPlacements.find((p) => p.row === r && p.col === c);

      const cell = document.createElement('button');
      cell.type = 'button';
      let cls = 'tiles-cell';
      if (bonus) cls += ' ' + bonus.toLowerCase();
      if (placed || pend) cls += ' has-tile';
      if (pend) cls += ' pending-tile';

      const bonusKey = (r === 7 && c === 7) ? 'start' : bonus.toLowerCase();
      const bonusLabel = BONUS_LABELS[bonusKey] || '';
      const bonusName = BONUS_NAMES[bonusKey] || '';
      const isLastMove = Boolean(placed && st.move_number && placed.move_number === st.move_number);
      if (isLastMove) cls += ' is-last-move';

      if (placed) {
        const isBlank = Boolean(placed.is_blank || (!placed.letter && !placed.tile?.letter));
        if (isBlank) cls += ' blank-tile';
        const ch = (placed.assigned_letter || placed.letter || placed.tile?.letter || '').toUpperCase();
        const pts = placed.points ?? placed.tile?.points ?? 0;
        const modPip = isLastMove && bonusLabel ? `<span class="tiles-mod-pip ${bonusKey}">${bonusLabel}</span>` : '';
        cell.className = cls;
        cell.innerHTML = `${modPip}${escapeHtml(ch)}${!isBlank && pts > 0 ? `<span class="pts">${pts}</span>` : ''}`;
        cell.setAttribute('aria-label', `Row ${r + 1}, Column ${c + 1}, ${ch}${isBlank ? ' (blank)' : ` (${pts} pts)`}`);
      } else if (pend) {
        if (!pend.letter) cls += ' blank-tile';
        const ch = (pend.assigned_letter || pend.letter || '').toUpperCase();
        const modPip = bonusLabel ? `<span class="tiles-mod-pip ${bonusKey}">${bonusLabel}</span>` : '';
        cell.className = cls;
        cell.innerHTML = `${modPip}${escapeHtml(ch)}${pend.letter && pend.points > 0 ? `<span class="pts">${pend.points}</span>` : ''}`;
        cell.title = 'Recall tile';
        cell.setAttribute('aria-label', `Recall ${ch} from Row ${r + 1}, Column ${c + 1}`);
        cell.onclick = () => {
          tState.confirmPass = false;
          tState.selectedTileId = pend.tile_id;
          tState.pendingPlacements = tState.pendingPlacements.filter((p) => !(p.row === r && p.col === c));
          rerender();
        };
      } else {
        cell.className = cls;
        cell.textContent = bonusLabel;
        const label = `Row ${r + 1}, Column ${c + 1}${bonusName ? `, ${bonusName}` : ''}`;
        cell.setAttribute('aria-label', label);
        const trace = returned.get(r * 15 + c);
        if (trace) {
          const mark = document.createElement('span');
          mark.className = 'tiles-returned' + (trace.is_blank ? ' was-blank' : '');
          mark.textContent = trace.letter;
          mark.setAttribute('aria-hidden', 'true');
          cell.append(mark);
          const description = `${label}, empty, returned ${trace.is_blank ? 'blank as ' : ''}${trace.letter}`;
          traces.push({ cell, mark, label, description });
        }
        cell.onclick = () => {
          if (!canPlayTiles || tState.swapMode || tState.selectedTileId == null) return;
          tState.confirmPass = false;
          const tile = rack.find((t) => t.id === tState.selectedTileId);
          if (!tile) return;
          if (!tile.letter) {
            tState.blankPickTarget = { tile, row: r, col: c };
            rerender();
            return;
          }
          tState.pendingPlacements.push({
            tile_id: tile.id,
            letter: tile.letter,
            points: tile.points,
            row: r,
            col: c,
            assigned_letter: null,
          });
          tState.selectedTileId = null;
          rerender();
        };
      }
      boardEl.append(cell);
    }
  }
  showReturnedLetters();
  boardWrap.append(boardEl);
  layout.append(boardWrap);

  // Right Area: Bare-baize 4:3 Chairs + Challenge / Lookup Residue + Walnut Rack
  const sidebar = document.createElement('div');
  sidebar.className = 'tiles-sidebar';

  const chairsRow = document.createElement('div');
  chairsRow.className = 'tiles-chairs-grid';
  for (const sid of orderedIds) {
    const seat = (seats || []).find((s) => s.id === sid) || { id: sid, name: sid };
    // Light up EVERY active seat (including all opponents in 3–4P pending_final_challenge)
    const isTurn = activeSeats.includes(sid) && !view.finished;
    const tileCount = rackCounts[sid] ?? 0;
    chairsRow.append(renderSeatPod(seat, {
      isSelf: sid === me,
      isTurn,
      turnLabel: st.pending_challenge ? 'REVIEW' : sid === me ? 'YOUR TURN' : 'PLAYING',
      isOnline: onlineSet.has(sid),
      mediaState: video?.getSeatMediaState?.(sid),
      statText: `${view.scores?.[sid] ?? 0} pts · ${tileCount === 1 ? '1 tile' : `${tileCount} tiles`}`,
    }));
  }
  sidebar.append(chairsRow);

  const inChallenge = (view.phase === 'pending_challenge' || view.phase === 'pending_final_challenge') && st.pending_challenge;
  if (inChallenge) {
    const pc = st.pending_challenge;
    const cPanel = document.createElement('div');
    cPanel.className = 'fch-panel tiles-challenge-card';
    const wordStr = (pc.words || []).map((w) => w.word).join(', ');
    cPanel.innerHTML = `<strong>${escapeHtml(seatName(seats, pc.played_by))} played ${escapeHtml(wordStr)}${counting ? '' : ` (+${pc.total_points})`}</strong>`;
    if (legal.can_challenge || legal.can_accept) {
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.marginTop = '8px';
      if (legal.can_challenge) {
        const ch = document.createElement('button');
        ch.type = 'button';
        ch.className = 'btn';
        ch.textContent = 'Challenge';
        ch.onclick = () => sendLocked(row, { action: 'challenge' });
        row.append(ch);
      }
      if (legal.can_accept) {
        const acc = document.createElement('button');
        acc.type = 'button';
        acc.className = 'btn primary';
        acc.textContent = 'Accept';
        acc.onclick = () => sendLocked(row, { action: 'accept' });
        row.append(acc);
      }
      cPanel.append(row);
    }
    sidebar.append(cPanel);
  } else if (st.last_challenge_lookup && Array.isArray(st.last_challenge_lookup.words) && st.last_challenge_lookup.words.length) {
    // Connected transient residue: both players see the exact word-by-word lookup of the latest play
    const lcl = st.last_challenge_lookup;
    const isValidPlay = lcl.outcome === 'valid_play';
    const who = lcl.played_by === me ? 'You' : seatName(seats, lcl.played_by);
    const items = lcl.words
      .map((w) => `<span class="tiles-lookup-chip ${w.valid ? 'is-valid' : 'is-invalid'}">${escapeHtml(String(w.word || '').toUpperCase())} ${w.valid ? '✓' : '✕'}</span>`)
      .join(' ');
    const card = document.createElement('div');
    card.className = 'tiles-lookup-residue ' + (isValidPlay ? 'is-valid' : 'is-invalid');
    const verdict = isValidPlay
      ? (counting ? '' : `+${lcl.total_points ?? 0} pts`)
      : 'Tiles returned · turn passed';
    card.innerHTML = `<div class="tiles-lookup-head"><span>${escapeHtml(who)}</span><span class="muted">${escapeHtml(verdict)}</span></div><div class="tiles-lookup-chips">${items}</div>`;
    sidebar.append(card);
  }

  // Living-table persistence for shared dictionary lookups visible to all seated players
  if (dictCheck?.word) {
    const who = dictCheck.requested_by === me ? 'You' : seatName(seats, dictCheck.requested_by);
    const checkCard = document.createElement('div');
    checkCard.className = 'tiles-lookup-residue tiles-dict-residue ' + (dictCheck.valid ? 'is-valid' : 'is-invalid');
    checkCard.innerHTML = `
      <div class="tiles-lookup-head">
        <span>Dictionary · ${escapeHtml(who)}</span>
        <span class="tiles-lookup-chip ${dictCheck.valid ? 'is-valid' : 'is-invalid'}">${escapeHtml(String(dictCheck.word).toUpperCase())} ${dictCheck.valid ? '✓' : '✕'}</span>
      </div>
    `;
    sidebar.append(checkCard);
  }

  if (legal.can_record_score && (st.score_history || []).some((line) => line.written_total == null)) {
    const pen = document.createElement('button');
    pen.type = 'button';
    pen.className = 'btn';
    pen.textContent = 'Write on the score sheet';
    pen.onclick = openScore;
    sidebar.append(pen);
  }

  // Blank letter picker inline when placing a smooth blank tile
  if (tState.blankPickTarget) {
    const bp = document.createElement('div');
    bp.className = 'fch-panel';
    const bpHead = document.createElement('div');
    bpHead.className = 'fch-row';
    bpHead.style.justifyContent = 'space-between';
    bpHead.style.marginBottom = '8px';
    bpHead.innerHTML = '<strong>Choose Blank Letter</strong>';
    const cancelPick = document.createElement('button');
    cancelPick.type = 'button';
    cancelPick.className = 'btn subtle';
    cancelPick.style.padding = '3px 9px';
    cancelPick.textContent = 'Cancel';
    cancelPick.onclick = () => { tState.blankPickTarget = null; rerender(); };
    bpHead.append(cancelPick);
    bp.append(bpHead);
    const grid = document.createElement('div');
    grid.className = 'fch-row';
    for (const ch of ALPHABET) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn subtle';
      b.style.padding = '4px 8px';
      b.textContent = ch;
      b.onclick = () => {
        tState.pendingPlacements.push({
          tile_id: tState.blankPickTarget.tile.id,
          letter: null,
          points: 0,
          row: tState.blankPickTarget.row,
          col: tState.blankPickTarget.col,
          assigned_letter: ch,
        });
        tState.blankPickTarget = null;
        tState.selectedTileId = null;
        rerender();
      };
      grid.append(b);
    }
    bp.append(grid);
    sidebar.append(bp);
  }

  // Single-row sculpted walnut rack resting directly on bare green baize
  const rackArea = document.createElement('div');
  rackArea.className = 'tiles-rack-area';

  const rackRow = document.createElement('div');
  rackRow.className = 'tiles-rack-row';

  const rackEl = document.createElement('div');
  rackEl.className = 'tile-rack' + (canPlayTiles ? ' is-active-rack' : ' is-waiting');
  let swapConfirmBtnRef = null;

  const syncRackSelectionInPlace = () => {
    showReturnedLetters();
    for (const btn of rackEl.querySelectorAll('.tile-piece[data-tile-id]')) {
      const tid = Number(btn.dataset.tileId);
      const picked = tState.swapMode ? tState.swapTileIds.has(tid) : tState.selectedTileId === tid;
      btn.classList.toggle('selected', picked);
      btn.setAttribute('aria-pressed', String(picked));
    }
    if (swapConfirmBtnRef) {
      swapConfirmBtnRef.disabled = tState.swapTileIds.size === 0;
      swapConfirmBtnRef.textContent = tState.swapTileIds.size > 0
        ? `Swap ${tState.swapTileIds.size}`
        : 'Select Tiles to Swap';
    }
  };

  for (const tile of visibleRack) {
    const isSelected = canPlayTiles && (tState.swapMode ? tState.swapTileIds.has(tile.id) : tState.selectedTileId === tile.id);
    const piece = document.createElement('button');
    piece.type = 'button';
    piece.dataset.tileId = String(tile.id);
    piece.className = 'tile-piece' + (canPlayTiles ? ' is-playable' : '') + (isSelected ? ' selected' : '');
    piece.disabled = !canPlayTiles;
    if (tile.letter) {
      piece.innerHTML = `${escapeHtml(tile.letter.toUpperCase())}<span class="pts">${tile.points}</span>`;
    } else {
      piece.setAttribute('aria-label', 'Blank tile (0 points)');
    }
    piece.setAttribute('aria-pressed', String(isSelected));
    if (canPlayTiles) {
      piece.onclick = () => {
        tState.confirmPass = false;
        if (tState.swapMode) {
          if (tState.swapTileIds.has(tile.id)) tState.swapTileIds.delete(tile.id);
          else tState.swapTileIds.add(tile.id);
        } else {
          tState.selectedTileId = tState.selectedTileId === tile.id ? null : tile.id;
        }
        // Update rack selection in place without tearing down the zoomed board!
        syncRackSelectionInPlace();
      };
    }
    rackEl.append(piece);
  }
  rackRow.append(rackEl);

  if (tState.pendingPlacements.length) {
    const recallBtn = document.createElement('button');
    recallBtn.type = 'button';
    recallBtn.className = 'btn subtle tiles-recall-btn';
    recallBtn.textContent = 'Recall';
    recallBtn.onclick = () => { tState.confirmPass = false; tState.pendingPlacements = []; rerender(); };
    rackRow.append(recallBtn);
  }
  rackArea.append(rackRow);

  const actRow = document.createElement('div');
  actRow.className = 'fch-row tiles-rack-actions';

  if (tState.swapMode) {
    const swapConfirmBtn = document.createElement('button');
    swapConfirmBtn.type = 'button';
    swapConfirmBtn.className = 'btn primary';
    swapConfirmBtn.disabled = tState.swapTileIds.size === 0;
    swapConfirmBtn.textContent = tState.swapTileIds.size > 0 ? `Swap ${tState.swapTileIds.size}` : 'Select Tiles to Swap';
    swapConfirmBtn.onclick = () => {
      if (!tState.swapTileIds.size) return;
      const tile_ids = [...tState.swapTileIds];
      tState.swapMode = false;
      tState.swapTileIds.clear();
      sendLocked(actRow, { action: 'exchange', tile_ids });
    };
    swapConfirmBtnRef = swapConfirmBtn;
    actRow.append(swapConfirmBtn);

    const cancelBtn = document.createElement('button');
    cancelBtn.type = 'button';
    cancelBtn.className = 'btn subtle';
    cancelBtn.textContent = 'Cancel';
    cancelBtn.onclick = () => {
      tState.swapMode = false;
      tState.swapTileIds.clear();
      rerender();
    };
    actRow.append(cancelBtn);
  } else {
    const shuffleBtn = document.createElement('button');
    shuffleBtn.type = 'button';
    shuffleBtn.className = 'btn subtle';
    shuffleBtn.textContent = 'Shuffle';
    shuffleBtn.onclick = () => {
      tState.confirmPass = false;
      for (let i = tState.rackOrderIds.length - 1; i > 0; i--) {
        const j = Math.floor(Math.random() * (i + 1));
        [tState.rackOrderIds[i], tState.rackOrderIds[j]] = [tState.rackOrderIds[j], tState.rackOrderIds[i]];
      }
      rerender();
    };
    actRow.append(shuffleBtn);

    const playBtn = document.createElement('button');
    playBtn.type = 'button';
    playBtn.className = 'btn primary';
    playBtn.disabled = !canPlayTiles || !tState.pendingPlacements.length;
    playBtn.textContent = 'Play Word';
    playBtn.onclick = () => {
      const placements = tState.pendingPlacements.map((p) => {
        const obj = { tile_id: p.tile_id, row: p.row, col: p.col };
        if (!p.letter && p.assigned_letter) obj.assigned_letter = p.assigned_letter;
        return obj;
      });
      // Keep pendingPlacements on board until the server accepts and advances move_number
      sendLocked(actRow, { action: 'play_tiles', placements });
    };
    actRow.append(playBtn);

    if (canPlayTiles && legal.can_exchange && !tState.pendingPlacements.length) {
      const swapBtn = document.createElement('button');
      swapBtn.type = 'button';
      swapBtn.className = 'btn subtle';
      swapBtn.textContent = 'Swap';
      swapBtn.onclick = () => {
        tState.confirmPass = false;
        tState.selectedTileId = null;
        tState.swapMode = true;
        tState.swapTileIds.clear();
        rerender();
      };
      actRow.append(swapBtn);
    }

    if (legal.can_pass) {
      const passBtn = document.createElement('button');
      passBtn.type = 'button';
      passBtn.className = 'btn subtle';
      passBtn.textContent = tState.confirmPass ? 'Confirm Pass' : 'Pass';
      passBtn.onclick = () => {
        if (!tState.confirmPass) { tState.confirmPass = true; rerender(); return; }
        tState.confirmPass = false;
        tState.pendingPlacements = [];
        sendLocked(actRow, { action: 'pass' });
      };
      actRow.append(passBtn);
    }
  }
  rackArea.append(actRow);
  sidebar.append(rackArea);

  if (view.finished) {
    // Render endgame leftover-rack adjustments clearly above the final paper score pad
    if (Array.isArray(st.endgame_adjustments) && st.endgame_adjustments.length) {
      const adjCard = document.createElement('div');
      adjCard.className = 'fch-panel tiles-endgame-card';
      const title = document.createElement('strong');
      title.className = 'tiles-endgame-title';
      title.textContent = 'Endgame rack adjustments';
      adjCard.append(title);
      const list = document.createElement('div');
      list.className = 'tiles-endgame-list';
      for (const adj of st.endgame_adjustments) {
        const row = document.createElement('div');
        row.className = 'tiles-endgame-row';
        const name = cleanSeatLabel(seats, adj.seat, me);
        const delta = adj.score_delta ?? 0;
        const sign = delta > 0 ? `+${delta}` : delta < 0 ? `−${Math.abs(delta)}` : '0';
        const detail = adj.remaining_points > 0
          ? `${adj.remaining_points} pts left on rack`
          : (delta > 0 ? 'Went out · opponents’ racks' : 'Empty rack');
        row.innerHTML = `<span>${escapeHtml(name)} <small class="muted">· ${escapeHtml(detail)}</small></span><strong>${sign}</strong>`;
        list.append(row);
      }
      adjCard.append(list);
      sidebar.append(adjCard);
    }
    sidebar.append(buildTilesPad());
    replayOnTable(sidebar, view, ctx);
  }

  layout.append(sidebar);
  root.append(layout);

  // Restore saved zoomed board scroll position immediately after mounting
  if (tState.zoomed && (tState.scrollLeft || tState.scrollTop)) {
    boardWrap.scrollLeft = tState.scrollLeft;
    boardWrap.scrollTop = tState.scrollTop;
  }
}
