import { roadBack } from './pitch-deck.js';
import { cleanSeatLabel, escapeHtml, seatName } from './table.js';
import { bindDialogBackdrop, blurPointerFocus } from '../settings.js';
import { applyPlayerNameSizing, playerNameGroupHtml, playerNameHtml } from '../player-name.js';

function splitNameList(value) {
  if (Array.isArray(value)) {
    return value.map((v) => String(v ?? '').trim()).filter(Boolean);
  }
  const raw = String(value ?? '').trim();
  if (!raw) return [];
  const parts = raw.split(/\s(?:·|\/|&)\s/).map((p) => p.trim()).filter(Boolean);
  return parts.length > 1 ? parts : [raw];
}

function renderNameListHtml(value, { stack = true } = {}) {
  const parts = splitNameList(value);
  if (!parts.length) return '';
  if (parts.length === 1) return playerNameHtml(parts[0], escapeHtml);
  if (stack) {
    return `<span class="fch-name-stack">${parts.map((n) => playerNameHtml(n, escapeHtml)).join('')}</span>`;
  }
  return playerNameGroupHtml(parts, escapeHtml, ' · ');
}

const SLASH_SVG = `<svg class="paper-slash-svg" viewBox="0 0 44 24" preserveAspectRatio="none" aria-hidden="true"><path d="M -2 19 Q 22 12 46 6" fill="none" stroke="rgba(78,68,58,0.82)" stroke-width="1.85" stroke-linecap="round"/></svg>`;
const WINNER_LOOP_SVG = `<svg class="paper-winner-svg" viewBox="0 0 64 38" preserveAspectRatio="none" aria-hidden="true"><path d="M 44 4 C 24 1 4 8 4 19 C 4 30 20 36 37 35 C 53 34 61 25 60 16 C 59 7 47 3 34 5" fill="none" stroke="#a42a2c" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>`;

export function replayOnTable(parent, view, ctx) {
  if (!view.finished || !ctx.playAgain || (ctx.video && !ctx.isAdmin)) return;
  // Other solo games have a dedicated replay button below the table.
  if (view.kind !== 'pitch' && !ctx.isAdmin) return;
  const again = document.createElement('button');
  again.type = 'button';
  again.className = 'deal-again';
  if (view.kind === 'tiles') {
    again.classList.add('btn', 'primary');
  } else {
    again.innerHTML = roadBack;
  }
  again.append(ctx.video ? 'Next game' : 'Play again');
  again.onclick = ctx.playAgain;
  parent.append(again);
}

export function renderScoreBar(scores, seats) {
  const bar = document.createElement('div');
  bar.className = 'fch-context-bar';
  for (const [key, val] of Object.entries(scores || {})) {
    const pill = document.createElement('span');
    const nm = seatName(seats, key);
    pill.innerHTML = `${playerNameHtml(nm, escapeHtml)}: ${escapeHtml(val)}`;
    bar.append(pill);
  }
  return bar;
}

/// Peeking-edge pseudo-thumbnail of the unlined family notebook docked flush to the right rim.
export function renderPeekingScoreEdge({
  mode = 'individual', // 'individual' | 'teams' | 'bridge'
  myLabel = 'You',
  myScore = 0,
  myPriorScores = [],
  nextLabel = '',
  nextScore = null,
  nextPriorScores = [],
  weLabel = 'We',
  theyLabel = 'They',
  weScore = 0,
  theyScore = 0,
  wePriorScores = [],
  theyPriorScores = [],
  bridgeDetail = '',
  bridgeDetailRed = false,
  onClick = null,
} = {}) {
  const btn = document.createElement('button');
  btn.type = 'button';
  btn.className = `fch-score-peek mode-${mode}`;
  if (mode === 'bridge' || mode === 'teams') {
    const extra = bridgeDetail ? ` ${bridgeDetail}.` : '';
    btn.setAttribute('aria-label', `Open score sheet. ${weLabel} ${weScore ?? 0}, ${theyLabel} ${theyScore ?? 0}.${extra}`);
  } else {
    btn.setAttribute('aria-label', `Open score sheet. ${myLabel} ${myScore ?? 0}.`);
  }
  if (onClick) btn.onclick = onClick;

  if (mode === 'bridge') {
    const detailHtml = bridgeDetail
      ? `<span class="peek-bridge-detail${bridgeDetailRed ? ' is-red' : ''}">${escapeHtml(bridgeDetail)}</span>`
      : '';
    btn.innerHTML = `
      <span class="peek-bridge-grid">
        <span class="peek-bridge-hdr"><span>WE</span><span>THEY</span></span>
        <span class="peek-bridge-bar"></span>
        <span class="peek-bridge-nums"><strong>${weScore ?? 0}</strong><strong>${theyScore ?? 0}</strong></span>
        ${detailHtml}
      </span>
    `;
    return btn;
  }

  if (mode === 'teams') {
    const renderCol = (lbl, priors, cur) => {
      const pHtml = (priors || []).slice(-2).map(
        (v) => `<span class="peek-num crossed">${v}${SLASH_SVG}</span>`,
      ).join('');
      return `
        <span class="peek-col">
          <span class="peek-hdr">${renderNameListHtml(lbl, { stack: true })}</span>
          ${pHtml}
          <span class="peek-num current">${cur ?? 0}</span>
        </span>
      `;
    };
    btn.innerHTML = `<span class="peek-cols">${renderCol(weLabel, wePriorScores, weScore)}${renderCol(theyLabel, theyPriorScores, theyScore)}</span>`;
    const hdrs = btn.querySelectorAll('.peek-hdr');
    [weLabel, theyLabel].forEach((lbl, idx) => {
      const parts = splitNameList(lbl);
      if (hdrs[idx] && parts.length === 1) applyPlayerNameSizing(hdrs[idx], parts[0]);
    });
    return btn;
  }

  // Individual mode: your full column + adjacent neighbor column header fading cleanly off the right rim.
  const myPriors = (myPriorScores || []).slice(-2);
  const myColHtml = `
    <span class="peek-col is-mine">
      <span class="peek-hdr">${renderNameListHtml(myLabel, { stack: false })}</span>
      ${myPriors.map((v) => `<span class="peek-num crossed">${v}${SLASH_SVG}</span>`).join('')}
      <span class="peek-num current">${myScore ?? 0}</span>
    </span>
  `;
  const bleedColHtml = nextLabel
    ? `
      <span class="peek-col is-bleed" aria-hidden="true">
        <span class="peek-hdr">${renderNameListHtml(nextLabel, { stack: false })}</span>
      </span>
    `
    : '';

  btn.innerHTML = `<span class="peek-cols">${myColHtml}${bleedColHtml}</span>`;
  const mineHdr = btn.querySelector('.peek-col.is-mine .peek-hdr');
  if (mineHdr) applyPlayerNameSizing(mineHdr, myLabel);
  const bleedHdr = btn.querySelector('.peek-col.is-bleed .peek-hdr');
  if (bleedHdr && nextLabel) applyPlayerNameSizing(bleedHdr, nextLabel);
  return btn;
}

/// Plain unlined family notebook page laid directly on the card table.
export function renderPaperScorePad({
  columns = [],
  rows = [],
}) {
  const pad = document.createElement('div');
  pad.className = 'paper-pad';

  const table = document.createElement('table');
  table.className = 'paper-pad-table';

  const thead = document.createElement('thead');
  const htr = document.createElement('tr');
  for (const col of columns) {
    const th = document.createElement('th');
    const titleParts = splitNameList(col.title);
    const titleHtml = renderNameListHtml(col.title, { stack: true });
    const subHtml = col.subtitle ? `<span class="paper-col-sub">${renderNameListHtml(col.subtitle, { stack: true })}</span>` : '';
    th.innerHTML = `<span class="paper-col-name">${titleHtml}</span>${subHtml}`;
    const nameEl = th.querySelector('.paper-col-name');
    if (nameEl && titleParts.length === 1) applyPlayerNameSizing(nameEl, titleParts[0]);
    htr.append(th);
  }
  thead.append(htr);
  table.append(thead);

  const tbody = document.createElement('tbody');
  for (const row of rows) {
    const tr = document.createElement('tr');
    for (const col of columns) {
      const td = document.createElement('td');
      const cell = row.cells?.[col.id];
      if (cell && cell.cumulative != null) {
        let html = '';
        if (cell.note) html += `<span class="paper-cell-note">${escapeHtml(cell.note)}</span>`;
        const numCls = `paper-score-num${cell.isCrossedOff ? ' crossed' : ''}${cell.isWinnerScore ? ' winner' : ''}`;
        const overlay = cell.isCrossedOff ? SLASH_SVG : (cell.isWinnerScore ? WINNER_LOOP_SVG : '');
        html += `<span class="paper-cell-main"><span class="${numCls}">${cell.cumulative}${overlay}</span></span>`;
        td.innerHTML = html;
        if (cell.write) {
          const button = document.createElement('button');
          button.type = 'button';
          button.className = 'paper-write';
          button.setAttribute('aria-label', cell.writeLabel);
          const number = td.querySelector('.paper-cell-main');
          number.replaceWith(button);
          if (cell.blank) button.textContent = 'Write';
          else button.append(number);
          button.onclick = () => cell.write(button);
        }
      }
      tr.append(td);
    }
    tbody.append(tr);
  }
  table.append(tbody);
  pad.append(table);

  if (!rows.length) {
    const blank = document.createElement('div');
    blank.className = 'paper-pad-blank-space';
    blank.setAttribute('aria-hidden', 'true');
    pad.append(blank);
  }

  return pad;
}

/// Pure unlined cream Bridge T-Pad (WE | THEY, ONE vertical center pen line, ONE horizontal T-bar).
export function renderBridgeTPad({ state, scores, seats, mySeatId, isFinished = false }) {
  const partnerships = state.partnerships || {};
  const cs = state.compass_seats || {};
  const nsSeats = partnerships.NS || [cs.north || cs.N || 'North', cs.south || cs.S || 'South'];
  const ewSeats = partnerships.EW || [cs.east || cs.E || 'East', cs.west || cs.W || 'West'];
  const viewerIsNS = nsSeats.includes(mySeatId);
  const weSide = viewerIsNS ? 'NS' : 'EW';
  const theySide = viewerIsNS ? 'EW' : 'NS';
  const weSeats = viewerIsNS ? nsSeats : ewSeats;
  const theySeats = viewerIsNS ? ewSeats : nsSeats;
  const weNameList = weSeats.map((s) => cleanSeatLabel(seats, s, mySeatId));
  const theyNameList = theySeats.map((s) => cleanSeatLabel(seats, s, mySeatId));
  const weTotal = scores?.[weSide]
    ?? scores?.[weSeats[0]]
    ?? (viewerIsNS
      ? ((state.rubber?.ns_below_total || 0) + (state.rubber?.ns_above_total || 0))
      : ((state.rubber?.ew_below_total || 0) + (state.rubber?.ew_above_total || 0)));
  const theyTotal = scores?.[theySide]
    ?? scores?.[theySeats[0]]
    ?? (viewerIsNS
      ? ((state.rubber?.ew_below_total || 0) + (state.rubber?.ew_above_total || 0))
      : ((state.rubber?.ns_below_total || 0) + (state.rubber?.ns_above_total || 0)));

  const deals = (state.deal_history && state.deal_history.length)
    ? state.deal_history
    : (state.last_breakdown ? [state.last_breakdown] : []);

  const aboveFor = (side) => {
    const out = [];
    for (const d of deals) {
      if (d.passed_out || d.awarded_to !== side) continue;
      const pts = (d.overtrick_score || 0) + (d.undertrick_penalty || 0) + (d.game_bonus || 0)
        + (d.part_score_bonus || 0) + (d.slam_bonus || 0) + (d.insult_bonus || 0) + (d.rubber_bonus || 0);
      if (pts <= 0) continue;
      out.push(pts);
    }
    return out;
  };

  const weAbove = aboveFor(weSide);
  const theyAbove = aboveFor(theySide);

  const below = [];
  const isChicago = state.rules?.scoring_mode !== 'rubber';
  let wePart = 0;
  let theyPart = 0;
  for (const d of deals) {
    if (d.passed_out || !d.made || !(d.contract_trick_score > 0)) continue;
    const side = d.awarded_to;
    let closesGame = false;
    if (isChicago) {
      // Chicago deals are scored individually; part-scores never carry across deals.
      closesGame = d.contract_trick_score >= 100;
    } else if (side === weSide) {
      wePart += d.contract_trick_score;
      if (wePart >= 100) {
        closesGame = true; wePart = 0; theyPart = 0;
      }
    } else {
      theyPart += d.contract_trick_score;
      if (theyPart >= 100) {
        closesGame = true; wePart = 0; theyPart = 0;
      }
    }
    below.push({ side, pts: d.contract_trick_score, closesGame });
  }

  const hasScores = weAbove.length > 0 || theyAbove.length > 0 || below.length > 0 || weTotal > 0 || theyTotal > 0;
  const pad = document.createElement('div');
  pad.className = 'paper-pad bridge-tpad';
  pad.innerHTML = `
    <div class="bridge-tpad-cols">
      <div class="bridge-tpad-hdr"><strong>WE</strong><span class="bridge-tpad-names">${renderNameListHtml(weNameList, { stack: true })}</span></div>
      <div class="bridge-tpad-vrule"></div>
      <div class="bridge-tpad-hdr"><strong>THEY</strong><span class="bridge-tpad-names">${renderNameListHtml(theyNameList, { stack: true })}</span></div>
    </div>
    <div class="bridge-tpad-cols">
      <div class="bridge-tpad-above-col">
        ${weAbove.slice().reverse().map((pts) => `<div class="bridge-tpad-entry-pts">${pts}</div>`).join('')}
      </div>
      <div class="bridge-tpad-vrule"></div>
      <div class="bridge-tpad-above-col">
        ${theyAbove.slice().reverse().map((pts) => `<div class="bridge-tpad-entry-pts">${pts}</div>`).join('')}
      </div>
    </div>
    <div class="bridge-tpad-hline"></div>
    <div class="bridge-tpad-below-zone">
      ${below.length ? below.map((b) => `
        <div class="bridge-tpad-cols">
          <div class="bridge-tpad-below-cell">${b.side === weSide ? `<span class="bridge-tpad-entry-pts">${b.pts}</span>` : ''}</div>
          <div class="bridge-tpad-vrule"></div>
          <div class="bridge-tpad-below-cell">${b.side === theySide ? `<span class="bridge-tpad-entry-pts">${b.pts}</span>` : ''}</div>
        </div>
        ${b.closesGame ? '<div class="bridge-tpad-gameline"></div>' : ''}
      `).join('') : `
        <div class="bridge-tpad-cols">
          <div class="bridge-tpad-below-cell is-blank"></div>
          <div class="bridge-tpad-vrule"></div>
          <div class="bridge-tpad-below-cell is-blank"></div>
        </div>
      `}
    </div>
    ${hasScores ? `
      <div class="bridge-tpad-sumline"></div>
      <div class="bridge-tpad-cols">
        <div class="bridge-tpad-total-cell">
          <span class="paper-score-num${isFinished && weTotal >= theyTotal && weTotal > 0 ? ' winner' : ''}">${weTotal}${isFinished && weTotal >= theyTotal && weTotal > 0 ? WINNER_LOOP_SVG : ''}</span>
        </div>
        <div class="bridge-tpad-vrule"></div>
        <div class="bridge-tpad-total-cell">
          <span class="paper-score-num${isFinished && theyTotal >= weTotal && theyTotal > 0 ? ' winner' : ''}">${theyTotal}${isFinished && theyTotal >= weTotal && theyTotal > 0 ? WINNER_LOOP_SVG : ''}</span>
        </div>
      </div>
    ` : ''}
  `;
  return pad;
}

/// Clean tabletop modal overlay laid directly over the dimmed green felt to glance at a score sheet.
export function openPaperPadOverlay(contentEls, previousGames) {
  const existing = document.querySelector('.paper-pad-backdrop');
  if (existing) {
    if (existing.open) existing.close();
    existing.remove();
  }
  const backdrop = document.createElement('dialog');
  backdrop.className = 'paper-pad-backdrop';
  backdrop.setAttribute('aria-label', 'Score Sheet');
  backdrop.onclose = () => {
    backdrop.remove();
    blurPointerFocus();
  };
  bindDialogBackdrop(backdrop, { dismissible: true, fullViewportBackdrop: true });
  const modal = document.createElement('div');
  modal.className = 'paper-pad-modal';
  modal.tabIndex = -1;
  modal.autofocus = true;
  const done = document.createElement('button');
  done.type = 'button';
  done.className = 'paper-done';
  done.textContent = 'Done';
  done.onclick = () => backdrop.close();
  modal.append(done);

  const items = Array.isArray(contentEls) ? contentEls : [contentEls];
  for (const node of items) {
    if (node) modal.append(node);
  }
  const previous = previousGames?.();
  if (previous) modal.append(previous);
  backdrop.append(modal);
  document.body.append(backdrop);
  backdrop.showModal();
}

export function openBridgeTPadOverlay(opts, previousGames) {
  openPaperPadOverlay(renderBridgeTPad(opts), previousGames);
}
