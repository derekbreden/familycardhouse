import { bindRootClear, prefersReducedMotion } from './hand.js';
import {
  renderPaperScorePad,
  openPaperPadOverlay,
  replayOnTable,
} from './scorepad.js';
import {
  element,
  seatName,
  cleanSeatLabel,
  escapeHtml,
  getRootState,
  lockActionButtons,
  mountTableScaffold,
} from './table.js';

const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('');
const BONUS_LABELS = { start: '★', dl: '2L', tl: '3L', dw: '2W', tw: '3W' };
const BONUS_NAMES = {
  start: 'Start',
  dl: 'Double letter',
  tl: 'Triple letter',
  dw: 'Double word',
  tw: 'Triple word',
};

// Seats stay in board order, including when the other end of the call is looking.
function makeScoreRow(ids, me, makePod) {
  const row = element('div', 'tiles-scores');
  row.setAttribute('role', 'group');
  row.setAttribute('aria-label', 'Scores');
  const entries = new Map();
  for (const id of ids) {
    const place = element('div', 'tiles-place');
    const fallback = id === me ? 'You' : `Player ${ids.indexOf(id) + 1}`;
    const button = element('button', 'tiles-score');
    button.type = 'button';
    button.dataset.seat = id;
    button.classList.toggle('is-self', id === me);
    button.setAttribute('aria-haspopup', 'dialog');
    const arrow = element('span', 'tiles-turn');
    arrow.setAttribute('aria-hidden', 'true');
    arrow.hidden = true;
    arrow.innerHTML = '<svg viewBox="0 0 32 26"><path d="M4 8h10V4q0-2 2-.8l13 8.5q2 1.3 0 2.6l-13 8.5q-2 1.2-2-.8v-4H4q-3 0-3-3v-4q0-3 3-3Z"/></svg>';
    const name = element('span', 'tiles-score-name');
    const prior = element('s', 'tiles-score-prior');
    const total = element('span', 'tiles-score-total');
    const space = element('span', 'tiles-score-space');
    space.append(prior);
    button.append(arrow, name, space, total);
    entries.set(id, { button, arrow, name, prior, total, fallback });
    place.append(makePod(id), button);
    row.append(place);
  }
  return { row, entries };
}

function moveTurn(from, to) {
  if (!from || !to || from === to || prefersReducedMotion()) return;
  const x = from.offsetLeft - to.offsetLeft;
  const y = from.offsetTop - to.offsetTop;
  const dip = to.offsetHeight * .48;
  // Tuck the pointer just under the names as it moves to the next chair.
  const step = (left, top, scale) => ({ transform: `translate(${left}px, ${top}px) scale(${scale})` });
  to.querySelector('.tiles-turn').animate([
    step(x, y, 1), step(x, y + dip, .44), step(0, dip, .44), step(0, 0, 1),
  ], { duration: 490, easing: 'ease-in-out' });
}

function updateScores({ row, entries }, view, seats, perSeat, counting, openScore) {
  const active = view.finished ? [] : view.active_seats || [];
  const previous = row.querySelectorAll('[aria-current="true"]');
  row.classList.toggle('is-finished', Boolean(view.finished));
  for (const [id, { button, arrow, name, prior, total, fallback }] of entries) {
    const turn = active.includes(id);
    const label = seats.find(seat => seat.id === id)?.name || fallback;
    const score = view.scores?.[id] ?? 0;
    const history = perSeat.get(id);
    const before = counting ? history.filter(e => e.written_total != null).at(-2)?.written_total
      : history.at(-2)?.cumulative_score;
    name.textContent = label;
    total.textContent = score;
    prior.hidden = before == null || before === score;
    prior.textContent = before ?? '';
    arrow.hidden = !turn;
    const action = turn ? (view.state.pending_challenge ? ', reviewing' : ', current turn') : '';
    button.setAttribute('aria-label', `${label}, ${score} ${score === 1 ? 'point' : 'points'}${action}. Open score sheet`);
    button.setAttribute('aria-current', String(turn));
    button.onclick = openScore;
  }
  if (previous.length === 1 && active.length === 1) moveTurn(previous[0], entries.get(active[0])?.button);
}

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

  // Key draft resets on move_number + board_hash (NOT view.phase) so resolving a prior pending_challenge preserves staged tiles!
  const boardKey = `${me}:${st.move_number || 0}:${boardSignature(board)}`;
  if (ctx.newGame) {
    tState.rackOrderIds = [];
    tState.zoomed = false;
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
  if (tState.blankPickTarget) {
    const bpTileId = tState.blankPickTarget.tile?.id;
    const bpCell = board[tState.blankPickTarget.row]?.[tState.blankPickTarget.col];
    const bpPlaced = bpCell?.tile !== undefined ? bpCell.tile : bpCell;
    const bpPending = tState.pendingPlacements.some(
      (p) => p.row === tState.blankPickTarget.row && p.col === tState.blankPickTarget.col,
    );
    if (!canPlayTiles || tState.swapMode || !rackIds.has(bpTileId) || bpPlaced || bpPending
      || tState.pendingPlacements.some((p) => p.tile_id === bpTileId)) {
      tState.blankPickTarget = null;
    }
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
    const unlock = lockActionButtons(container);
    if (container === sc.actRow) sc.rackLock = { version: view.version, unlock };
    sendAction(payload);
  };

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

  // Mount persistent keyed scaffold so .tiles-board-wrap keeps zoomed scroll naturally
  // and each player’s camera stays attached when the turn moves.
  const rosterKey = JSON.stringify([me, orderedIds]);
  const sc = mountTableScaffold(root, 'tiles', ({ seatPod }) => {
    const layout = document.createElement('div');
    layout.className = 'tiles-layout';

    // Left: persistent 15x15 Walnut Board resting directly on bare baize
    const boardWrap = document.createElement('div');
    boardWrap.className = 'tiles-board-wrap';

    const boardHead = document.createElement('div');
    boardHead.className = 'fch-row tiles-board-head';
    const bagLabel = document.createElement('span');
    bagLabel.className = 'muted';
    const zoomBtn = document.createElement('button');
    zoomBtn.type = 'button';
    zoomBtn.className = 'pill tiles-zoom-btn';
    boardHead.append(bagLabel, zoomBtn);
    const scores = makeScoreRow(orderedIds, me, (id) => seatPod({ id }, { isSelf: id === me }));
    const tabletop = element('div', 'tiles-tabletop');
    const top = element('div', 'tiles-top');
    top.append(boardHead, scores.row);
    tabletop.append(top, boardWrap);

    const boardEl = document.createElement('div');
    boardEl.className = 'tiles-board';
    const cells = [];
    const shell = {
      nodes: [layout],
      anchor: layout,
      layout,
      boardWrap,
      scores,
      bagLabel,
      zoomBtn,
      boardEl,
      cells,
      statusBox: null,
      rackRow: null,
      actRow: null,
      endgameBox: null,
      latest: null,
    };

    zoomBtn.onclick = () => shell.latest?.toggleZoom();

    for (let r = 0; r < 15; r++) {
      for (let c = 0; c < 15; c++) {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'tiles-cell';
        btn.disabled = true;
        btn.onclick = () => shell.latest?.onCellClick(r, c);
        boardEl.append(btn);
        cells.push({ btn, lastSig: '', mark: null, label: '', description: '', hasPlaced: false, hasPending: false });
      }
    }
    boardWrap.append(boardEl);
    layout.append(tabletop);

    // Status, rack and endgame
    const sidebar = document.createElement('div');
    sidebar.className = 'tiles-sidebar';

    const statusBox = document.createElement('div');
    statusBox.style.display = 'none';
    statusBox.hidden = true;
    sidebar.append(statusBox);

    const rackArea = document.createElement('div');
    rackArea.className = 'tiles-rack-area';
    const rackRow = document.createElement('div');
    rackRow.className = 'tiles-rack-row';
    const actRow = document.createElement('div');
    actRow.className = 'fch-row tiles-rack-actions';
    rackArea.append(rackRow, actRow);
    sidebar.append(rackArea);

    const endgameBox = document.createElement('div');
    endgameBox.style.display = 'none';
    endgameBox.hidden = true;
    sidebar.append(endgameBox);

    layout.append(sidebar);

    shell.statusBox = statusBox;
    shell.rackRow = rackRow;
    shell.actRow = actRow;
    shell.endgameBox = endgameBox;
    return shell;
  }, { key: rosterKey, reset: Boolean(ctx.newGame) });

  if (sc.rackLock && sc.rackLock.version !== view.version) {
    sc.rackLock.unlock();
    sc.rackLock = null;
  }
  updateScores(sc.scores, view, seats, perSeat, counting, openScore);

  // Update latest click handlers for persistent board cells and zoom control
  sc.latest = {
    toggleZoom() {
      tState.zoomed = !tState.zoomed;
      if (!tState.zoomed) {
        sc.boardWrap.scrollLeft = 0;
        sc.boardWrap.scrollTop = 0;
      }
      rerender();
    },
    onCellClick(r, c) {
      const cellData = board[r]?.[c];
      const placed = cellData?.tile !== undefined ? cellData.tile : cellData;
      if (placed) return;
      const pend = tState.pendingPlacements.find((p) => p.row === r && p.col === c);
      if (pend) {
        tState.confirmPass = false;
        tState.blankPickTarget = null;
        tState.selectedTileId = pend.tile_id;
        tState.pendingPlacements = tState.pendingPlacements.filter((p) => !(p.row === r && p.col === c));
        rerender();
        return;
      }
      if (!canPlayTiles || tState.swapMode || tState.selectedTileId == null) return;
      tState.confirmPass = false;
      const tile = rack.find((t) => t.id === tState.selectedTileId);
      if (!tile) return;
      if (!tile.letter) {
        tState.blankPickTarget = { tile, row: r, col: c };
        rerender();
        return;
      }
      tState.blankPickTarget = null;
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
    },
  };

  // Patch board header + zoom class without detaching .tiles-board-wrap
  const bagCount = st.bag_count ?? 0;
  const bagText = `${bagCount} ${bagCount === 1 ? 'tile' : 'tiles'} in bag`;
  if (sc.bagLabel.textContent !== bagText) sc.bagLabel.textContent = bagText;
  sc.zoomBtn.setAttribute('aria-pressed', String(tState.zoomed));
  sc.zoomBtn.textContent = tState.zoomed ? 'Reset Zoom' : 'Zoom In';
  sc.boardEl.classList.toggle('zoomed', tState.zoomed);

  // Patch ONLY changed board cells in place
  const returned = new Map((st.returned_tiles || []).map((tile) => [tile.row * 15 + tile.col, tile]));
  const traces = [];
  function showReturnedLetters() {
    const placing = tState.selectedTileId != null || tState.pendingPlacements.length > 0;
    for (const entry of traces) {
      entry.mark.hidden = placing;
      entry.btn.setAttribute('aria-label', placing ? entry.label : entry.description);
    }
  }

  function syncBoardTargetsInPlace() {
    const holdingTile = Boolean(canPlayTiles && !tState.swapMode && tState.selectedTileId != null);
    for (const entry of sc.cells) {
      const actionable = Boolean(entry.hasPending || (holdingTile && !entry.hasPlaced));
      entry.btn.disabled = !actionable;
      entry.btn.classList.toggle('is-target', actionable && !entry.hasPending);
    }
  }

  for (let r = 0; r < 15; r++) {
    for (let c = 0; c < 15; c++) {
      const idx = r * 15 + c;
      const entry = sc.cells[idx];
      const cell = entry.btn;
      const cellData = board[r]?.[c];
      const placed = cellData?.tile !== undefined ? cellData.tile : cellData;
      const bonusRaw = cellData?.bonus || '';
      const bonus = typeof bonusRaw === 'string' && bonusRaw !== 'none' ? bonusRaw : '';
      const pend = tState.pendingPlacements.find((p) => p.row === r && p.col === c);
      entry.hasPlaced = Boolean(placed);
      entry.hasPending = Boolean(pend);

      const bonusKey = (r === 7 && c === 7) ? 'start' : bonus.toLowerCase();
      const bonusLabel = BONUS_LABELS[bonusKey] || '';
      const bonusName = BONUS_NAMES[bonusKey] || '';
      const isLastMove = Boolean(placed && st.move_number && placed.move_number === st.move_number);
      const trace = (!placed && !pend) ? returned.get(idx) : null;

      let cellSig;
      if (placed) {
        const isBlank = Boolean(placed.is_blank || (!placed.letter && !placed.tile?.letter));
        const ch = (placed.assigned_letter || placed.letter || placed.tile?.letter || '').toUpperCase();
        const pts = placed.points ?? placed.tile?.points ?? 0;
        cellSig = `P:${bonus}:${bonusKey}:${isLastMove ? 1 : 0}:${isBlank ? 1 : 0}:${ch}:${pts}`;
      } else if (pend) {
        const ch = (pend.assigned_letter || pend.letter || '').toUpperCase();
        cellSig = `D:${bonus}:${bonusKey}:${pend.letter ? 1 : 0}:${ch}:${pend.points ?? 0}`;
      } else {
        cellSig = `E:${bonus}:${bonusKey}:${trace ? `${trace.letter}:${trace.is_blank ? 1 : 0}` : ''}`;
      }

      if (entry.lastSig !== cellSig) {
        entry.lastSig = cellSig;
        entry.mark = null;
        entry.label = '';
        entry.description = '';

        let cls = 'tiles-cell';
        if (bonus) cls += ' ' + bonus.toLowerCase();
        if (placed || pend) cls += ' has-tile';
        if (pend) cls += ' pending-tile';
        if (isLastMove) cls += ' is-last-move';

        if (placed) {
          const isBlank = Boolean(placed.is_blank || (!placed.letter && !placed.tile?.letter));
          if (isBlank) cls += ' blank-tile';
          const ch = (placed.assigned_letter || placed.letter || placed.tile?.letter || '').toUpperCase();
          const pts = placed.points ?? placed.tile?.points ?? 0;
          const modPip = isLastMove && bonusLabel ? `<span class="tiles-mod-pip ${bonusKey}">${bonusLabel}</span>` : '';
          cell.className = cls;
          cell.title = '';
          cell.innerHTML = `${modPip}${escapeHtml(ch)}${!isBlank && pts > 0 ? `<span class="pts">${pts}</span>` : ''}`;
          cell.setAttribute('aria-label', `Row ${r + 1}, Column ${c + 1}, ${ch}${isBlank ? ' (blank)' : ` (${pts} pts)`}`);
        } else if (pend) {
          if (!pend.letter) cls += ' blank-tile';
          const ch = (pend.assigned_letter || pend.letter || '').toUpperCase();
          const modPip = bonusLabel ? `<span class="tiles-mod-pip ${bonusKey}">${bonusLabel}</span>` : '';
          cell.className = cls;
          cell.title = 'Recall tile';
          cell.innerHTML = `${modPip}${escapeHtml(ch)}${pend.letter && pend.points > 0 ? `<span class="pts">${pend.points}</span>` : ''}`;
          cell.setAttribute('aria-label', `Recall ${ch} from Row ${r + 1}, Column ${c + 1}`);
        } else {
          cell.className = cls;
          cell.title = '';
          cell.textContent = bonusLabel;
          const label = `Row ${r + 1}, Column ${c + 1}${bonusName ? `, ${bonusName}` : ''}`;
          cell.setAttribute('aria-label', label);
          if (trace) {
            const mark = document.createElement('span');
            mark.className = 'tiles-returned' + (trace.is_blank ? ' was-blank' : '');
            mark.textContent = trace.letter;
            mark.setAttribute('aria-hidden', 'true');
            cell.append(mark);
            entry.mark = mark;
            entry.label = label;
            entry.description = `${label}, empty, returned ${trace.is_blank ? 'blank as ' : ''}${trace.letter}`;
          }
        }
      }
      if (entry.mark) traces.push(entry);
    }
  }
  showReturnedLetters();
  syncBoardTargetsInPlace();

  // Patch ALL seat pods IN PLACE so live <video> elements NEVER detach
  for (const sid of orderedIds) {
    const seat = (seats || []).find((s) => s.id === sid) || { id: sid, name: sid };
    const tileCount = rackCounts[sid] ?? 0;
    sc.patchSeat(sid, {
      seat,
      isSelf: sid === me,
      isOnline: onlineSet.has(sid),
      mediaState: video?.getSeatMediaState?.(sid) ?? null,
      statText: tileCount === 1 ? '1 tile' : `${tileCount} tiles`,
    });
  }

  // Dynamic status / challenge / lookup / write-score / blank-picker panels
  const statusNodes = [];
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
    statusNodes.push(cPanel);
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
    statusNodes.push(card);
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
    statusNodes.push(checkCard);
  }

  if (legal.can_record_score && (st.score_history || []).some((line) => line.written_total == null)) {
    const pen = document.createElement('button');
    pen.type = 'button';
    pen.className = 'btn';
    pen.textContent = 'Write on the score sheet';
    pen.onclick = openScore;
    statusNodes.push(pen);
  }

  // Blank letter picker inline when placing a smooth blank tile
  let blankPickerEl = null;
  if (tState.blankPickTarget) {
    const bp = document.createElement('div');
    bp.className = 'fch-panel tiles-blank-picker';
    const bpHead = document.createElement('div');
    bpHead.className = 'fch-row';
    bpHead.style.justifyContent = 'space-between';
    bpHead.style.marginBottom = '8px';
    bpHead.innerHTML = '<strong>Choose Blank Letter</strong>';
    const cancelPick = document.createElement('button');
    cancelPick.type = 'button';
    cancelPick.className = 'btn subtle';
    cancelPick.style.minHeight = '40px';
    cancelPick.style.padding = '6px 12px';
    cancelPick.textContent = 'Cancel';
    cancelPick.onclick = () => { clearBlankPickerInPlace(); };
    bpHead.append(cancelPick);
    bp.append(bpHead);
    const grid = document.createElement('div');
    grid.className = 'fch-row tiles-blank-grid';
    grid.style.gap = '6px';
    grid.style.justifyContent = 'center';
    for (const ch of ALPHABET) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn subtle tiles-blank-letter';
      b.style.minWidth = '40px';
      b.style.minHeight = '42px';
      b.style.padding = '4px';
      b.style.fontWeight = '800';
      b.textContent = ch;
      b.onclick = () => {
        if (!tState.blankPickTarget) return;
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
    blankPickerEl = bp;
    statusNodes.push(bp);
  }

  sc.statusBox.replaceChildren(...statusNodes);
  sc.statusBox.hidden = statusNodes.length === 0;
  sc.statusBox.style.display = statusNodes.length ? 'contents' : 'none';

  const clearBlankPickerInPlace = () => {
    if (!tState.blankPickTarget && !blankPickerEl) return false;
    tState.blankPickTarget = null;
    if (blankPickerEl) {
      blankPickerEl.remove();
      blankPickerEl = null;
      const hasStatus = sc.statusBox.childNodes.length > 0;
      sc.statusBox.hidden = !hasStatus;
      sc.statusBox.style.display = hasStatus ? 'contents' : 'none';
    }
    return true;
  };

  // Single-row sculpted walnut rack resting directly on bare green baize
  const rackEl = document.createElement('div');
  rackEl.className = 'tile-rack' + (canPlayTiles ? ' is-active-rack' : ' is-waiting');
  let swapConfirmBtnRef = null;
  let passBtnRef = null;

  const syncPassButtonInPlace = () => {
    if (!passBtnRef) return;
    passBtnRef.textContent = tState.confirmPass ? 'Confirm Pass' : 'Pass';
    passBtnRef.setAttribute('aria-pressed', String(tState.confirmPass));
  };

  const syncRackSelectionInPlace = () => {
    showReturnedLetters();
    syncBoardTargetsInPlace();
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
    syncPassButtonInPlace();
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
        clearBlankPickerInPlace();
        if (tState.swapMode) {
          if (tState.swapTileIds.has(tile.id)) tState.swapTileIds.delete(tile.id);
          else tState.swapTileIds.add(tile.id);
        } else {
          tState.selectedTileId = tState.selectedTileId === tile.id ? null : tile.id;
        }
        syncRackSelectionInPlace();
      };
    }
    rackEl.append(piece);
  }

  sc.rackRow.replaceChildren(rackEl);
  const actNodes = [];
  if (tState.pendingPlacements.length) {
    const recallBtn = document.createElement('button');
    recallBtn.type = 'button';
    recallBtn.className = 'btn subtle tiles-recall-btn';
    recallBtn.textContent = 'Recall';
    recallBtn.onclick = () => {
      tState.confirmPass = false;
      tState.blankPickTarget = null;
      tState.pendingPlacements = [];
      rerender();
    };
    actNodes.push(recallBtn);
  }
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
      tState.blankPickTarget = null;
      sendLocked(sc.actRow, { action: 'exchange', tile_ids });
    };
    swapConfirmBtnRef = swapConfirmBtn;
    actNodes.push(swapConfirmBtn);

    const cancelBtn = document.createElement('button');
    cancelBtn.type = 'button';
    cancelBtn.className = 'btn subtle';
    cancelBtn.textContent = 'Cancel';
    cancelBtn.onclick = () => {
      tState.swapMode = false;
      tState.swapTileIds.clear();
      tState.blankPickTarget = null;
      rerender();
    };
    actNodes.push(cancelBtn);
  } else {
    const shuffleBtn = document.createElement('button');
    shuffleBtn.type = 'button';
    shuffleBtn.className = 'btn subtle';
    shuffleBtn.textContent = 'Shuffle';
    shuffleBtn.disabled = visibleRack.length <= 1 || Boolean(view.finished);
    shuffleBtn.onclick = () => {
      if (visibleRack.length <= 1 || view.finished) return;
      tState.confirmPass = false;
      tState.blankPickTarget = null;
      for (let i = tState.rackOrderIds.length - 1; i > 0; i--) {
        const j = Math.floor(Math.random() * (i + 1));
        [tState.rackOrderIds[i], tState.rackOrderIds[j]] = [tState.rackOrderIds[j], tState.rackOrderIds[i]];
      }
      rerender();
    };
    actNodes.push(shuffleBtn);

    const playBtn = document.createElement('button');
    playBtn.type = 'button';
    playBtn.className = 'btn primary';
    playBtn.disabled = !canPlayTiles || !tState.pendingPlacements.length;
    playBtn.textContent = 'Play Word';
    playBtn.onclick = () => {
      tState.confirmPass = false;
      tState.blankPickTarget = null;
      const placements = tState.pendingPlacements.map((p) => {
        const obj = { tile_id: p.tile_id, row: p.row, col: p.col };
        if (!p.letter && p.assigned_letter) obj.assigned_letter = p.assigned_letter;
        return obj;
      });
      // Keep pendingPlacements on board until the server accepts and advances move_number
      sendLocked(sc.actRow, { action: 'play_tiles', placements });
    };
    actNodes.push(playBtn);

    if (canPlayTiles && legal.can_exchange && !tState.pendingPlacements.length) {
      const swapBtn = document.createElement('button');
      swapBtn.type = 'button';
      swapBtn.className = 'btn subtle';
      swapBtn.textContent = 'Swap';
      swapBtn.onclick = () => {
        tState.confirmPass = false;
        tState.blankPickTarget = null;
        tState.selectedTileId = null;
        tState.swapMode = true;
        tState.swapTileIds.clear();
        rerender();
      };
      actNodes.push(swapBtn);
    }

    if (legal.can_pass) {
      const passBtn = document.createElement('button');
      passBtn.type = 'button';
      passBtn.className = 'btn subtle';
      passBtn.textContent = tState.confirmPass ? 'Confirm Pass' : 'Pass';
      passBtn.setAttribute('aria-pressed', String(tState.confirmPass));
      passBtn.onclick = () => {
        if (!tState.confirmPass) {
          tState.confirmPass = true;
          clearBlankPickerInPlace();
          syncPassButtonInPlace();
          return;
        }
        tState.confirmPass = false;
        tState.blankPickTarget = null;
        tState.pendingPlacements = [];
        sendLocked(sc.actRow, { action: 'pass' });
      };
      passBtnRef = passBtn;
      actNodes.push(passBtn);
    }
  }
  sc.actRow.replaceChildren(...actNodes);

  bindRootClear(root, () => {
    if (tState.swapMode) {
      tState.swapMode = false;
      tState.swapTileIds.clear();
      tState.blankPickTarget = null;
      tState.confirmPass = false;
      rerender();
      return true;
    }
    let cleared = false;
    if (tState.blankPickTarget != null) {
      clearBlankPickerInPlace();
      cleared = true;
    }
    if (tState.confirmPass) {
      tState.confirmPass = false;
      syncPassButtonInPlace();
      cleared = true;
    }
    if (tState.selectedTileId != null) {
      tState.selectedTileId = null;
      syncRackSelectionInPlace();
      cleared = true;
    }
    return cleared;
  });

  // Endgame summary + paper score pad + replay
  const endgameNodes = [];
  if (view.finished) {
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
      endgameNodes.push(adjCard);
    }
    endgameNodes.push(buildTilesPad());
  }
  sc.endgameBox.replaceChildren(...endgameNodes);
  if (view.finished) replayOnTable(sc.endgameBox, view, ctx);
  const hasEndgame = sc.endgameBox.childNodes.length > 0;
  sc.endgameBox.hidden = !hasEndgame;
  sc.endgameBox.style.display = hasEndgame ? 'contents' : 'none';
}
