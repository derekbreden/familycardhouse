import { confirmChoice, openModalDialog, isKeyboardModality } from '../settings.js';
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
  showTableToast,
} from './table.js';
import { mountWhileWeVisit } from './between.js';

const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('');
const BONUS_LABELS = { start: '★', dl: '2L', tl: '3L', dw: '2W', tw: '3W' };
const BONUS_NAMES = {
  start: 'Start',
  dl: 'Double letter',
  tl: 'Triple letter',
  dw: 'Double word',
  tw: 'Triple word',
};

const BAG_ART = '<svg viewBox="0 0 52 56" aria-hidden="true"><path fill="#dab177" d="M16 14 12 4Q17 0 22 4Q28 -1 31 3Q35 1 40 4L36 14Q54 32 49 45C45 55 6 56 3 44Q-1 32 16 14"/><path fill="#fbe1a5" d="M16 15Q-1 41 12 45Q32 53 45 42Q48 32 35 15ZM17 4 20 12H24L23 5M29 4 28 12H31L35 5"/><path d="M15 14Q31 16 37 13M37 13Q45 15 44 23" stroke="#b55632" fill="none" stroke-width="3" stroke-linecap="round"/></svg>';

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
    const prior = element('s', 'tiles-score-prior');
    const total = element('span', 'tiles-score-total');
    const space = element('span', 'tiles-score-space');
    space.append(prior);
    button.append(arrow, space, total);
    entries.set(id, { button, arrow, prior, total, fallback });
    place.append(makePod(id), button);
    row.append(place);
  }
  return { row, entries };
}

function moveTurn(from, to) {
  if (!from || !to || from === to || prefersReducedMotion()) return;
  const x = from.parentElement.offsetLeft - to.parentElement.offsetLeft;
  const y = from.parentElement.offsetTop - to.parentElement.offsetTop;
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
  for (const [id, { button, arrow, prior, total, fallback }] of entries) {
    const turn = active.includes(id);
    const label = seats.find(seat => seat.id === id)?.name || fallback;
    const score = view.scores?.[id] ?? 0;
    const history = perSeat.get(id);
    const before = counting ? history.filter(e => e.written_total != null).at(-2)?.written_total
      : history.at(-2)?.cumulative_score;
    total.textContent = score;
    prior.hidden = before == null || before === score;
    prior.textContent = before ?? '';
    arrow.hidden = !turn;
    const count = view.state.rack_counts?.[id];
    const held = count == null ? '' : `, ${count} ${count === 1 ? 'tile' : 'tiles'}`;
    const action = turn ? (view.state.pending_challenge ? ', reviewing' : ', current turn') : '';
    button.setAttribute('aria-label', `${label}, ${score} ${score === 1 ? 'point' : 'points'}${held}${action}. Open score sheet`);
    button.setAttribute('aria-current', String(turn));
    button.onclick = openScore;
  }
  if (previous.length === 1 && active.length === 1) moveTurn(previous[0], entries.get(active[0])?.button);
}

function tilePositions(layout) {
  const positions = new Map();
  const add = (node, place) => {
    if (node) positions.set(node.dataset.tileId, { node, place, rect: node.getBoundingClientRect() });
  };
  for (const cell of layout.querySelectorAll('.tiles-cell[data-tile-id]')) add(cell, cell);
  layout.querySelectorAll('.tiles-slot').forEach((slot, i) => add(slot.querySelector('[data-tile-id]'), i));
  return positions;
}

// Keep the real controls in their final positions, including during a flight.
function flyTile(layout, flights, id, face, from, to, kind, delay, target) {
  if (!from?.width || !to?.width) return;
  const dx = from.left - to.left + (from.width - to.width) / 2;
  const dy = from.top - to.top + (from.height - to.height) / 2;
  if (Math.hypot(dx, dy) < 1) return;
  const square = target?.classList.contains('tiles-cell') ? element('span', 'tiles-square') : null;
  if (square) {
    const bonus = Object.keys(BONUS_LABELS).find(key => target.classList.contains(key));
    if (bonus) {
      square.classList.add(bonus);
      square.textContent = BONUS_LABELS[bonus];
    }
    const frame = target.closest('.tiles-board-wrap');
    const edge = frame.getBoundingClientRect();
    square.setAttribute('aria-hidden', 'true');
    Object.assign(square.style, {
      position: 'absolute', pointerEvents: 'none', top: `${to.top - edge.top}px`, left: `${to.left - edge.left}px`,
    });
    frame.append(square);
  }
  const airborne = element('span', 'tile-piece tiles-flight');
  airborne.setAttribute('aria-hidden', 'true');
  airborne.inert = true;
  for (const child of face.childNodes) {
    if (child.nodeType === Node.TEXT_NODE || child.classList?.contains('pts')) airborne.append(child.cloneNode(true));
  }
  Object.assign(airborne.style, {
    position: 'fixed', pointerEvents: 'none', zIndex: '99', margin: '0',
    top: `${to.top}px`, left: `${to.left}px`, width: `${to.width}px`, height: `${to.height}px`,
    fontSize: `${to.width * .59}px`,
  });
  layout.append(airborne);
  const fade = !['place', 'lift'].includes(kind);
  const frames = [
    { transform: `translate(${dx}px,${dy}px) scale(${Math.min(from.width, from.height) / to.width})`, opacity: fade ? 0 : 1 },
    { transform: `translate(${dx * .52}px,${dy * .49 - 11}px) rotate(${dx > 0 ? -4 : 4}deg) scale(1.04)`, opacity: 1 },
    { transform: 'none', opacity: 1 },
  ];
  if (kind === 'return') frames.push({ ...frames[2] });
  const animation = airborne.animate(frames, {
    duration: kind === 'draw' ? 680 : kind === 'lift' ? 570 : kind === 'return' ? 615 : 410,
    direction: kind === 'return' ? 'alternate' : kind === 'exchange' ? 'reverse' : 'normal',
    iterations: kind === 'return' ? 2 : 1, delay, fill: 'both', easing: 'cubic-bezier(.3,.08,.18,1)',
  });
  const trace = kind === 'return' && face.animate([{ opacity: 0 }, { opacity: 1 }], {
    delay: delay + 660, duration: 220, fill: 'backwards',
  });
  const conceal = node => {
    if (target) target.style.opacity = '';
    target = node;
    if (target) target.style.opacity = '0';
  };
  const settle = () => {
    animation.oncancel = animation.onfinish = null;
    animation.cancel();
    if (trace) trace.cancel();
    square?.remove();
    airborne.remove();
    conceal(null);
    flights.delete(id);
  };
  conceal(target);
  flights.set(id, { airborne, animation, conceal, settle, kind });
  animation.oncancel = animation.onfinish = settle;
}

function captureTileMotion(root, tState, view, ctx) {
  const st = view.state || {};
  const advanced = st.move_number === tState.motionMove + 1;
  const drop = tState.dropOrigin;
  tState.dropOrigin = null;
  tState.motionMove = st.move_number ?? 0;
  const layout = root.querySelector('.tiles-layout');
  const flights = tState.tileFlights ??= new Map();
  tState.tileEvents?.abort();
  const settle = () => { for (const flight of flights.values()) flight.settle(); };
  if (ctx.newGame || ctx.seek || !layout?.animate || prefersReducedMotion()) {
    settle();
    return;
  }
  const before = tilePositions(layout);
  return (sc, handOff) => {
    if (sc.layout !== layout) return settle();
    const after = tilePositions(layout);
    for (const [id, flight] of flights) {
      if (typeof id !== 'string') {
        if (id?.isConnected && !id.hidden && !advanced) continue;
        flight.settle();
        continue;
      }
      const old = before.get(id);
      const next = after.get(id);
      if (old && next && old.place === next.place && id !== String(drop?.tileId)
        && Math.hypot(old.rect.x - next.rect.x, old.rect.y - next.rect.y) < 1) {
        flight.conceal(next.node);
      } else {
        if (old) old.rect = flight.airborne.getBoundingClientRect();
        flight.settle();
      }
    }
    const actor = st.pending_challenge?.played_by ?? st.last_challenge_lookup?.played_by;
    const chair = sc.scores.entries.get(actor)?.button.getBoundingClientRect();
    const bag = sc.bag.getBoundingClientRect();
    const edge = sc.boardWindow.getBoundingClientRect();
    const visible = r => r.x + r.width / 2 >= edge.left && r.x + r.width / 2 <= edge.right
      && r.y + r.height / 2 >= edge.top && r.y + r.height / 2 <= edge.bottom;
    let count = 0;
    for (const [id, next] of after) {
      const old = before.get(id);
      const dragged = String(drop?.tileId) === id;
      const rack = typeof next.place === 'number';
      const rackMoved = rack && old && Math.abs(old.rect.left - next.rect.left) > 1;
      if (!dragged && old?.place === next.place && !rackMoved) continue;
      if (!rack && !visible(next.rect)) continue;
      if (!old && !advanced) continue;
      const lifting = !dragged && rack && old?.place === old?.node;
      const kind = !old ? (rack ? 'draw' : 'play') : lifting ? 'lift' : 'place';
      const source = dragged ? drop.rect : old?.rect ?? (rack ? bag : chair);
      const delay = kind === 'draw' ? 240 + 50 * count++ : kind === 'lift' ? 65 * count++ : kind === 'play' ? 50 * count++ : 0;
      flyTile(layout, flights, id, next.node, source, next.rect, kind, delay, next.node);
    }
    for (const [id, old] of before) {
      if (typeof old.place === 'number' && !after.has(id)) {
        flyTile(layout, flights, id, old.node, bag, old.rect, 'exchange', 0);
      }
    }
    // An automatic rejection never puts the other player's private IDs on the wire.
    const rejected = actor === (view.seat || ctx.mySeatId) ? [] : st.returned_tiles || [];
    rejected.forEach(({ row, col }, i) => {
      const { btn, mark } = sc.cells[row * 15 + col];
      const wasPlayed = [...before.values()].some(old => old.place === btn);
      if (!mark || mark.hidden || (!advanced && !wasPlayed)) return;
      const rect = btn.getBoundingClientRect();
      if (visible(rect)) flyTile(layout, flights, mark, mark, chair, rect, wasPlayed ? 'exchange' : 'return', i * 50);
    });
    if (!flights.size) return;
    const events = tState.tileEvents = new AbortController();
    const options = { signal: events.signal };
    // A refresh of the same move can arrive while the last few letters are in the air.
    const landing = [...flights].some(([id, flight]) => flight.kind === 'play' || typeof id !== 'string');
    const waiting = landing || advanced || [...flights.values()].some(flight => flight.kind === 'draw');
    layout.classList.toggle('is-landing', landing);
    const { scrollLeft, scrollTop } = sc.boardWindow;
    sc.boardWindow.addEventListener('scroll', () => {
      if (scrollLeft !== sc.boardWindow.scrollLeft || scrollTop !== sc.boardWindow.scrollTop) settle();
    }, options);
    window.addEventListener('resize', settle, options);
    window.addEventListener('scroll', settle, options);
    window.matchMedia('(prefers-reduced-motion: reduce)').addEventListener('change', settle, options);
    if (waiting) layout.addEventListener('keydown', settle, { ...options, capture: true });
    layout.addEventListener('pointerdown', event => {
      if (waiting) return settle();
      const touched = event.target.closest('[data-tile-id]')?.dataset.tileId;
      for (const [id, flight] of flights) if (id === touched || typeof id !== 'string') flight.settle();
    }, { ...options, capture: true });
    Promise.allSettled([...flights.values()].map(flight => flight.animation.finished)).then(() => {
      if (events.signal.aborted) return;
      events.abort();
      if (waiting && layout.isConnected) handOff();
    });
    return waiting;
  };
}

// A draft can slide to a matching crossing without consulting the dictionary.
function readTilesDraft(board, placements) {
  const moves = new Map();
  const draft = { text: '', moves };
  if (!placements.length) return draft;
  const fixed = (r, c) => board[r]?.[c]?.tile;
  const held = (r, c) => placements.find(p => p.row === r && p.col === c);
  const at = (r, c) => fixed(r, c) || held(r, c);
  const letter = t => t.assigned_letter || t.letter;
  for (const [dr, dc] of [[0,1], [1,0]]) {
    let { row, col } = placements[0];
    while (at(row - dr, col - dc)) { row -= dr; col -= dc; }
    const run = [];
    while (at(row, col)) {
      run.push({ row, col, tile: at(row, col), anchor: Boolean(fixed(row, col)) });
      row += dr;
      col += dc;
    }
    if (run.length < 2 || run.filter(t => !t.anchor).length !== placements.length) continue;
    const text = run.map(t => letter(t.tile)).join('');
    if (text.length > draft.text.length) draft.text = text;
    const anchors = run.filter(t => t.anchor);
    if (anchors.length !== 1) continue;
    const anchor = anchors[0];
    // Use another occurrence in that same word, preserving all the player's offsets.
    for (const direction of [-1, 1]) {
      for (let step = direction; ; step += direction) {
        const y = step * dc, x = step * dr;
        const r = anchor.row + y, c = anchor.col + x;
        const next = fixed(r, c);
        if (!next) break;
        if (letter(next) !== letter(anchor.tile)) continue;
        const moved = placements.map(t => ({ ...t, row: t.row + y, col: t.col + x }));
        if (moved.some(t => !board[t.row]?.[t.col] || fixed(t.row, t.col))) continue;
        if (fixed(run[0].row + y - dr, run[0].col + x - dc) || fixed(row + y, col + x)) continue;
        moves.set(r * 15 + c, { text, letter: letter(next), placements: moved });
      }
    }
  }
  return draft;
}

function enableTilesDrag(sc) {
  const { layout, boardWindow } = sc;
  let drag;
  function stop() {
    if (!drag) return;
    drag.face?.remove();
    drag.target?.classList.remove('drop-here');
    drag.source.classList.remove('is-dragging');
    if (drag.timer) clearInterval(drag.timer);
    drag = null;
  }
  function aim() {
    const under = document.elementFromPoint(drag.x, drag.y);
    const cell = under?.closest('.tiles-cell:not(.has-tile), .tiles-slot');
    if (cell === drag.target) return;
    drag.target?.classList.remove('drop-here');
    drag.target = cell && layout.contains(cell) ? cell : null;
    drag.target?.classList.add('drop-here');
  }
  function pan() {
    if (!drag || !drag.target?.matches('.tiles-cell') || sc.full) return;
    const rect = boardWindow.getBoundingClientRect();
    const edge = Math.min(16, sc.cellSize * .42);
    const dx = drag.x < rect.left + edge ? -1 : drag.x > rect.right - edge ? 1 : 0;
    const dy = drag.y < rect.top + edge ? -1 : drag.y > rect.bottom - edge ? 1 : 0;
    if (dx || dy) {
      boardWindow.scrollBy(dx * sc.cellSize, dy * sc.cellSize);
      aim();
    }
  }
  layout.addEventListener('pointerdown', event => {
    const source = event.target.closest('.tile-piece.is-playable, .pending-tile');
    if (!source || !event.isPrimary || event.button !== 0 || sc.latest.swapping) return;
    stop();
    drag = { source, id: event.pointerId, startX: event.clientX, startY: event.clientY };
    source.setPointerCapture(event.pointerId);
  });
  layout.addEventListener('pointermove', event => {
    if (!drag || drag.id !== event.pointerId) return;
    drag.x = event.clientX;
    drag.y = event.clientY;
    if (!drag.face) {
      if (Math.hypot(drag.x - drag.startX, drag.y - drag.startY) < 6) return;
      layout.setPointerCapture(event.pointerId);
      const face = element('span', 'tile-piece tiles-drag');
      face.setAttribute('aria-hidden', 'true');
      face.innerHTML = drag.source.innerHTML;
      face.querySelector('.tiles-mod-pip')?.remove();
      drag.source.classList.add('is-dragging');
      drag.face = face;
      layout.append(face);
      drag.timer = setInterval(pan, 180);
    }
    drag.face.style.left = drag.x + 'px';
    drag.face.style.top = drag.y + 'px';
    aim();
  });
  layout.addEventListener('pointerup', event => {
    if (!drag || drag.id !== event.pointerId) return;
    const { source, target, face } = drag;
    const rect = face?.getBoundingClientRect();
    stop();
    if (rect && target) sc.latest.drop(Number(source.dataset.tileId), target, rect);
  });
  layout.addEventListener('pointercancel', stop);
  layout.addEventListener('lostpointercapture', event => {
    if (event.target === layout || !drag?.face) stop();
  });
  return stop;
}

function installTilesBoard(root, sc) {
  const { layout, boardWindow, boardEl, zoomBtn, scores } = sc;
  const header = root.closest('.app-shell')?.querySelector('.topbar');
  const title = element('div', 'tiles-title');
  title.setAttribute('aria-hidden', 'true');
  const mark = element('img');
  mark.src = document.querySelector('link[rel="icon"]')?.href || '/icon.svg';
  mark.alt = '';
  title.append(mark, element('span', '', 'Family Card House'), element('strong', '', 'Tiles'));
  if (header) {
    header.prepend(title);
    header.insertBefore(zoomBtn, header.querySelector('.topbar-left'));
  } else layout.prepend(zoomBtn);

  let lastSize = '', lastMove = '', lastFull, centerX = 7.5, centerY = 6;
  function positionBoard() {
    if (!layout.isConnected || !root.clientWidth) return;
    const height = document.documentElement.clientHeight;
    const landscape = height <= 525 && window.innerWidth > height;
    const phone = window.innerWidth <= 640;
    const seatCount = Math.max(1, scores.entries.size);
    // A vertical scrollbar must not change the board size and thereby remove itself.
    const gutter = Math.max(0, window.innerWidth - document.documentElement.clientWidth);
    const width = root.clientWidth + Math.min(gutter, 16);
    const winged = !landscape && width >= 920 && height >= 540;
    layout.classList.toggle('is-winged', winged);
    scores.row.dataset.seats = String(seatCount);
    const full = sc.full;
    const pad = landscape ? 6 : phone ? 9 : 12;
    const cols = landscape ? 13 : phone ? 9 : 11;

    let space, available, camW, camH, seatsReserve = 0;
    if (winged) {
      const wingRows = Math.max(1, Math.ceil(seatCount / 2));
      const minWing = 196;
      space = Math.min(620, Math.max(360, width - minWing * 2 - 44));
      available = Math.max(220, height - 136);
      const preliminaryUnit = Math.min((space - 2 * pad) / cols, available / 10);
      const preliminarySpan = preliminaryUnit * cols + 2 * pad;
      const availWingW = Math.floor((width - preliminarySpan - 44) / 2);
      const availWingH = Math.floor((height - 74 - (wingRows - 1) * 22) / wingRows) - 42;
      camW = Math.max(164, Math.min(296, availWingW, Math.floor(availWingH * (4 / 3))));
      camH = Math.round(camW * 0.75);
    } else if (landscape) {
      const sideW = Math.min(348, width * 0.46);
      space = Math.min(610, width - sideW - 12);
      const gridCols = Math.min(2, seatCount);
      const gridRows = Math.ceil(seatCount / gridCols);
      camW = Math.max(92, Math.min(144, Math.floor((sideW - 10) / gridCols)));
      camH = Math.max(58, Math.min(Math.round(camW * 0.68), Math.floor((height - 90 - gridRows * 30) / gridRows)));
      available = Math.max(155, height - 88);
    } else {
      space = Math.min(610, width - (phone ? 12 : 24));
      const gridCols = Math.min(2, seatCount);
      const gridRows = Math.ceil(seatCount / gridCols);
      const gapX = phone ? 10 : 16;
      const scoreStripH = phone ? 28 : 34;
      const baseReserve = (phone ? 58 : 56) + (phone ? 78 : 80) + (phone ? 26 : 18);
      const maxBoardUnit = (space - 2 * pad) / cols;
      const boardHAtFull = maxBoardUnit * 10 + 2 * pad;
      const slackForCams = height - baseReserve - boardHAtFull - gridRows * scoreStripH - (gridRows - 1) * 8 - 10;
      const gridSpan = Math.min(space, width - (phone ? 12 : 24));
      camW = Math.max(118, Math.min(296, Math.floor((gridSpan - gapX * (gridCols - 1)) / gridCols)));
      const minCamH = phone ? (gridRows > 1 ? 82 : 96) : 112;
      const maxCamH = Math.round(camW * (phone && gridRows > 1 ? 0.66 : 0.75));
      camH = Math.max(minCamH, Math.min(maxCamH, Math.floor(slackForCams / gridRows)));
      seatsReserve = gridRows * (camH + scoreStripH) + (gridRows - 1) * 8 + 10;
      available = Math.max(155, height - baseReserve - seatsReserve);
    }

    const unit = Math.min((space - 2 * pad) / cols, available / 10);
    const span = unit * cols + 2 * pad;
    const cell = full ? unit * Math.min(cols, 10) / 15 : unit;
    const rack = Math.min(span - (space < 350 ? 43 : 54), landscape ? 250 : 410);
    const size = [width, height, seatCount, winged, full, camW, camH].join('/');
    const changed = size !== lastSize;
    const old = sc.cellSize;
    if (old && !lastFull && changed) {
      centerX = (boardWindow.scrollLeft + boardWindow.clientWidth / 2) / old;
      centerY = (boardWindow.scrollTop + boardWindow.clientHeight / 2) / old;
    }
    if (changed) {
      const sizes = {
        cell,
        span,
        pad,
        rack,
        cols: cell * (full ? 15 : cols),
        rows: cell * (full ? 15 : 10),
        'cam-w': camW,
        'cam-h': camH,
      };
      for (const [key, value] of Object.entries(sizes)) layout.style.setProperty('--tiles-' + key, value + 'px');
      sc.cellSize = cell;
      lastSize = size;
    }
    if (!full && (changed || sc.move !== lastMove || sc.revealDraft)) {
      if (changed) {
        boardWindow.scrollLeft = (centerX - cols / 2) * cell;
        boardWindow.scrollTop = (centerY - 5) * cell;
      }
      const focus = boardEl.querySelectorAll(boardEl.querySelector('.pending-tile') ? '.pending-tile' : '.is-last-move, :has(> .tiles-returned)');
      // Only shift the view when the newly played letters would be out of sight.
      if (focus.length) {
        const xs = [], ys = [];
        for (const tile of focus) { xs.push(tile.offsetLeft); ys.push(tile.offsetTop); }
        const keepInView = (offset, points, count) => {
          const min = Math.min(...points), max = Math.max(...points) + cell;
          return min < offset - 1 || max > offset + count * cell + 1
            ? Math.round(((min + max) / cell - count) / 2) * cell : offset;
        };
        boardWindow.scrollLeft = keepInView(boardWindow.scrollLeft, xs, cols);
        boardWindow.scrollTop = keepInView(boardWindow.scrollTop, ys, 10);
      }
    }
    sc.revealDraft = false;
    lastMove = sc.move;
    lastFull = full;
  }
  sc.positionBoard = positionBoard;
  const stopDrag = enableTilesDrag(sc);
  const resize = new ResizeObserver(positionBoard);
  resize.observe(root);
  window.addEventListener('resize', positionBoard);
  const cleanup = new MutationObserver(() => {
    if (root.contains(layout)) return;
    stopDrag();
    resize.disconnect();
    cleanup.disconnect();
    window.removeEventListener('resize', positionBoard);
    sc.cleanupBlankPicker?.();
    title.remove();
    zoomBtn.remove();
  });
  cleanup.observe(root, { childList: true });
  // Prevent pointer clicks on inert/disabled board cells or board background from focusing boardWindow.
  boardWindow.addEventListener('mousedown', (event) => {
    if (event.target === boardWindow || event.target?.closest?.('.tiles-cell:disabled')) {
      event.preventDefault();
    }
  });
  boardWindow.addEventListener('focus', () => {
    if (!isKeyboardModality()) boardWindow.blur();
  });
  // The viewport can be dragged with a mouse; touch and trackpads scroll it natively.
  let origin;
  boardWindow.addEventListener('pointerdown', event => {
    if (sc.full || event.pointerType !== 'mouse' || event.button !== 0 || event.target.closest('.pending-tile')) return;
    origin = { x:event.clientX, y:event.clientY, left:boardWindow.scrollLeft, top:boardWindow.scrollTop };
  });
  boardWindow.addEventListener('pointermove', event => {
    if (!origin || !event.buttons) return;
    const dx = event.clientX - origin.x, dy = event.clientY - origin.y;
    if (!origin.panning && Math.hypot(dx, dy) < 6) return;
    origin.panning = true;
    boardWindow.setPointerCapture(event.pointerId);
    boardWindow.scrollLeft = origin.left - dx;
    boardWindow.scrollTop = origin.top - dy;
  });
  for (const event of ['pointerup','pointercancel','lostpointercapture']) {
    boardWindow.addEventListener(event, () => {
      origin = null;
      if (!isKeyboardModality() && document.activeElement === boardWindow) boardWindow.blur();
    });
  }
}

function tilesStateFor(root) {
  return getRootState(root, () => ({
    rackOrderIds: [],
    selectedTileId: null,
    pendingPlacements: [],
    blankPickTarget: null,
    blankPickerDialog: null,
    blankPickerRerender: null,
    zoomed: false,
    swapMode: false,
    swapTileIds: new Set(),
    lastBoardKey: '',
    visitCtrl: null,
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
      const id = placed?.tile_id ?? placed?.id;
      if (id != null) out += `${r},${c}:${id};`;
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
  const onlineSet = new Set(onlineSeatIds || seats.map((s) => s.id));
  const orderedIds = st.seats || seats.map((s) => s.id);
  const tState = tilesStateFor(root);
  const animateTiles = captureTileMotion(root, tState, view, ctx);

  // Key draft resets on move_number + board_hash (NOT view.phase) so resolving a prior pending_challenge preserves staged tiles!
  const boardKey = `${me}:${st.move_number || 0}:${boardSignature(board)}`;
  if (ctx.newGame) {
    tState.rackOrderIds = [];
    tState.zoomed = false;
    tState.visitCtrl?.destroy();
    tState.visitCtrl = null;
  }
  if (ctx.newGame || boardKey !== tState.lastBoardKey) {
    tState.lastBoardKey = boardKey;
    tState.pendingPlacements = [];
    tState.selectedTileId = null;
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

  // A replacement goes into the hole left by the letter that was played.
  const fresh = rack.map(t => t.id).filter(id => !tState.rackOrderIds.includes(id));
  tState.rackOrderIds = Array.from({ length: 7 }, (_, i) => {
    const id = tState.rackOrderIds[i];
    return rackIds.has(id) ? id : fresh.shift() ?? null;
  });
  const draft = readTilesDraft(board, tState.pendingPlacements);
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

  if (ctx.setTableMenuContent) {
    const menuNodes = [];
    if (!view.finished && visibleRack.length > 1) {
      const shuffleItem = document.createElement('button');
      shuffleItem.type = 'button';
      shuffleItem.dataset.menuIcon = 'shuffle';
      shuffleItem.textContent = 'Shuffle rack';
      shuffleItem.onclick = () => {
        if (visibleRack.length <= 1 || view.finished) return;
        tState.blankPickTarget = null;
        for (let i = tState.rackOrderIds.length - 1; i > 0; i--) {
          const j = Math.floor(Math.random() * (i + 1));
          [tState.rackOrderIds[i], tState.rackOrderIds[j]] = [tState.rackOrderIds[j], tState.rackOrderIds[i]];
        }
        ctx.closeTableMenu?.();
        rerender();
      };
      menuNodes.push(shuffleItem);
    }
    if (!view.finished && canPlayTiles && legal.can_exchange && !tState.pendingPlacements.length && !tState.swapMode) {
      const swapItem = document.createElement('button');
      swapItem.type = 'button';
      swapItem.dataset.menuIcon = 'swap';
      swapItem.dataset.menuDetail = 'Uses your turn';
      swapItem.textContent = 'Swap tiles';
      swapItem.onclick = () => {
        tState.blankPickTarget = null;
        tState.selectedTileId = null;
        tState.swapMode = true;
        tState.swapTileIds.clear();
        ctx.closeTableMenu?.();
        showTableToast(root, 'Tap tiles to swap', { key: `tiles:swap:${Date.now()}`, detail: 'Swapping uses your turn', duration: 4000 });
        rerender();
      };
      menuNodes.push(swapItem);
    }
    if (!view.finished && legal.can_pass) {
      const passItem = document.createElement('button');
      passItem.type = 'button';
      passItem.dataset.menuIcon = 'pass';
      passItem.dataset.menuDetail = 'Skip this turn';
      passItem.textContent = 'Pass turn';
      passItem.onclick = async () => {
        if (!await confirmChoice({
          title: 'Pass this turn?',
          message: 'Skip your turn and leave your tiles on the rack.',
          action: 'Pass turn',
          cancel: 'Keep playing',
        })) return;
        tState.blankPickTarget = null;
        tState.pendingPlacements = [];
        ctx.closeTableMenu?.();
        sendAction({ action: 'pass' });
      };
      menuNodes.push(passItem);
    }
    if (legal.can_lookup_word) {
      menuNodes.push(buildDictionaryLookup());
    }
    if (menuNodes.length) {
      ctx.setTableMenuContent('Check a word', menuNodes);
    }
  }

  // Keep the viewport and camera elements attached through every update.
  const rosterKey = JSON.stringify([me, orderedIds]);
  const sc = mountTableScaffold(root, 'tiles', ({ seatPod }) => {
    const layout = document.createElement('div');
    layout.className = 'tiles-layout';

    const boardWrap = document.createElement('div');
    boardWrap.className = 'tiles-board-wrap';

    const boardWindow = element('div', 'tiles-board-window');
    boardWindow.tabIndex = 0;
    boardWindow.setAttribute('role', 'region');
    boardWindow.setAttribute('aria-label', 'Tile board');
    const zoomBtn = element('button', 'tiles-zoom-btn');
    zoomBtn.type = 'button';
    const bag = element('span', 'tiles-bag');
    bag.setAttribute('role', 'img');
    bag.innerHTML = BAG_ART;
    const bagLabel = element('span', 'tiles-bag-count');
    bag.append(bagLabel);
    const scores = makeScoreRow(orderedIds, me, (id) => seatPod({ id }, { isSelf: id === me }));
    const tabletop = element('div', 'tiles-tabletop');
    const top = element('div', 'tiles-top');
    top.append(scores.row);
    tabletop.append(top, boardWrap);

    const boardEl = document.createElement('div');
    boardEl.className = 'tiles-board';
    const cells = [];
    const shell = {
      nodes: [layout],
      anchor: layout,
      layout,
      boardWrap,
      boardWindow,
      bag,
      scores,
      bagLabel,
      zoomBtn,
      boardEl,
      cells,
      statusBox: null,
      rackRow: null,
      actRow: null,
      endgameBox: null,
      visitSlot: null,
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
    boardWindow.append(boardEl);
    boardWrap.append(boardWindow);
    layout.append(tabletop);

    // Status, rack and endgame
    const sidebar = document.createElement('div');
    sidebar.className = 'tiles-sidebar';

    const statusBox = element('div', 'tiles-status');
    statusBox.style.display = 'none';
    statusBox.hidden = true;
    sidebar.append(statusBox);

    const rackArea = document.createElement('div');
    rackArea.className = 'tiles-rack-area';
    const rackRow = document.createElement('div');
    rackRow.className = 'tiles-rack-row';
    const actRow = document.createElement('div');
    actRow.className = 'fch-row tiles-rack-actions';
    rackRow.append(bag);
    rackArea.append(rackRow);
    tabletop.append(rackArea);
    sidebar.append(actRow);

    const endgameBox = document.createElement('div');
    endgameBox.style.display = 'none';
    endgameBox.hidden = true;
    sidebar.append(endgameBox);

    const visitSlot = element('div', 'tiles-visit-slot');
    visitSlot.hidden = true;
    sidebar.append(visitSlot);

    layout.append(sidebar);

    shell.statusBox = statusBox;
    shell.rackRow = rackRow;
    shell.actRow = actRow;
    shell.endgameBox = endgameBox;
    shell.visitSlot = visitSlot;
    return shell;
  }, { key: rosterKey, reset: Boolean(ctx.newGame) });

  if (!sc.positionBoard) installTilesBoard(root, sc);
  if (sc.rackLock && sc.rackLock.version !== view.version) {
    sc.rackLock.unlock();
    sc.rackLock = null;
  }
  const showBag = () => {
    const n = st.bag_count ?? 0;
    sc.bag.setAttribute('aria-label', `${n} ${n === 1 ? 'tile' : 'tiles'} in bag`);
    sc.bagLabel.textContent = n;
  };
  const postStatusToast = () => {
    if (view.finished) return;
    if (dictCheck?.word) {
      const who = dictCheck.requested_by === me ? 'You' : cleanSeatLabel(seats, dictCheck.requested_by, me);
      const word = String(dictCheck.word).toUpperCase();
      showTableToast(root, `${who} checked ${word}`, {
        key: `tiles:dict:${dictCheck.requested_by}:${word}:${dictCheck.valid}`,
        detail: dictCheck.valid ? 'In the dictionary' : 'Not in the dictionary',
        tone: dictCheck.valid ? 'info' : 'warning',
        duration: 5000,
      });
      return;
    }
    if ((view.phase === 'pending_challenge' || view.phase === 'pending_final_challenge') && st.pending_challenge) {
      const pc = st.pending_challenge;
      const wordStr = (pc.words || []).map((w) => w.word).join(', ');
      const who = pc.played_by === me ? 'You' : cleanSeatLabel(seats, pc.played_by, me);
      showTableToast(root, `${who} played ${wordStr}`, {
        key: `tiles:pending:${pc.move_number}:${wordStr}`,
        detail: pc.would_end_game ? 'Would end the game' : (counting ? '' : `${pc.total_points} pts`),
        duration: 5000,
      });
      return;
    }
    if (st.last_challenge_lookup?.words?.length) {
      const lcl = st.last_challenge_lookup;
      const isValidPlay = lcl.outcome === 'valid_play';
      const who = lcl.played_by === me ? 'You' : cleanSeatLabel(seats, lcl.played_by, me);
      const words = lcl.words.map((w) => w.word).join(' · ');
      const played = lcl.move_number === 1 ? 'opened with' : 'played';
      if (isValidPlay) {
        const pts = counting ? 'Accepted' : `${lcl.total_points} ${lcl.total_points === 1 ? 'pt' : 'pts'}`;
        showTableToast(root, `${who} ${played} ${words}`, {
          key: `tiles:move:${lcl.move_number}:${words}`,
          detail: pts,
          duration: 4500,
        });
      } else {
        showTableToast(root, `${words} came back`, {
          key: `tiles:reject:${lcl.move_number}:${words}`,
          detail: `${who} lost the turn`,
          tone: 'warning',
          duration: 5500,
        });
      }
      return;
    }
    if (legal.can_record_score && (st.score_history || []).some((line) => line.written_total == null)) {
      showTableToast(root, 'Tap scores to write total', {
        key: `tiles:write:${st.move_number || 0}`,
        duration: 4500,
      });
      return;
    }
    if ((st.move_number || 0) === 0) {
      showTableToast(root, canPlayTiles ? 'Start on the star' : 'First word goes on the star', {
        key: `tiles:opening:${canPlayTiles ? 'me' : 'them'}`,
        duration: 4000,
      });
    }
  };
  const handOff = () => {
    showBag();
    sc.layout.classList.remove('is-landing');
    updateScores(sc.scores, view, seats, perSeat, counting, openScore);
    postStatusToast();
  };
  if (!animateTiles) handOff();

  // Update latest click handlers for persistent board cells and zoom control
  sc.latest = {
    swapping: tState.swapMode,
    drop(tileId, target, rect) {
      if (!canPlayTiles || !rackIds.has(tileId) || tState.swapMode) return;
      const staged = tState.pendingPlacements.find(p => p.tile_id === tileId);
      const slot = [...sc.rackRow.querySelectorAll('.tiles-slot')].indexOf(target);
      tState.blankPickTarget = null;
      tState.dropOrigin = { tileId, rect };
      if (slot >= 0) {
        const order = tState.rackOrderIds;
        const old = order.indexOf(tileId);
        if (staged) tState.pendingPlacements = tState.pendingPlacements.filter(p => p !== staged);
        if (!pendingIds.has(order[slot])) [order[old], order[slot]] = [order[slot], order[old]];
        tState.selectedTileId = null;
        rerender();
        return;
      }
      const index = sc.cells.findIndex(entry => entry.btn === target);
      if (index < 0) return;
      const row = Math.floor(index / 15), col = index % 15;
      if (staged) {
        Object.assign(staged, { row, col });
        tState.selectedTileId = null;
        rerender();
      } else {
        tState.selectedTileId = tileId;
        sc.latest.onCellClick(row, col);
      }
    },
    toggleZoom() {
      tState.zoomed = !tState.zoomed;
      rerender();
    },
    onCellClick(r, c) {
      const crossing = draft.moves.get(r * 15 + c);
      if (canPlayTiles && crossing && tState.selectedTileId == null) {
        tState.pendingPlacements = crossing.placements;
        sc.revealDraft = true;
        rerender();
        return;
      }
      const cellData = board[r]?.[c];
      const placed = cellData?.tile !== undefined ? cellData.tile : cellData;
      if (placed) return;
      const pend = tState.pendingPlacements.find((p) => p.row === r && p.col === c);
      if (pend) {
        tState.blankPickTarget = null;
        tState.selectedTileId = pend.tile_id;
        tState.pendingPlacements = tState.pendingPlacements.filter((p) => !(p.row === r && p.col === c));
        rerender();
        return;
      }
      if (!canPlayTiles || tState.swapMode || tState.selectedTileId == null) return;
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

  const zoomLabel = tState.zoomed ? 'Look closer' : 'Show the whole board';
  sc.zoomBtn.setAttribute('aria-label', zoomLabel);
  sc.zoomBtn.title = zoomLabel;
  sc.zoomBtn.innerHTML = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${tState.zoomed
    ? 'M4 9h5V4m6 0v5h5M4 15h5v5m6 0v-5h5' : 'M9 4H4v5m11-5h5v5M4 15v5h5m6 0h5v-5'}"/></svg>`;
  sc.full = tState.zoomed;
  sc.move = st.move_number;
  sc.layout.classList.toggle('is-full', sc.full);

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
    for (const [i, entry] of sc.cells.entries()) {
      const crossing = !holdingTile && canPlayTiles && draft.moves.get(i);
      const target = holdingTile && !entry.hasPlaced && !entry.hasPending;
      entry.btn.disabled = !(entry.hasPending || target || crossing);
      entry.btn.classList.toggle('is-target', target);
      entry.btn.classList.toggle('tiles-crossing', Boolean(crossing));
      if (entry.hasPlaced) {
        entry.btn.setAttribute('aria-label', crossing ? `Move ${crossing.text} to ${entry.label}` : entry.label);
      }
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
      const tileId = placed?.tile_id ?? placed?.id ?? pend?.tile_id;
      if (tileId != null && cell.dataset.tileId !== String(tileId)) cell.dataset.tileId = tileId;
      if (tileId == null && cell.dataset.tileId != null) delete cell.dataset.tileId;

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
        if (bonusKey) cls += ' ' + bonusKey;
        if (placed || pend) cls += ' has-tile';
        if (pend) cls += ' pending-tile';
        if (isLastMove) cls += ' is-last-move';

        if (placed) {
          const isBlank = Boolean(placed.is_blank || (!placed.letter && !placed.tile?.letter));
          if (isBlank) cls += ' blank-tile';
          const ch = (placed.assigned_letter || placed.letter || placed.tile?.letter || '').toUpperCase();
          const pts = placed.points ?? placed.tile?.points ?? 0;
          const modPip = isLastMove && bonusLabel && bonusKey !== 'start' ? `<span class="tiles-mod-pip ${bonusKey}">${bonusLabel}</span>` : '';
          cell.className = cls;
          cell.title = '';
          cell.innerHTML = `${modPip}${escapeHtml(ch)}${!isBlank && pts > 0 ? `<span class="pts">${pts}</span>` : ''}`;
          entry.label = `Row ${r + 1}, Column ${c + 1}, ${ch}${isBlank ? ' (blank)' : ` (${pts} ${pts === 1 ? 'point' : 'points'})`}`;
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
    const seat = seats.find(s => s.id === sid);
    sc.patchSeat(sid, {
      name: seat?.name || sc.scores.entries.get(sid).fallback,
      isSelf: sid === me,
      isOnline: onlineSet.has(sid),
      mediaState: video?.getSeatMediaState?.(sid) ?? null,
    });
  }

  // Active-choice overlays only (status prose moved to unobtrusive toasts; Shuffle/Swap/Pass live in Menu)
  const statusNodes = [];
  const inChallenge = (view.phase === 'pending_challenge' || view.phase === 'pending_final_challenge') && st.pending_challenge;
  if (inChallenge && (legal.can_challenge || legal.can_accept)) {
    const pc = st.pending_challenge;
    const cPanel = document.createElement('div');
    cPanel.className = 'fch-panel tiles-challenge-card';
    const wordStr = (pc.words || []).map((w) => w.word).join(', ');
    const row = document.createElement('div');
    row.className = 'fch-row';
    if (legal.can_challenge) {
      const ch = document.createElement('button');
      ch.type = 'button';
      ch.className = 'btn';
      ch.textContent = wordStr ? `Challenge ${wordStr}` : 'Challenge';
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
    statusNodes.push(cPanel);
  } else if (draft.moves.size === 1) {
    const [[index, move]] = draft.moves;
    const alternate = element('button', 'tiles-alternate', `Use the other ${move.letter}`);
    alternate.type = 'button';
    alternate.onclick = () => {
      tState.selectedTileId = null;
      sc.latest.onCellClick(Math.floor(index / 15), index % 15);
    };
    statusNodes.push(alternate);
  }

  // Blank letter picker modal mounted directly on document.body (outside fixed .tiles-sidebar)
  // and tracked on tState so peer re-renders never tear down or re-call showModal().
  const clearBlankPickerInPlace = () => {
    const hadTarget = Boolean(tState.blankPickTarget);
    const dlg = tState.blankPickerDialog;
    tState.blankPickTarget = null;
    tState.blankPickerDialog = null;
    if (dlg) {
      if (dlg.open) dlg.close();
      dlg.remove();
      return true;
    }
    return hadTarget;
  };
  sc.cleanupBlankPicker = () => {
    const dlg = tState.blankPickerDialog;
    tState.blankPickerDialog = null;
    if (dlg) {
      if (dlg.open) dlg.close();
      dlg.remove();
    }
  };
  tState.blankPickerRerender = rerender;

  sc.statusBox.replaceChildren(...statusNodes);
  sc.statusBox.hidden = statusNodes.length === 0;
  sc.statusBox.style.display = statusNodes.length ? 'flex' : 'none';

  if (tState.blankPickTarget) {
    if (!tState.blankPickerDialog?.isConnected || !tState.blankPickerDialog.open) {
      if (tState.blankPickerDialog) {
        if (tState.blankPickerDialog.open) tState.blankPickerDialog.close();
        tState.blankPickerDialog.remove();
        tState.blankPickerDialog = null;
      }
      const bp = element('dialog', 'tiles-blank-picker');
      bp.setAttribute('aria-label', 'Choose the blank letter');
      const bpHead = element('div', 'tiles-blank-head');
      bpHead.innerHTML = '<strong>Choose a letter</strong>';
      const cancelPick = element('button', 'btn subtle tiles-blank-cancel', 'Cancel');
      cancelPick.type = 'button';
      cancelPick.onclick = () => {
        if (bp.open) bp.close();
        else clearBlankPickerInPlace();
      };
      bpHead.append(cancelPick);
      bp.append(bpHead);

      const grid = element('div', 'tiles-blank-grid');
      for (const ch of ALPHABET) {
        const b = element('button', 'btn subtle tiles-blank-letter', ch);
        b.type = 'button';
        b.onclick = () => {
          const target = tState.blankPickTarget;
          if (!target) {
            if (bp.open) bp.close();
            return;
          }
          tState.pendingPlacements.push({
            tile_id: target.tile.id,
            letter: null,
            points: 0,
            row: target.row,
            col: target.col,
            assigned_letter: ch,
          });
          tState.blankPickTarget = null;
          tState.selectedTileId = null;
          if (tState.blankPickerDialog === bp) tState.blankPickerDialog = null;
          if (bp.open) bp.close();
          bp.remove();
          tState.blankPickerRerender?.();
        };
        grid.append(b);
      }
      bp.append(grid);
      document.body.append(bp);
      tState.blankPickerDialog = bp;
      openModalDialog(bp, {
        dismissible: true,
        initialFocus: cancelPick,
        onClose: () => {
          if (tState.blankPickerDialog === bp) tState.blankPickerDialog = null;
          tState.blankPickTarget = null;
          bp.remove();
        },
      });
    }
  } else if (tState.blankPickerDialog) {
    const stale = tState.blankPickerDialog;
    tState.blankPickerDialog = null;
    if (stale.open) stale.close();
    stale.remove();
  }

  // Single-row sculpted walnut rack resting directly on bare green baize
  const rackEl = document.createElement('div');
  rackEl.className = 'tile-rack' + (canPlayTiles ? ' is-active-rack' : ' is-waiting');
  let swapConfirmBtnRef = null;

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
  };

  for (let slot = 0; slot < 7; slot++) {
    const well = element('div', 'tiles-slot');
    rackEl.append(well);
    const tile = byId.get(tState.rackOrderIds[slot]);
    if (!tile || pendingIds.has(tile.id)) continue;
    const isSelected = canPlayTiles && (tState.swapMode ? tState.swapTileIds.has(tile.id) : tState.selectedTileId === tile.id);
    const piece = document.createElement('button');
    piece.type = 'button';
    piece.dataset.tileId = String(tile.id);
    piece.className = 'tile-piece' + (canPlayTiles ? ' is-playable' : '') + (isSelected ? ' selected' : '');
    piece.disabled = !canPlayTiles;
    if (tile.letter) {
      piece.setAttribute('aria-label', `${tile.letter}, ${tile.points} ${tile.points === 1 ? 'point' : 'points'}`);
      piece.innerHTML = `${escapeHtml(tile.letter.toUpperCase())}<span class="pts">${tile.points}</span>`;
    } else {
      piece.setAttribute('aria-label', 'Blank tile (0 points)');
    }
    piece.setAttribute('aria-pressed', String(isSelected));
    if (canPlayTiles) {
      piece.onclick = () => {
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
    well.append(piece);
  }

  sc.rackRow.replaceChildren(rackEl, sc.bag);
  const actNodes = [];
  if (tState.pendingPlacements.length) {
    const recallBtn = document.createElement('button');
    recallBtn.type = 'button';
    recallBtn.className = 'btn subtle tiles-recall-btn';
    recallBtn.textContent = 'Recall';
    recallBtn.onclick = () => {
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
  } else if (tState.pendingPlacements.length) {
    const playBtn = document.createElement('button');
    playBtn.type = 'button';
    playBtn.className = 'btn primary';
    playBtn.disabled = !canPlayTiles || !tState.pendingPlacements.length;
    playBtn.textContent = draft.text ? `Play ${draft.text}` : 'Play word';
    playBtn.onclick = () => {
      tState.blankPickTarget = null;
      const placements = tState.pendingPlacements.map((p) => {
        const obj = { tile_id: p.tile_id, row: p.row, col: p.col };
        if (!p.letter && p.assigned_letter) obj.assigned_letter = p.assigned_letter;
        return obj;
      });
      // Keep pendingPlacements on board until the server accepts and advances move_number
      sendLocked(sc.actRow, { action: 'play_tiles', placements });
    };
    if (!playBtn.disabled) actNodes.push(playBtn);
  }
  sc.actRow.replaceChildren(...actNodes);
  sc.actRow.hidden = actNodes.length === 0;

  bindRootClear(root, () => {
    if (tState.swapMode) {
      tState.swapMode = false;
      tState.swapTileIds.clear();
      tState.blankPickTarget = null;
      rerender();
      return true;
    }
    let cleared = false;
    if (tState.blankPickTarget != null) {
      clearBlankPickerInPlace();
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
    const scoredSeats = orderedIds.map((sid) => ({
      sid,
      name: cleanSeatLabel(seats, sid, me),
      score: view.scores?.[sid] ?? 0,
    }));
    if (scoredSeats.length) {
      const topScore = Math.max(...scoredSeats.map((s) => s.score));
      const winners = scoredSeats.filter((s) => s.score === topScore).map((s) => s.name);
      const victory = document.createElement('h2');
      victory.className = 'fch-finish-victory';
      victory.textContent = winners.length > 1 && winners.length === scoredSeats.length
        ? `Match tied · ${topScore}`
        : `${winners.join(' & ')} won · ${topScore}`;
      endgameNodes.push(victory);
    }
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
  if (view.finished) {
    replayOnTable(sc.endgameBox, view, ctx);
    sc.visitSlot.hidden = false;
    if (!tState.visitCtrl || !tState.visitCtrl.el.isConnected || !sc.visitSlot.contains(tState.visitCtrl.el)) {
      tState.visitCtrl?.destroy();
      sc.visitSlot.replaceChildren();
      tState.visitCtrl = mountWhileWeVisit(sc.visitSlot, { compact: true, showToggle: true });
    }
  } else {
    if (tState.visitCtrl) {
      tState.visitCtrl.destroy();
      tState.visitCtrl = null;
    }
    sc.visitSlot.replaceChildren();
    sc.visitSlot.hidden = true;
  }
  const hasEndgameBox = sc.endgameBox.childNodes.length > 0;
  const hasEndgame = hasEndgameBox || !sc.visitSlot.hidden;
  sc.endgameBox.hidden = !hasEndgameBox;
  sc.endgameBox.style.display = hasEndgameBox ? 'contents' : 'none';
  sc.layout.classList.toggle('is-finished', Boolean(view.finished));
  const sidebar = sc.actRow.parentElement;
  if (sidebar) {
    const hasVisibleSidebar = hasEndgame || actNodes.length > 0 || statusNodes.length > 0;
    sidebar.hidden = !hasVisibleSidebar;
  }
  sc.positionBoard();
  if (animateTiles && !animateTiles(sc, handOff)) handOff();
  else if (animateTiles && !sc.layout.classList.contains('is-landing')) showBag();
}
