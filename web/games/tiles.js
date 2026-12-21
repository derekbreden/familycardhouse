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
} from './common.js';

let rackOrderIds = [];
let selectedTileId = null;
let pendingPlacements = [];
let blankPickTarget = null;
let zoomed = false;
let confirmPass = false;
let swapMode = false;
let swapTileIds = new Set();
let lastMoveKey = '';

const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('');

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
  const counting = st.rules?.manual_count_aloud && !view.finished;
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
    swapMode = false;
    swapTileIds.clear();
  }

  const rackIds = new Set(rack.map((t) => t.id));
  pendingPlacements = pendingPlacements.filter((p) => rackIds.has(p.tile_id));
  if (selectedTileId != null && !rackIds.has(selectedTileId)) selectedTileId = null;
  for (const id of [...swapTileIds]) {
    if (!rackIds.has(id)) swapTileIds.delete(id);
  }
  if (!myTurn || !legal.can_exchange || pendingPlacements.length > 0) {
    swapMode = false;
    swapTileIds.clear();
  }

  // Maintain user shuffle order cleanly
  rackOrderIds = rackOrderIds.filter((id) => rackIds.has(id));
  for (const t of rack) {
    if (!rackOrderIds.includes(t.id)) rackOrderIds.push(t.id);
  }
  const byId = new Map(rack.map((t) => [t.id, t]));
  const pendingIds = new Set(pendingPlacements.map((p) => p.tile_id));
  const visibleRack = rackOrderIds.filter((id) => !pendingIds.has(id)).map((id) => byId.get(id)).filter(Boolean);

  root.replaceChildren();

  const perSeat = new Map(orderedIds.map((sid) => [sid, []]));
  for (const entry of st.score_history || []) {
    if (!perSeat.has(entry.seat)) perSeat.set(entry.seat, []);
    perSeat.get(entry.seat).push(entry);
  }

  function writeScore(entry, button) {
    const pad = button.closest('.paper-pad');
    pad.querySelector('.paper-pen')?.remove();
    const last = pad.querySelector('.paper-write:disabled');
    if (last) {
      last.disabled = false;
      if (!last.firstElementChild) last.textContent = 'Write';
    }
    button.disabled = true;
    if (entry.written_total == null) button.textContent = '—';
    const form = document.createElement('form');
    form.className = 'paper-pen';
    const label = document.createElement('label');
    label.textContent = cleanSeatLabel(seats, entry.seat, me) + ' · ' + entry.words.join(', ') + ' · Running total';
    const total = document.createElement('input');
    total.type = 'number';
    total.inputMode = 'numeric';
    total.min = '0';
    total.max = '99999';
    total.required = true;
    total.value = entry.written_total ?? '';
    label.append(total);
    const submit = document.createElement('button');
    submit.textContent = entry.written_total == null ? 'Write' : 'Correct';
    form.append(label, submit);
    form.onsubmit = event => {
      event.preventDefault();
      sendAction({ action: 'record_score', move_number: entry.move_number, total: total.valueAsNumber });
      button.closest('dialog').close();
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
        const isLatest = !list.slice(t + 1).some(e => !counting || e.written_total != null);
        cells[sid] = {
          cumulative: entry.cumulative_score,
          write: legal.can_record_score ? button => writeScore(entry, button) : null,
          writeLabel: 'Write total for ' + cleanSeatLabel(seats, sid, me) + ' after ' + entry.words.join(', '),
          blank: counting && entry.written_total == null,
          note: (entry.words && entry.words[0]) || '',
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

  // Expose Dictionary inside Table Menu instead of permanent right-hand sidebar
  if (legal.can_lookup_word && ctx.setTableMenuContent) {
    ctx.setTableMenuContent('Check a word', [buildDictionaryLookup()]);
  }

  // Peeking-Edge Score Sheet (hidden when full score sheet is already visible at match end!)
  if (!view.finished) {
    const priorsFor = (sid) => (perSeat.get(sid) || [])
      .map((e) => e.cumulative_score)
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

  // Left: 15x15 Walnut Board resting directly on bare baize (ZERO dark outer chrome box!)
  const boardWrap = document.createElement('div');
  boardWrap.className = 'tiles-board-wrap';

  const boardHead = document.createElement('div');
  boardHead.className = 'fch-row tiles-board-head';
  const bagCount = st.bag_count ?? 0;
  boardHead.innerHTML = `<span class="muted">${bagCount} ${bagCount === 1 ? 'tile' : 'tiles'} in bag</span>`;

  const zoomBtn = document.createElement('button');
  zoomBtn.type = 'button';
  zoomBtn.className = 'pill tiles-zoom-btn';
  zoomBtn.setAttribute('aria-pressed', String(zoomed));
  zoomBtn.textContent = zoomed ? 'Reset Zoom' : 'Zoom In';
  zoomBtn.onclick = () => { zoomed = !zoomed; rerender(); };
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

      const bLabels = { start: '★', dl: '2L', tl: '3L', dw: '2W', tw: '3W' };
      const bonusLabel = (r === 7 && c === 7) ? '★' : (bLabels[bonus.toLowerCase()] || '');
      const isLastMove = Boolean(placed && st.move_number && placed.move_number === st.move_number);
      if (isLastMove) cls += ' is-last-move';

      if (placed) {
        const isBlank = Boolean(placed.is_blank || (!placed.letter && !placed.tile?.letter));
        if (isBlank) cls += ' blank-tile';
        const ch = (placed.assigned_letter || placed.letter || placed.tile?.letter || '').toUpperCase();
        const pts = placed.points ?? placed.tile?.points ?? 0;
        const modPip = isLastMove && bonusLabel ? `<span class="tiles-mod-pip ${bonus.toLowerCase() || 'start'}">${bonusLabel}</span>` : '';
        cell.className = cls;
        cell.innerHTML = `${modPip}${escapeHtml(ch)}${!isBlank && pts > 0 ? `<span class="pts">${pts}</span>` : ''}`;
      } else if (pend) {
        if (!pend.letter) cls += ' blank-tile';
        const ch = (pend.assigned_letter || pend.letter || '').toUpperCase();
        const modPip = bonusLabel ? `<span class="tiles-mod-pip ${bonus.toLowerCase() || 'start'}">${bonusLabel}</span>` : '';
        cell.className = cls;
        cell.innerHTML = `${modPip}${escapeHtml(ch)}${pend.letter && pend.points > 0 ? `<span class="pts">${pend.points}</span>` : ''}`;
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
        cell.textContent = bonusLabel;
        cell.onclick = () => {
          if (!myTurn || swapMode || selectedTileId == null) return;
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

  // Right Area: Bare-baize 4:3 Chairs + Inline Challenge Review + Walnut Rack + Shuffle/Recall
  const sidebar = document.createElement('div');
  sidebar.className = 'tiles-sidebar';

  const chairsRow = document.createElement('div');
  chairsRow.className = 'tiles-chairs-grid';
  for (const sid of orderedIds) {
    const seat = (seats || []).find((s) => s.id === sid) || { id: sid, name: sid };
    const isTurn = activeSeats.includes(sid) && !view.finished && (activeSeats.length === 1 || sid === me);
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
    if (legal.can_lookup_word) {
      const dictInline = buildDictionaryLookup();
      dictInline.style.marginTop = '10px';
      cPanel.append(dictInline);
    }
    sidebar.append(cPanel);
  } else if (st.last_challenge_lookup && Array.isArray(st.last_challenge_lookup.words) && st.last_challenge_lookup.words.length) {
    // Connected transient residue: both players see the exact word-by-word lookup of the latest play
    // until the next move naturally replaces it.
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
      : 'Returned to rack · turn passed';
    card.innerHTML = `<div class="tiles-lookup-head"><span>${escapeHtml(who)}</span><span class="muted">${escapeHtml(verdict)}</span></div><div class="tiles-lookup-chips">${items}</div>`;
    sidebar.append(card);
  }

  if (legal.can_record_score && st.score_history.some(line => line.written_total == null)) {
    const pen = document.createElement('button');
    pen.className = 'btn';
    pen.textContent = 'Write on the score sheet';
    pen.onclick = openScore;
    sidebar.append(pen);
  }

  // Blank letter picker inline when placing a smooth blank tile
  if (blankPickTarget) {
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
    cancelPick.onclick = () => { blankPickTarget = null; rerender(); };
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

  // Single-row sculpted walnut rack resting directly on bare green baize + Shuffle / Recall beside rack!
  const rackArea = document.createElement('div');
  rackArea.className = 'tiles-rack-area';

  const rackRow = document.createElement('div');
  rackRow.className = 'tiles-rack-row';

  const rackEl = document.createElement('div');
  rackEl.className = 'tile-rack';
  for (const tile of visibleRack) {
    const isSelected = swapMode ? swapTileIds.has(tile.id) : selectedTileId === tile.id;
    const piece = document.createElement('button');
    piece.type = 'button';
    piece.className = 'tile-piece' + (isSelected ? ' selected' : '');
    // Smooth blank 0-pt tile on rack (no "?" clutter!)
    if (tile.letter) {
      piece.innerHTML = `${escapeHtml(tile.letter.toUpperCase())}<span class="pts">${tile.points}</span>`;
    } else {
      piece.setAttribute('aria-label', 'Blank tile (0 points)');
    }
    piece.setAttribute('aria-pressed', String(isSelected));
    piece.onclick = () => {
      confirmPass = false;
      if (swapMode) {
        if (swapTileIds.has(tile.id)) swapTileIds.delete(tile.id);
        else swapTileIds.add(tile.id);
      } else {
        selectedTileId = selectedTileId === tile.id ? null : tile.id;
      }
      rerender();
    };
    rackEl.append(piece);
  }
  rackRow.append(rackEl);

  if (pendingPlacements.length) {
    const recallBtn = document.createElement('button');
    recallBtn.type = 'button';
    recallBtn.className = 'btn subtle tiles-recall-btn';
    recallBtn.textContent = 'Recall';
    recallBtn.onclick = () => { confirmPass = false; pendingPlacements = []; rerender(); };
    rackRow.append(recallBtn);
  }
  rackArea.append(rackRow);

  const actRow = document.createElement('div');
  actRow.className = 'fch-row tiles-rack-actions';

  if (swapMode) {
    const swapConfirmBtn = document.createElement('button');
    swapConfirmBtn.type = 'button';
    swapConfirmBtn.className = 'btn primary';
    swapConfirmBtn.disabled = swapTileIds.size === 0;
    swapConfirmBtn.textContent = swapTileIds.size > 0 ? `Swap ${swapTileIds.size}` : 'Select Tiles to Swap';
    swapConfirmBtn.onclick = () => {
      if (!swapTileIds.size) return;
      const tile_ids = [...swapTileIds];
      swapMode = false;
      swapTileIds.clear();
      sendAction({ action: 'exchange', tile_ids });
    };
    actRow.append(swapConfirmBtn);

    const cancelBtn = document.createElement('button');
    cancelBtn.type = 'button';
    cancelBtn.className = 'btn subtle';
    cancelBtn.textContent = 'Cancel';
    cancelBtn.onclick = () => {
      swapMode = false;
      swapTileIds.clear();
      rerender();
    };
    actRow.append(cancelBtn);
  } else {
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
      // Keep pendingPlacements on board until the server accepts and advances move_number
      // so a geometry error doesn't wipe a laid-out word.
      sendAction({ action: 'play_tiles', placements });
    };
    actRow.append(playBtn);

    if (myTurn && legal.can_exchange && !pendingPlacements.length) {
      const swapBtn = document.createElement('button');
      swapBtn.type = 'button';
      swapBtn.className = 'btn subtle';
      swapBtn.textContent = 'Swap';
      swapBtn.onclick = () => {
        confirmPass = false;
        selectedTileId = null;
        swapMode = true;
        swapTileIds.clear();
        rerender();
      };
      actRow.append(swapBtn);
    }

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
  }
  rackArea.append(actRow);
  sidebar.append(rackArea);

  if (view.finished) {
    sidebar.append(buildTilesPad());
    replayOnTable(sidebar, view, ctx);
  }

  layout.append(sidebar);
  root.append(layout);
}
