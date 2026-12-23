import {
  cardParts,
  orderCribbageHand,
  renderCardEl,
  withTextPresentation,
} from './cards.js';
import { applyPlayerNameSizing, playerNameGroupHtml, playerNameHtml } from '../player-name.js';
import {
  renderHeldFan,
  createCardChoice,
  bindRootClear,
  captureCardPositions,
  animateCardFlight,
  animateHandReflow,
  prefersReducedMotion,
} from './hand.js';
import {
  renderPaperScorePad,
  openPaperPadOverlay,
  replayOnTable,
} from './scorepad.js';
import { mountBetweenHands, cleanupBetweenHands, mountWhileWeVisit } from './between.js';
import {
  seatName,
  cleanSeatLabel,
  possessive,
  possessiveSeatLabel,
  escapeHtml,
  getRootState,
  lockActionButtons,
  mountTableScaffold,
  showTableToast,
} from './table.js';

// Non-amber peg palettes (never amber/gold — reserved exclusively for the turn beacon & gold show illumination).
const PEG_PALETTES = [
  { key: 'crimson', dot: '#d63626', line: '#aa2c1b', stops: ['#ffeedb', '#ff7965', '#de3322', '#7d160b'] },
  { key: 'cobalt',  dot: '#1d7cb8', line: '#164970', stops: ['#f0fff9', '#4bbaed', '#1369a0', '#072741'] },
  { key: 'emerald', dot: '#238c54', line: '#185c38', stops: ['#eefef4', '#55cf8a', '#1b7a46', '#0b3820'] },
  { key: 'plum',    dot: '#6e479c', line: '#4d2e73', stops: ['#f7f0ff', '#a37ee0', '#633c91', '#2d164a'] },
];

const ACE_LOW_ORD = {
  ace: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7,
  eight: 8, nine: 9, ten: 10, jack: 11, queen: 12, king: 13,
};

const NUMBER_WORDS = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine',
  'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen',
  'seventeen', 'eighteen', 'nineteen', 'twenty', 'twenty-one', 'twenty-two',
  'twenty-three', 'twenty-four', 'twenty-five', 'twenty-six', 'twenty-seven',
  'twenty-eight', 'twenty-nine',
];

const RANK_PLURAL = {
  ace: 'aces', two: 'twos', three: 'threes', four: 'fours', five: 'fives',
  six: 'sixes', seven: 'sevens', eight: 'eights', nine: 'nines', ten: 'tens',
  jack: 'jacks', queen: 'queens', king: 'kings',
};

const RANK_PLURAL_TITLE = {
  ace: 'Aces', two: '2s', three: '3s', four: '4s', five: '5s',
  six: '6s', seven: '7s', eight: '8s', nine: '9s', ten: '10s',
  jack: 'Jacks', queen: 'Queens', king: 'Kings',
};

const PEG_CARD_TILTS = [-3.2, 2.2, -1.6, -2.6, 3.1, 1.9, -2.0, 2.5];

function numWord(n) {
  return NUMBER_WORDS[n] ?? String(n);
}

function capitalize(str) {
  return str ? str.charAt(0).toUpperCase() + str.slice(1) : '';
}

function joinNatural(parts) {
  if (!parts.length) return '';
  if (parts.length === 1) return parts[0];
  if (parts.length === 2) return `${parts[0]} and ${parts[1]}`;
  return `${parts.slice(0, -1).join(', ')}, and ${parts[parts.length - 1]}`;
}

function cribStateFor(root) {
  return getRootState(root, () => ({
    selectedCribIds: new Set(),
    claimedPoints: 0,
    lastPhaseKey: '',
    activeComboKey: null,
    comboClearers: [],
    lastVersion: -1,
    showTimers: [],
    autoAdvancedKey: '',
    visitCtrl: null,
  }), 'cribbage');
}

function clearShowTimers(cState) {
  if (!cState?.showTimers?.length) return;
  for (const id of cState.showTimers) clearTimeout(id);
  cState.showTimers.length = 0;
}

function cardShortLabel(card) {
  const p = cardParts(card);
  return withTextPresentation(`${p.label}${p.suit}`);
}

// ============================================================================
// WOOD-GRAINED CURVED CRIBBAGE BOARD ("ROUND THE BEND") + 3D LEAPFROG PEGS
// ============================================================================

function holeX(n) {
  if (n <= -1) return 24;
  if (n === 0) return 48;
  return 86 + (n - 1) * 24 + Math.floor((n - 1) / 5) * 11;
}

function cribbageBoardSpec(trackCount) {
  const n = Math.max(2, Math.min(4, trackCount || 2));
  if (n === 2) {
    return {
      width: 880,
      boardH: 148,
      finishX: 48,
      finishY: 74,
      finishLabelX: 24,
      finishLabelY: 78,
      grooves: [74],
      topRailY: 19,
      botRailY: 139,
      midRailY: 78,
      dualOuterRails: true,
      tracks: [
        { outY: 34, retY: 56, sweep: 1 },
        { outY: 114, retY: 92, sweep: 0 },
      ],
    };
  }
  if (n === 3) {
    return {
      width: 880,
      boardH: 198,
      finishX: 48,
      finishY: 110,
      finishLabelX: 24,
      finishLabelY: 114,
      grooves: [66, 132],
      topRailY: 16,
      botRailY: 189,
      midRailY: null,
      dualOuterRails: false,
      tracks: [
        { outY: 30, retY: 50, sweep: 1 },
        { outY: 90, retY: 110, sweep: 1 },
        { outY: 150, retY: 170, sweep: 1 },
      ],
    };
  }
  return {
    width: 880,
    boardH: 256,
    finishX: 48,
    finishY: 128,
    finishLabelX: 24,
    finishLabelY: 132,
    grooves: [64, 128, 192],
    topRailY: 15,
    botRailY: 247,
    midRailY: null,
    dualOuterRails: false,
    tracks: [
      { outY: 28, retY: 48, sweep: 1 },
      { outY: 88, retY: 108, sweep: 1 },
      { outY: 152, retY: 172, sweep: 1 },
      { outY: 212, retY: 232, sweep: 1 },
    ],
  };
}

function holePos(score, trackIdx, spec, target) {
  const lane = spec.tracks[trackIdx % spec.tracks.length];
  if (score <= -1) return { x: holeX(-1), y: lane.outY };
  if (score === 0) return { x: holeX(0), y: lane.outY };
  if (score >= target) return { x: spec.finishX, y: spec.finishY };
  const inLap = ((score - 1) % 60) + 1;
  if (inLap <= 30) {
    return { x: holeX(inLap), y: lane.outY };
  }
  return { x: holeX(61 - inLap), y: lane.retY };
}

function repeats(n, fn) {
  let out = '';
  for (let i = 0; i < n; i++) out += fn(i);
  return out;
}

function buildCurvedBoardSvg(spec, trackCount, target) {
  const { width, boardH, tracks, grooves, finishX, finishY, finishLabelX, finishLabelY } = spec;
  const isShort = target <= 65;
  const grainLines = Math.round(boardH / 2.35);

  const pegGrads = PEG_PALETTES.map((p, idx) => `
    <radialGradient id="crib-peg-${idx}" cx="31%" cy="23%" r="78%">
      <stop stop-color="${p.stops[0]}"/>
      <stop offset=".22" stop-color="${p.stops[1]}"/>
      <stop offset=".58" stop-color="${p.stops[2]}"/>
      <stop offset="1" stop-color="${p.stops[3]}"/>
    </radialGradient>
  `).join('');

  const defs = `<defs>
    <linearGradient id="crib-hole-in" x1=".5" y1=".02" x2=".45" y2="1">
      <stop stop-color="#230f0b"/>
      <stop offset=".65" stop-color="#462217"/>
      <stop offset="1" stop-color="#91522f"/>
    </linearGradient>
    <linearGradient id="crib-brass" x1="0" y1=".1" x2="1" y2=".1">
      <stop stop-color="#845124"/>
      <stop offset=".26" stop-color="#fff1b0"/>
      <stop offset=".48" stop-color="#dbac52"/>
      <stop offset=".84" stop-color="#975829"/>
      <stop offset="1" stop-color="#f4d27d"/>
    </linearGradient>
    ${pegGrads}
    <filter id="crib-grain">
      <feTurbulence type="fractalNoise" baseFrequency=".009 .34" numOctaves="3" seed="84" stitchTiles="stitch"/>
      <feColorMatrix type="saturate" values="0"/>
    </filter>
    <clipPath id="crib-edge">
      <rect x="0" y="0" width="${width}" height="${boardH}" rx="12"/>
    </clipPath>
    <g id="crib-hole">
      <ellipse rx="5.7" ry="5.1" cy="1.7" fill="#ffe8ad"/>
      <ellipse rx="5.9" ry="5.3" fill="url(#crib-hole-in)" stroke="#61331f" stroke-width="1.15"/>
    </g>
    <g id="crib-pin">
      <ellipse cy="1.4" rx="4.7" ry="4.4" fill="#803f1f"/>
      <ellipse cy=".5" rx="4.3" ry="3.9" fill="url(#crib-brass)"/>
      <path d="m-2.2 2.2 4.4-2.9" stroke="#7f4825" stroke-width="1.15"/>
    </g>
  </defs>`;

  const woodGrain = repeats(grainLines, (i) => {
    const y = (i * 2.35).toFixed(1);
    const dy1 = (Math.sin(i / 5) * 16).toFixed(1);
    const dy2 = (Math.sin(i * 5) * 4.5).toFixed(1);
    const yMid = (i * 2.35 + Math.cos(i) * 4.5).toFixed(1);
    const stroke = i % 4 ? '#7d3b20' : '#ffe399';
    const op = i % 6 ? '.095' : '.19';
    const sw = (.2 + (i % 5) * .17).toFixed(2);
    return `<path d="M-30 ${y}q140 ${dy1} 290 ${dy2}T560 ${yMid}T920 ${(i * 2.35 + 2.5).toFixed(1)}" stroke="${stroke}" opacity="${op}" fill="none" stroke-width="${sw}"/>`;
  });

  const groovePaths = grooves.map((gy) => `
    <path d="M0 ${gy}H844" stroke="#6c3723" opacity=".46" stroke-width="1.5"/>
    <path d="M0 ${gy + 1}H844" stroke="#fff1b4" opacity=".42" stroke-width="1"/>
  `).join('');

  // Painted curved U-turn tracks + subtle convergence lines into Finish hole
  const trackPaths = tracks.map((lane, idx) => {
    const pal = PEG_PALETTES[idx % PEG_PALETTES.length];
    const r = Math.abs(lane.retY - lane.outY) / 2;
    const dy = lane.retY - lane.outY;
    const bendPath = `M14 ${lane.outY}H845a${r} ${r} 0 0 ${lane.sweep} 0 ${dy}H86`;
    const finishLeg = `M86 ${lane.retY}Q66 ${lane.retY} ${finishX} ${finishY}`;
    return `
      <path d="${finishLeg}" fill="none" stroke="${pal.line}" stroke-width="1.8" stroke-dasharray="3.5 3.5" opacity=".48"/>
      <path d="${bendPath}" fill="none" stroke="${pal.line}" stroke-width="2.9" opacity=".84"/>
    `;
  }).join('');

  // Five-hole group dividers across every track
  const groupDividers = repeats(5, (g) => {
    const x = holeX((g + 1) * 5) + 17.5;
    const segs = tracks.map((lane) => {
      const top = Math.min(lane.outY, lane.retY) - 10;
      const bot = Math.max(lane.outY, lane.retY) + 10;
      return `M${x} ${top}V${bot}`;
    }).join('');
    return `<path d="${segs}" stroke="#6c341d" opacity=".48" stroke-width="1.15"/>`;
  });

  // Skunk line engraved right beside hole 30 / 90 at the bend
  const skunkX = holeX(30) + 10.5;
  const skunkLine = `
    <path d="M${skunkX} 21V${boardH - 21}" stroke="#9b261b" stroke-width="1.4" stroke-dasharray="3 3" opacity=".58"/>
    <text class="crib-skunk-mark" x="${skunkX + 11}" y="${spec.midRailY ?? (boardH / 2 + 4)}" text-anchor="middle" font-family="Georgia,serif" font-size="13" font-weight="700" fill="#8f2117">S</text>
  `;

  // Start & street drilled holes
  const holesMarkup = tracks.map((lane) => {
    const startHoles = `<use href="#crib-hole" x="${holeX(-1)}" y="${lane.outY}"/><use href="#crib-hole" x="${holeX(0)}" y="${lane.outY}"/>`;
    const outHoles = repeats(30, (i) => `<use href="#crib-hole" x="${holeX(i + 1)}" y="${lane.outY}"/>`);
    const retHoles = repeats(30, (i) => `<use href="#crib-hole" x="${holeX(i + 1)}" y="${lane.retY}"/>`);
    return startHoles + outHoles + retHoles;
  }).join('');

  // Shared brass-rimmed Finish / Game hole (121 or 61)
  const finishMarkup = `
    <g class="crib-finish-hole">
      <circle cx="${finishX}" cy="${finishY}" r="9.6" fill="url(#crib-brass)" stroke="#633217" stroke-width="1.1"/>
      <use href="#crib-hole" x="${finishX}" y="${finishY}"/>
      <text x="${finishLabelX}" y="${finishLabelY}" text-anchor="middle" font-family="Georgia,serif" font-size="12.5" font-weight="700" fill="#52230f" style="font-variant-numeric:lining-nums tabular-nums">${target}</text>
    </g>
  `;

  // Number rails (updated dynamically per lap so 5..30 shifts to 65..90 S and 60..35 to 120..95)
  const topRail = repeats(6, (i) => {
    const num = (i + 1) * 5;
    return `<text data-rail="top" data-step="${i}" x="${holeX(num)}" y="${spec.topRailY}">${num}</text>`;
  });
  const botRail = spec.dualOuterRails
    ? repeats(6, (i) => {
        const num = (i + 1) * 5;
        return `<text data-rail="bot" data-step="${i}" x="${holeX(num)}" y="${spec.botRailY}">${num}</text>`;
      })
    : repeats(6, (i) => {
        const holeIdx = 1 + i * 5;
        const val = 60 - i * 5;
        return `<text data-rail="ret" data-step="${i}" x="${holeX(holeIdx)}" y="${spec.botRailY}">${val}</text>`;
      });
  const midRail = spec.midRailY != null
    ? repeats(6, (i) => {
        const holeIdx = 1 + i * 5;
        const val = 60 - i * 5;
        return `<text data-rail="ret" data-step="${i}" x="${holeX(holeIdx)}" y="${spec.midRailY}" font-size="11.5" opacity=".82">${val}</text>`;
      })
    : '';

  // 3D metallic-collar pegs (2 per track: front & rear)
  const pegsMarkup = repeats(trackCount, (tIdx) => repeats(2, (slotIdx) => `
    <g class="crib-svg-peg" data-track="${tIdx}" data-slot="${slotIdx}">
      <ellipse class="crib-peg-shadow" cx="3" cy="2.2" rx="8.8" ry="4.7" opacity=".44" fill="#351708"/>
      <g class="crib-peg-head">
        <path d="M-2.8 0 -4.8 -13.5 4.8 -13.5 2.8 0Q0 3.6 -2.8 0" fill="url(#crib-brass)" stroke="#482112" stroke-width="1.25"/>
        <ellipse rx="7.6" ry="4.1" cy="-7.6" fill="url(#crib-brass)" stroke="#4c280d" stroke-width=".95"/>
        <ellipse rx="9.2" ry="8.4" cy="-13.6" fill="url(#crib-peg-${tIdx % PEG_PALETTES.length})" stroke="#361e13" stroke-width="1.5"/>
        <ellipse rx="7.0" ry="5.2" cy="-15.6" fill="none" stroke="#ffffff" stroke-opacity=".54" stroke-width=".75"/>
      </g>
    </g>
  `));

  const rightPins = `<use href="#crib-pin" x="864" y="14"/><use href="#crib-pin" x="864" y="${boardH - 14}"/>`;

  return `<svg class="crib-board-svg" aria-hidden="true" viewBox="0 0 ${width} ${boardH}" xmlns="http://www.w3.org/2000/svg">
    ${defs}
    <g clip-path="url(#crib-edge)">
      <rect width="${width}" height="${boardH}" filter="url(#crib-grain)" opacity=".46" style="mix-blend-mode:multiply"/>
      ${woodGrain}
      ${groovePaths}
      ${trackPaths}
      <path d="M67 11V${boardH - 11}" stroke="#68311a" opacity=".56" stroke-width="1.35"/>
      ${groupDividers}
      ${skunkLine}
      ${rightPins}
    </g>
    <g class="crib-board-nums" font-family="Georgia,serif" font-size="14.5" text-anchor="middle" fill="#4f230f" font-weight="600" style="font-variant-numeric:lining-nums tabular-nums">
      ${topRail}${botRail}${midRail}
    </g>
    <g class="crib-holes-layer">${holesMarkup}${finishMarkup}</g>
    <g class="crib-pegs-layer" data-short="${isShort ? '1' : '0'}">${pegsMarkup}</g>
  </svg>`;
}

function setPegTransform(peg, x, y) {
  peg.x = x;
  peg.y = y;
  peg.el.style.transform = `translate(${x.toFixed(1)}px, ${y.toFixed(1)}px)`;
  peg.head.style.transform = 'none';
  peg.shadow.style.transform = 'none';
  peg.shadow.style.opacity = '0.44';
}

function cancelPegAnimations(peg) {
  if (!peg?.anims?.length) return;
  for (const anim of peg.anims) {
    try { anim.cancel(); } catch {}
  }
  peg.anims = [];
}

function animatePegLeap(peg, pegLayer, from, to, pointsDelta) {
  cancelPegAnimations(peg);
  if (pegLayer && peg.el.parentNode === pegLayer) {
    pegLayer.append(peg.el);
  }
  setPegTransform(peg, to.x, to.y);

  if (prefersReducedMotion() || typeof peg.el.animate !== 'function') return;
  if (Math.hypot(to.x - from.x, to.y - from.y) < 1) return;

  const steps = 12;
  const bodyFrames = [];
  const headFrames = [];
  const shadowFrames = [];
  const roundingBend = Math.abs(from.y - to.y) > 4 && from.x > 620 && to.x > 620;

  for (let i = 0; i <= steps; i++) {
    const u = i / steps;
    const p = Math.max(0, Math.min(1, (u - 0.14) / 0.72));
    const f = p * p * (3 - 2 * p);
    const bendX = roundingBend ? Math.sin(Math.PI * f) * 24 : 0;
    const bx = from.x + (to.x - from.x) * f + bendX;
    const by = from.y + (to.y - from.y) * f;
    const lift = Math.sin(Math.PI * u) * 29;
    bodyFrames.push({ transform: `translate(${bx.toFixed(1)}px, ${by.toFixed(1)}px)` });
    headFrames.push({ transform: `translate(0px, ${(-lift).toFixed(1)}px) scale(${(1 + lift / 185).toFixed(3)})` });
    shadowFrames.push({
      transform: `translate(${(lift * 0.34).toFixed(1)}px, ${(lift * 0.14).toFixed(1)}px) scale(${(1 + lift / 64).toFixed(3)})`,
      opacity: Math.max(0.18, 0.44 - lift * 0.0065).toFixed(3),
    });
  }

  const duration = Math.min(1150, 700 + Math.max(1, pointsDelta) * 32);
  const opts = { duration, easing: 'linear', fill: 'none' };
  const aBody = peg.el.animate(bodyFrames, opts);
  const aHead = peg.head.animate(headFrames, opts);
  const aShadow = peg.shadow.animate(shadowFrames, opts);
  peg.anims = [aBody, aHead, aShadow];
}

function mountCurvedBoard(boardEl, tracks, target, seats) {
  const count = Math.max(2, Math.min(4, tracks.length || 2));
  const spec = cribbageBoardSpec(count);
  boardEl.dataset.tracks = String(count);

  const plaque = document.createElement('div');
  plaque.className = 'crib-plaque';
  plaque.setAttribute('data-tracks', String(count));

  const plaqueRows = [];
  tracks.forEach((laneData, idx) => {
    const pal = PEG_PALETTES[idx % PEG_PALETTES.length];
    const row = document.createElement('div');
    row.className = 'crib-plaque-row';

    const nameWrap = document.createElement('div');
    nameWrap.className = 'crib-plaque-name';
    const dot = document.createElement('span');
    dot.className = 'crib-peg-dot';
    dot.style.background = `radial-gradient(circle at 32% 26%, ${pal.stops[0]}, ${pal.stops[1]} 32%, ${pal.stops[2]} 72%, ${pal.stops[3]})`;
    const nameText = document.createElement('span');
    nameText.className = 'crib-plaque-name-text';
    nameWrap.append(dot, nameText);

    const scoreEl = document.createElement('span');
    scoreEl.className = 'crib-plaque-score';
    scoreEl.textContent = String(laneData.frontPeg);

    row.append(nameWrap, scoreEl);
    plaque.append(row);
    plaqueRows.push({ row, nameWrap, nameText, scoreEl, lastNameSig: '' });
  });

  const svgWrap = document.createElement('div');
  svgWrap.className = 'crib-board-svg-wrap';
  svgWrap.innerHTML = buildCurvedBoardSvg(spec, count, target);

  boardEl.replaceChildren(plaque, svgWrap);

  const pegLayer = svgWrap.querySelector('.crib-pegs-layer');
  const pegPairs = [];
  for (let i = 0; i < count; i++) {
    const p0El = svgWrap.querySelector(`.crib-svg-peg[data-track="${i}"][data-slot="0"]`);
    const p1El = svgWrap.querySelector(`.crib-svg-peg[data-track="${i}"][data-slot="1"]`);
    const makePeg = (el) => ({
      el,
      head: el.querySelector('.crib-peg-head'),
      shadow: el.querySelector('.crib-peg-shadow'),
      score: 0,
      x: 0,
      y: 0,
      anims: [],
    });
    pegPairs.push([makePeg(p0El), makePeg(p1El)]);
  }

  const state = {
    count,
    target,
    spec,
    plaque,
    plaqueRows,
    svgWrap,
    pegLayer,
    pegPairs,
    prevScores: null,
  };
  syncCurvedBoard(boardEl, state, tracks, target, seats, { animate: false });
  return state;
}

function syncCurvedBoard(boardEl, state, tracks, target, seats, { animate = true } = {}) {
  const { spec, plaqueRows, svgWrap, pegLayer, pegPairs } = state;
  const isShort = target <= 65;

  // Update plaque names & totals
  tracks.forEach((laneData, idx) => {
    const slot = plaqueRows[idx];
    if (!slot) return;
    const memberNames = laneData.members.length
      ? laneData.members.map((sid) => seatName(seats, sid))
      : [laneData.label];
    const nameSig = memberNames.join('\u0000');
    if (slot.lastNameSig !== nameSig) {
      slot.lastNameSig = nameSig;
      slot.nameWrap.title = laneData.label;
      slot.nameText.classList.toggle('is-team', memberNames.length > 1);
      slot.nameText.innerHTML = memberNames.map((n) => playerNameHtml(n, escapeHtml)).join('');
    }
    const nextText = String(laneData.frontPeg);
    if (slot.scoreEl.textContent !== nextText) {
      slot.scoreEl.textContent = nextText;
    }
    slot.row.classList.toggle('is-lap-two', !isShort && laneData.frontPeg > 60);
    slot.row.classList.toggle('is-winner', laneData.frontPeg >= target);
  });

  // Update SVG street number rails cleanly per lap (5..30 vs 65..90 on outbound; 60..35 vs 120..95 on home stretch)
  const track0Lap2 = !isShort && (tracks[0]?.frontPeg || 0) > 60;
  const track1Lap2 = !isShort && (tracks[1]?.frontPeg || 0) > 60;
  const anyLap2 = !isShort && tracks.some((t) => t.frontPeg > 60);
  const anyHomeStretch = !isShort && tracks.some((t) => t.frontPeg > 90);
  const topOffset = spec.dualOuterRails ? (track0Lap2 ? 60 : 0) : (anyLap2 ? 60 : 0);
  const botOffset = track1Lap2 ? 60 : 0;
  const retOffset = anyHomeStretch ? 60 : 0;

  for (const txt of svgWrap.querySelectorAll('text[data-rail="top"]')) {
    const step = Number(txt.dataset.step);
    const val = String((step + 1) * 5 + topOffset);
    if (txt.textContent !== val) txt.textContent = val;
  }
  for (const txt of svgWrap.querySelectorAll('text[data-rail="bot"]')) {
    const step = Number(txt.dataset.step);
    const val = String((step + 1) * 5 + botOffset);
    if (txt.textContent !== val) txt.textContent = val;
  }
  for (const txt of svgWrap.querySelectorAll('text[data-rail="ret"]')) {
    const step = Number(txt.dataset.step);
    const val = String(60 - step * 5 + retOffset);
    if (txt.textContent !== val) txt.textContent = val;
  }

  // Update 3D metallic-collar pegs with leapfrog arc animation on score increases
  const prevScores = state.prevScores;
  tracks.forEach((laneData, idx) => {
    const pair = pegPairs[idx];
    if (!pair) return;
    const frontScore = Math.max(0, Math.min(target, laneData.frontPeg));
    const backScore = frontScore === 0 ? -1 : Math.max(0, Math.min(frontScore, laneData.backPeg));
    const prev = prevScores?.[idx];

    if (!animate || !prev || frontScore < prev.front) {
      const fPos = holePos(frontScore, idx, spec, target);
      const bPos = holePos(backScore, idx, spec, target);
      cancelPegAnimations(pair[0]);
      cancelPegAnimations(pair[1]);
      pair[0].score = frontScore;
      pair[1].score = backScore;
      setPegTransform(pair[0], fPos.x, fPos.y);
      setPegTransform(pair[1], bPos.x, bPos.y);
    } else if (frontScore > prev.front) {
      // Rear peg leaps up and over the front peg to the new score; former front peg stays at backScore.
      const moving = pair.pop();
      const staying = pair[0];
      const from = { x: moving.x, y: moving.y };
      const to = holePos(frontScore, idx, spec, target);
      const stayPos = holePos(backScore, idx, spec, target);
      if (staying.score !== backScore) {
        cancelPegAnimations(staying);
        staying.score = backScore;
        setPegTransform(staying, stayPos.x, stayPos.y);
      }
      moving.score = frontScore;
      pair.unshift(moving);
      animatePegLeap(moving, pegLayer, from, to, frontScore - prev.front);
    } else if (backScore !== prev.back) {
      const bPos = holePos(backScore, idx, spec, target);
      cancelPegAnimations(pair[1]);
      pair[1].score = backScore;
      setPegTransform(pair[1], bPos.x, bPos.y);
    }
  });

  state.prevScores = tracks.map((t) => ({
    front: Math.max(0, Math.min(target, t.frontPeg)),
    back: t.frontPeg === 0 ? -1 : Math.max(0, Math.min(t.frontPeg, t.backPeg)),
  }));

  const ariaSummary = tracks
    .map((t) => `${t.label} ${t.frontPeg} ${t.frontPeg === 1 ? 'point' : 'points'}`)
    .join(', ');
  boardEl.setAttribute('aria-label', `${ariaSummary}. First to ${target}. Open peg tally.`);
}

// ============================================================================
// DETERMINISTIC SHOW SCORING & PLAIN-LANGUAGE CRIBBAGE CALLOUTS
// ============================================================================

// Deterministic client-side combo breakdown for VerifiedAuto Show only (NEVER used in CountAloud).
function computeCribbageShowItems(hand4, starter, isCrib) {
  if (!Array.isArray(hand4) || hand4.length !== 4 || !starter) return [];
  const all = [...hand4, starter];
  const ord = (c) => ACE_LOW_ORD[cardParts(c).rankKey] || 0;
  const pipVal = (c) => Math.min(10, ord(c));
  const items = [];

  // 1. Fifteens
  for (let mask = 1; mask < 32; mask++) {
    let bits = 0;
    let sum = 0;
    const subset = [];
    for (let i = 0; i < 5; i++) {
      if (mask & (1 << i)) {
        bits++;
        sum += pipVal(all[i]);
        subset.push(all[i]);
      }
    }
    if (bits >= 2 && sum === 15) {
      subset.sort((a, b) => ord(a) - ord(b));
      items.push({
        category: 'fifteen',
        points: 2,
        label: `15 (${subset.map(cardShortLabel).join('+')}) +2`,
        card_ids: subset.map((c) => c.id),
      });
    }
  }

  // 2. Pairs
  for (let i = 0; i < 5; i++) {
    for (let j = i + 1; j < 5; j++) {
      if (ord(all[i]) === ord(all[j])) {
        items.push({
          category: 'pair',
          points: 2,
          label: `Pair (${cardShortLabel(all[i])}+${cardShortLabel(all[j])}) +2`,
          card_ids: [all[i].id, all[j].id],
        });
      }
    }
  }

  // 3. Maximal runs (length 5, 4, or 3)
  let bestRunLen = 0;
  const runs = [];
  for (let mask = 1; mask < 32; mask++) {
    const subset = [];
    for (let i = 0; i < 5; i++) {
      if (mask & (1 << i)) subset.push(all[i]);
    }
    if (subset.length < 3) continue;
    const sorted = [...subset].sort((a, b) => ord(a) - ord(b));
    let ok = true;
    for (let i = 1; i < sorted.length; i++) {
      if (ord(sorted[i]) !== ord(sorted[i - 1]) + 1) { ok = false; break; }
    }
    if (ok) {
      if (sorted.length > bestRunLen) {
        bestRunLen = sorted.length;
        runs.length = 0;
      }
      if (sorted.length === bestRunLen) runs.push(sorted);
    }
  }
  for (const run of runs) {
    items.push({
      category: 'run',
      points: run.length,
      label: `Run of ${run.length} (${run.map((c) => cardParts(c).label).join('-')}) +${run.length}`,
      card_ids: run.map((c) => c.id),
    });
  }

  // 4. Flush (4 in hand unless crib; 5 with starter)
  const handSuit = cardParts(hand4[0]).suitKey;
  if (handSuit && hand4.every((c) => cardParts(c).suitKey === handSuit)) {
    const withStarter = cardParts(starter).suitKey === handSuit;
    if (withStarter) {
      items.push({
        category: 'flush',
        points: 5,
        label: 'Flush (5) +5',
        card_ids: all.map((c) => c.id),
      });
    } else if (!isCrib) {
      items.push({
        category: 'flush',
        points: 4,
        label: 'Flush (4) +4',
        card_ids: hand4.map((c) => c.id),
      });
    }
  }

  // 5. His Nobs (Jack in hand matching starter suit)
  const starterSuit = cardParts(starter).suitKey;
  const nobs = hand4.find((c) => {
    const p = cardParts(c);
    return p.rankKey === 'jack' && p.suitKey === starterSuit;
  });
  if (nobs) {
    items.push({
      category: 'nobs',
      points: 1,
      label: `His Nobs (${cardShortLabel(nobs)}) +1`,
      card_ids: [nobs.id, starter.id],
    });
  }

  return items;
}

// Group identical-rank pairs into Trips ("Three kings for six") and Quads ("Four fives for twelve"),
// and generate authentic Cribbage running callouts + plain-English hand summaries.
function buildCribbageShowBreakdown(rawItems, handCards, starter) {
  const items = Array.isArray(rawItems) ? rawItems : [];
  if (!items.length) {
    return { steps: [], summary: 'No points', total: 0 };
  }

  const cardById = new Map();
  for (const c of [...(handCards || []), ...(starter ? [starter] : [])]) {
    if (c && c.id != null) cardById.set(c.id, c);
  }

  const fifteens = [];
  const pairsByRank = new Map();
  const runs = [];
  const flushes = [];
  const nobs = [];
  const other = [];

  for (const item of items) {
    const cat = String(item.category || '').toLowerCase();
    if (cat === 'fifteen') {
      fifteens.push(item);
    } else if (cat === 'pair') {
      const firstCard = cardById.get(item.card_ids?.[0]);
      const rankKey = firstCard ? cardParts(firstCard).rankKey : `pair:${pairsByRank.size}`;
      let group = pairsByRank.get(rankKey);
      if (!group) {
        group = { rankKey, points: 0, cardIdSet: new Set(), items: [] };
        pairsByRank.set(rankKey, group);
      }
      group.points += item.points || 2;
      for (const cid of item.card_ids || []) group.cardIdSet.add(cid);
      group.items.push(item);
    } else if (cat === 'run') {
      runs.push(item);
    } else if (cat === 'flush') {
      flushes.push(item);
    } else if (cat === 'nobs') {
      nobs.push(item);
    } else {
      other.push(item);
    }
  }

  const steps = [];
  let running = 0;

  for (const it of fifteens) {
    const pts = it.points || 2;
    running += pts;
    const cardsLabel = (it.card_ids || []).map((id) => cardById.get(id)).filter(Boolean).map(cardShortLabel).join('+');
    steps.push({
      kind: 'fifteen',
      points: pts,
      running,
      callout: `Fifteen-${numWord(running)}`,
      chipLabel: withTextPresentation(cardsLabel ? `15 (${cardsLabel}) +${pts}` : it.label),
      card_ids: it.card_ids || [],
    });
  }

  const pairGroups = [...pairsByRank.values()];
  for (const grp of pairGroups) {
    running += grp.points;
    const ids = [...grp.cardIdSet];
    const plural = RANK_PLURAL[grp.rankKey] || 'cards';
    const titlePlural = RANK_PLURAL_TITLE[grp.rankKey] || capitalize(plural);
    let callout;
    let chipLabel;
    let kind;
    if (ids.length >= 4) {
      kind = 'quads';
      callout = `Four ${plural} for ${numWord(running)}`;
      chipLabel = `Four ${titlePlural} +${grp.points}`;
    } else if (ids.length === 3) {
      kind = 'trips';
      callout = `Three ${plural} for ${numWord(running)}`;
      chipLabel = `Three ${titlePlural} +${grp.points}`;
    } else {
      kind = 'pair';
      callout = `Pair for ${numWord(running)}`;
      const pairCards = ids.map((id) => cardById.get(id)).filter(Boolean).map(cardShortLabel).join('+');
      chipLabel = withTextPresentation(pairCards ? `Pair (${pairCards}) +${grp.points}` : (grp.items[0]?.label || `Pair +${grp.points}`));
    }
    steps.push({
      kind,
      rankKey: grp.rankKey,
      plural,
      points: grp.points,
      running,
      callout,
      chipLabel,
      card_ids: ids,
    });
  }

  for (const it of runs) {
    const pts = it.points || (it.card_ids?.length || 3);
    running += pts;
    const runLabels = (it.card_ids || [])
      .map((id) => cardById.get(id))
      .filter(Boolean)
      .sort((a, b) => (ACE_LOW_ORD[cardParts(a).rankKey] || 0) - (ACE_LOW_ORD[cardParts(b).rankKey] || 0))
      .map((c) => cardParts(c).label)
      .join('-');
    steps.push({
      kind: 'run',
      runLen: pts,
      points: pts,
      running,
      callout: `Run of ${numWord(pts)} for ${numWord(running)}`,
      chipLabel: withTextPresentation(runLabels ? `Run (${runLabels}) +${pts}` : it.label),
      card_ids: it.card_ids || [],
    });
  }

  for (const it of flushes) {
    const pts = it.points || 4;
    running += pts;
    steps.push({
      kind: 'flush',
      points: pts,
      running,
      callout: `Flush of ${numWord(pts)} for ${numWord(running)}`,
      chipLabel: `Flush (${pts}) +${pts}`,
      card_ids: it.card_ids || [],
    });
  }

  for (const it of nobs) {
    const pts = it.points || 1;
    running += pts;
    const nobsIds = new Set(it.card_ids || []);
    if (starter?.id != null) nobsIds.add(starter.id);
    const jackCard = (it.card_ids || []).map((id) => cardById.get(id)).find(Boolean);
    steps.push({
      kind: 'nobs',
      points: pts,
      running,
      callout: `His Nobs for ${numWord(running)}`,
      chipLabel: withTextPresentation(jackCard ? `His Nobs (${cardShortLabel(jackCard)}) +1` : it.label),
      card_ids: [...nobsIds],
    });
  }

  for (const it of other) {
    const pts = it.points || 0;
    running += pts;
    steps.push({
      kind: 'other',
      points: pts,
      running,
      callout: withTextPresentation(it.label || `+${pts}`),
      chipLabel: withTextPresentation(it.label || `+${pts}`),
      card_ids: it.card_ids || [],
    });
  }

  // Plain-English kitchen-table summary
  const summaryParts = [];
  if (fifteens.length === 1) summaryParts.push('a fifteen');
  else if (fifteens.length > 1) summaryParts.push(`${numWord(fifteens.length)} fifteens`);

  const tripsSteps = steps.filter((s) => s.kind === 'trips');
  const quadSteps = steps.filter((s) => s.kind === 'quads');
  const plainPairSteps = steps.filter((s) => s.kind === 'pair');

  for (const q of quadSteps) summaryParts.push(`four ${q.plural}`);
  for (const tr of tripsSteps) summaryParts.push(`three ${tr.plural}`);
  if (plainPairSteps.length === 1) {
    summaryParts.push(steps.length === 1 ? `pair of ${plainPairSteps[0].plural}` : 'a pair');
  } else if (plainPairSteps.length > 1) {
    summaryParts.push(`${numWord(plainPairSteps.length)} pairs`);
  }

  if (runs.length === 1) {
    summaryParts.push(`a run of ${numWord(runs[0].points || 3)}`);
  } else if (runs.length > 1) {
    const len = runs[0].points || 3;
    summaryParts.push(`${numWord(runs.length)} runs of ${numWord(len)}`);
  }

  for (const f of flushes) {
    summaryParts.push(`a flush of ${numWord(f.points || 4)}`);
  }
  if (nobs.length) summaryParts.push('His Nobs');

  let summary;
  if (steps.length === 1 && (steps[0].kind === 'trips' || steps[0].kind === 'quads')) {
    summary = steps[0].callout; // e.g. "Three kings for six"
  } else if (summaryParts.length) {
    summary = capitalize(joinNatural(summaryParts));
  } else {
    summary = `${running} ${running === 1 ? 'point' : 'points'}`;
  }

  return { steps, summary, total: running };
}

function formatPeggingCallout(reasons, points) {
  if (!Array.isArray(reasons) || !reasons.length) return '';
  const cleaned = reasons.map((raw) => {
    const s = String(raw || '').replace(/\s*\+\d+\s*$/, '').trim();
    if (/^thirty-?one$/i.test(s)) return 'thirty-one';
    if (/^fifteen$/i.test(s)) return 'fifteen';
    if (/^last card$/i.test(s)) return 'last card';
    if (/^go$/i.test(s)) return 'go';
    if (/double pair royal/i.test(s)) return 'four of a kind';
    if (/pair royal/i.test(s)) return 'three of a kind';
    if (/^pair$/i.test(s)) return 'pair';
    const runMatch = s.match(/^run of (\d+)$/i);
    if (runMatch) return `run of ${numWord(Number(runMatch[1]))}`;
    return s.toLowerCase();
  }).filter(Boolean);

  if (!cleaned.length) return points > 0 ? `for ${numWord(points)}` : '';
  if (cleaned.length === 1) {
    const only = cleaned[0];
    if (only === 'thirty-one' || only === 'fifteen') return `for ${numWord(points || 2)}`;
    if (only === 'last card') return 'Last card for one';
    if (only === 'go') return 'Go for one';
    return `${capitalize(only)} for ${numWord(points)}`;
  }
  return `${capitalize(cleaned.join(' & '))} for ${numWord(points)}`;
}

function formatResidueTrace(residue, seats, me) {
  if (!residue) return '';
  const isMe = residue.winner_seat === me;
  const who = isMe ? 'You' : cleanSeatLabel(seats, residue.winner_seat, me);
  const poss = isMe ? 'Your' : possessive(who);
  const reasons = residue.reasons || [];
  if (residue.count === 31) {
    return `${poss} 31 for ${numWord(residue.points || 2)}`;
  }
  if (reasons.some((r) => /^go\b/i.test(r))) {
    return `${poss} Go for ${numWord(residue.points || 1)}`;
  }
  if (reasons.some((r) => /^last card\b/i.test(r))) {
    return `${who} · Last card for ${numWord(residue.points || 1)}`;
  }
  const callout = formatPeggingCallout(reasons, residue.points || 0);
  return callout ? `${who} · ${callout}` : `${who} · Count ${residue.count}`;
}

// ============================================================================
// INTERACTIVE COMBO CHIPS & PACED AUTO-STEP SHOW ROW
// ============================================================================

function renderShowRow({
  ownerSeat,
  isCrib,
  cards,
  starter,
  awardedPoints,
  rawItems,
  showKey,
  seats,
  me,
  cState,
  compact = false,
  isLive = false,
  hideAutoScore = false,
  claimMetaText = '',
  autoAdvanceFn = null,
}) {
  const row = document.createElement('div');
  row.className = 'crib-show-row' + (isLive ? ' is-live' : '');

  const cardsRow = document.createElement('div');
  cardsRow.className = 'fch-row crib-show-cards';
  for (const item of orderCribbageHand(cards || [])) {
    cardsRow.append(renderCardEl(item.card, { compact }));
  }
  if (starter) {
    const sep = document.createElement('div');
    sep.className = 'crib-starter-sep' + (compact ? '' : ' crib-starter-sep-lg');
    cardsRow.append(sep);
    const starterEl = renderCardEl(starter, { compact });
    starterEl.classList.add('is-starter-card');
    cardsRow.append(starterEl);
  }
  row.append(cardsRow);

  const copy = document.createElement('div');
  copy.className = 'crib-show-copy';

  const ownerIsMe = ownerSeat === me;
  const ownerDisplay = ownerIsMe ? 'You' : seatName(seats, ownerSeat);
  const titleBase = isCrib
    ? possessiveSeatLabel(seats, ownerSeat, me, 'crib')
    : ownerDisplay;

  const breakdown = hideAutoScore ? null : buildCribbageShowBreakdown(rawItems, cards, starter);
  const displayTotal = awardedPoints != null ? awardedPoints : (breakdown?.total ?? null);

  const head = document.createElement('div');
  head.className = 'crib-show-head';
  const titleSpan = document.createElement('span');
  titleSpan.className = 'crib-show-owner';
  if (isCrib) {
    titleSpan.textContent = titleBase;
    applyPlayerNameSizing(titleSpan, ownerDisplay);
  } else {
    titleSpan.innerHTML = playerNameHtml(ownerDisplay, escapeHtml);
  }
  head.append(titleSpan);

  const scoreBadge = document.createElement('strong');
  scoreBadge.className = 'crib-show-pts';
  if (!hideAutoScore && displayTotal != null) {
    scoreBadge.textContent = `· ${displayTotal}`;
    head.append(scoreBadge);
  }
  copy.append(head);

  const calloutEl = document.createElement('div');
  calloutEl.className = 'crib-show-callout';
  if (hideAutoScore) {
    calloutEl.textContent = isCrib ? 'Count the crib' : 'Count this hand';
  } else {
    calloutEl.textContent = breakdown.summary;
  }
  copy.append(calloutEl);

  if (claimMetaText) {
    const meta = document.createElement('div');
    meta.className = 'crib-claim-meta';
    meta.textContent = claimMetaText;
    copy.append(meta);
  }

  const applyHighlight = (activeIds) => {
    const hasFilter = activeIds && activeIds.size > 0;
    cardsRow.classList.toggle('has-combo-focus', Boolean(hasFilter));
    for (const el of cardsRow.querySelectorAll('.fch-card[data-card]')) {
      const hit = hasFilter && activeIds.has(Number(el.dataset.card));
      el.classList.toggle('is-combo-hit', hit);
    }
  };

  if (!hideAutoScore && breakdown.steps.length) {
    const wrap = document.createElement('div');
    wrap.className = 'crib-combo-list';

    let pinnedKey = cState.activeComboKey?.startsWith(`${showKey}:`) ? cState.activeComboKey : null;
    let pinnedIds = null;
    let pausedByUser = Boolean(pinnedKey);
    const fineHover = typeof window !== 'undefined'
      && typeof window.matchMedia === 'function'
      && window.matchMedia('(hover: hover) and (pointer: fine)').matches;
    let suppressNextFocus = false;
    let unpinnedChip = null;

    const chips = [];
    const syncChipStates = (steppingIdx = -1) => {
      chips.forEach(({ chip, chipKey }, idx) => {
        const active = pinnedKey === chipKey;
        const stepping = !pinnedKey && idx === steppingIdx;
        chip.classList.toggle('active', active);
        chip.classList.toggle('is-stepping', stepping);
        chip.setAttribute('aria-pressed', String(active));
      });
    };

    breakdown.steps.forEach((step, idx) => {
      const chipKey = `${showKey}:${idx}`;
      const ids = new Set(step.card_ids || []);
      const chip = document.createElement('button');
      chip.type = 'button';
      chip.className = 'crib-combo-chip';
      chip.textContent = withTextPresentation(step.chipLabel);
      const isPinned = pinnedKey === chipKey;
      if (isPinned) {
        chip.classList.add('active');
        pinnedIds = ids;
        calloutEl.textContent = step.callout;
      }
      chip.setAttribute('aria-pressed', String(isPinned));
      chip.onpointerdown = () => {
        suppressNextFocus = true;
      };
      if (fineHover) {
        chip.onmouseenter = () => {
          if (unpinnedChip === chip) return;
          applyHighlight(ids);
          calloutEl.textContent = step.callout;
        };
        chip.onmouseleave = () => {
          if (unpinnedChip === chip) unpinnedChip = null;
          if (pinnedIds) {
            applyHighlight(pinnedIds);
            const pStep = breakdown.steps[Number(pinnedKey.split(':').pop())];
            if (pStep) calloutEl.textContent = pStep.callout;
          } else {
            applyHighlight(null);
            calloutEl.textContent = breakdown.summary;
          }
        };
      }
      chip.onfocus = () => {
        if (suppressNextFocus) return;
        applyHighlight(ids);
        calloutEl.textContent = step.callout;
      };
      chip.onblur = () => {
        suppressNextFocus = false;
        if (pinnedIds) {
          applyHighlight(pinnedIds);
        } else {
          applyHighlight(null);
          calloutEl.textContent = breakdown.summary;
        }
      };
      chip.onclick = (e) => {
        const wasPointer = Boolean(suppressNextFocus || e.detail);
        suppressNextFocus = false;
        if (pinnedKey === chipKey) {
          pinnedKey = null;
          pinnedIds = null;
          cState.activeComboKey = null;
          calloutEl.textContent = breakdown.summary;
          if (wasPointer) {
            unpinnedChip = chip;
            chip.blur();
          }
        } else {
          pausedByUser = true;
          clearShowTimers(cState);
          pinnedKey = chipKey;
          pinnedIds = ids;
          cState.activeComboKey = chipKey;
          unpinnedChip = null;
          calloutEl.textContent = step.callout;
        }
        syncChipStates(-1);
        applyHighlight(pinnedIds);
      };
      chips.push({ chip, chipKey, ids, step });
      wrap.append(chip);
    });

    cState.comboClearers.push(() => {
      if (!pinnedKey) return false;
      pinnedKey = null;
      pinnedIds = null;
      unpinnedChip = null;
      calloutEl.textContent = breakdown.summary;
      syncChipStates(-1);
      applyHighlight(null);
      return true;
    });

    copy.append(wrap);

    if (pinnedIds) {
      applyHighlight(pinnedIds);
    } else if (isLive) {
      const reduced = prefersReducedMotion();
      const schedule = (fn, ms) => {
        const tid = setTimeout(() => {
          if (!row.isConnected || pausedByUser || pinnedKey) return;
          fn();
        }, ms);
        cState.showTimers.push(tid);
      };

      if (reduced) {
        const allScoredIds = new Set(breakdown.steps.flatMap((s) => s.card_ids || []));
        applyHighlight(allScoredIds);
        calloutEl.textContent = breakdown.summary;
        if (autoAdvanceFn) {
          schedule(() => {
            if (document.querySelector('dialog[open], .paper-pad-backdrop')) return;
            autoAdvanceFn();
          }, 2200);
        }
      } else {
        const stepMs = 1250;
        const settleMs = 1150;
        const paintStep = (idx) => {
          const step = breakdown.steps[idx];
          if (!step) return;
          applyHighlight(new Set(step.card_ids || []));
          calloutEl.textContent = step.callout;
          scoreBadge.textContent = `· ${step.running}`;
          syncChipStates(idx);
        };
        const runCycle = (allowAutoAdvance) => {
          paintStep(0);
          for (let idx = 1; idx < breakdown.steps.length; idx++) {
            schedule(() => paintStep(idx), idx * stepMs);
          }
          const endMs = breakdown.steps.length * stepMs;
          schedule(() => {
            applyHighlight(null);
            calloutEl.textContent = breakdown.summary;
            scoreBadge.textContent = `· ${breakdown.total}`;
            syncChipStates(-1);
          }, endMs);
          schedule(() => {
            if (allowAutoAdvance && autoAdvanceFn && !document.querySelector('dialog[open], .paper-pad-backdrop')) {
              autoAdvanceFn();
            } else {
              runCycle(false);
            }
          }, endMs + settleMs);
        };
        runCycle(Boolean(autoAdvanceFn));
      }
    }
  } else if (!hideAutoScore && isLive && autoAdvanceFn) {
    // 0-point live hand ("No points"): brief readable beat, then advance smoothly
    const tid = setTimeout(() => {
      if (!row.isConnected || document.querySelector('dialog[open], .paper-pad-backdrop')) return;
      autoAdvanceFn();
    }, prefersReducedMotion() ? 1500 : 1400);
    cState.showTimers.push(tid);
  }

  row.append(copy);
  return { row, breakdown };
}

// ============================================================================
// MAIN RENDERER
// ============================================================================

export function renderCribbage(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, prefs } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const isSummaryPhase = view.phase === 'hand_summary' || view.phase === 'game_over' || view.phase === 'finished';
  const myTurn = !view.finished && !isSummaryPhase && activeSeats.includes(me);
  const handRaw = st.my_hand || st.your_hand || st.hand || [];
  // Strict Ace-Low Ascending Order (`A=1, 2, 3, ..., 10, J, Q, K`)
  const orderedHand = orderCribbageHand(handRaw);
  const target = st.rules?.target_score || 121;
  const legal = view.legal_actions || {};
  const discardedMap = st.discarded || {};
  const orderedSeats = st.seats || seats.map((s) => s.id);
  const handCounts = st.hand_counts || {};
  const cState = cribStateFor(root);
  clearShowTimers(cState);
  cState.comboClearers = [];
  if (cState.visitCtrl) {
    cState.visitCtrl.destroy();
    cState.visitCtrl = null;
  }
  const canBetweenHands = Boolean(isSummaryPhase && legal.can_next_hand && !view.finished);
  if (!canBetweenHands) {
    cleanupBetweenHands(root);
  }

  const phaseKey = `${me}:${st.hand_number || 0}:${view.phase}:${st.current_show?.owner || ''}:${st.current_show?.is_crib ? 'c' : 'h'}:${st.current_show?.claimed_points ?? ''}`;
  const versionChanged = cState.lastVersion !== view.version;
  const prevPositions = !ctx.newGame && versionChanged ? captureCardPositions(root) : new Map();

  if (ctx.newGame || phaseKey !== cState.lastPhaseKey) {
    cState.lastPhaseKey = phaseKey;
    cState.selectedCribIds.clear();
    cState.claimedPoints = 0;
    cState.activeComboKey = null;
    if (ctx.newGame) cState.autoAdvancedKey = '';
  }
  cState.lastVersion = view.version;

  // Prune any selected crib ids no longer in hand
  const handIdSet = new Set(handRaw.map((c) => c.id));
  for (const id of [...cState.selectedCribIds]) {
    if (!handIdSet.has(id)) cState.selectedCribIds.delete(id);
  }

  const tracks = Array.isArray(st.tracks) && st.tracks.length
    ? st.tracks.map((t, idx) => ({
        teamId: t.team_id,
        members: t.members || t.seats || [],
        label: (t.members || t.seats || []).map((sid) => seatName(seats, sid)).join(' & ') || t.team_id,
        frontPeg: t.front_peg ?? t.score ?? 0,
        backPeg: t.back_peg ?? 0,
        skunkStatus: t.skunk_status || 'none',
        color: PEG_PALETTES[idx % PEG_PALETTES.length].dot,
      }))
    : Object.entries(view.scores || {}).map(([key, score], idx) => ({
        teamId: key,
        members: [key],
        label: seatName(seats, key),
        frontPeg: score,
        backPeg: 0,
        skunkStatus: 'none',
        color: PEG_PALETTES[idx % PEG_PALETTES.length].dot,
      }));

  const pegColorFor = (sid) => {
    const found = tracks.find((t) => t.members.includes(sid));
    return found ? found.color : PEG_PALETTES[0].dot;
  };

  const sendLocked = (container, payload) => {
    clearShowTimers(cState);
    lockActionButtons(container);
    sendAction(payload);
  };

  const buildPegTallyPad = () => {
    const rawTracks = st.tracks || [];
    const columns = rawTracks.map((t) => ({
      id: t.team_id,
      title: (t.members || []).map((sid) => cleanSeatLabel(seats, sid, me)).join(' / '),
      isSelf: (t.members || []).includes(me),
      isWinner: st.winner_team === t.team_id,
    }));
    const events = st.recent_peg_events || [];
    const lastIdxByTeam = new Map();
    events.forEach((ev, idx) => lastIdxByTeam.set(ev.team_id, idx));

    // Pack peg events cleanly into shared rows instead of sparse single-cell zigzag rows
    const rows = [];
    let currentCells = {};
    events.forEach((ev, idx) => {
      let note = String(ev.reason || '').replace(/\s*\(?(?:claimed\s*)?\+\d+\)?$/, '');
      const apIdx = note.indexOf("'s ");
      if (apIdx >= 0) {
        const tail = note.slice(apIdx + 3);
        note = tail.charAt(0).toUpperCase() + tail.slice(1);
      }
      if (currentCells[ev.team_id]) {
        rows.push({ cells: currentCells });
        currentCells = {};
      }
      currentCells[ev.team_id] = {
        cumulative: ev.to_score,
        note,
        isCrossedOff: lastIdxByTeam.get(ev.team_id) !== idx,
        isWinnerScore: st.winner_team === ev.team_id && lastIdxByTeam.get(ev.team_id) === idx,
      };
    });
    if (Object.keys(currentCells).length) rows.push({ cells: currentCells });
    return renderPaperScorePad({ columns, rows });
  };

  const openTally = () => openPaperPadOverlay(buildPegTallyPad(), ctx.previousGames);
  ctx.setScoreSheet?.(openTally);

  const rosterKey = JSON.stringify([me, orderedSeats]);
  const sc = mountTableScaffold(root, 'cribbage', ({ parlor, dock }) => {
    const tableWrap = document.createElement('div');
    tableWrap.className = 'crib-table';

    const board = document.createElement('div');
    board.className = 'crib-walnut';
    board.setAttribute('role', 'button');
    board.setAttribute('tabindex', '0');
    board.setAttribute('aria-label', 'Open cribbage peg tally');
    board.title = 'Tap board to view peg tally';

    const p = parlor({
      seats,
      orderedSeatIds: orderedSeats,
      mySeatId: me,
      onlineSeatIds,
      video,
      uniformLayout: 'wings',
      extraClass: 'crib-parlor',
    });
    const d = dock({
      mySeatId: me,
      myName: seatName(seats, me),
      video,
      prefs,
      externalSelfSlot: true,
      extraClass: 'crib-dock',
    });
    if (p.seatsGrid) {
      p.seatsGrid.classList.add('crib-seats');
      p.seatsGrid.dataset.seats = String(orderedSeats.length);
      p.seatsGrid.append(d.selfSlot);
    }
    tableWrap.dataset.seats = String(orderedSeats.length);
    tableWrap.append(board, p.table, d.dock);

    const shell = {
      nodes: [tableWrap],
      anchor: tableWrap,
      tableWrap,
      board,
      boardState: null,
      parlor: p,
      dock: d,
      latest: null,
    };
    board.onclick = () => shell.latest?.openTally?.();
    board.onkeydown = (e) => {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        shell.latest?.openTally?.();
      }
    };
    return shell;
  }, { key: rosterKey, reset: Boolean(ctx.newGame) });

  sc.latest = { openTally };

  // Persistent curved birch/walnut SVG Cribbage board with 3D metallic-collar leapfrog pegs
  const neededTracks = Math.max(2, Math.min(4, tracks.length || 2));
  if (!sc.boardState || sc.boardState.count !== neededTracks || sc.boardState.target !== target) {
    sc.boardState = mountCurvedBoard(sc.board, tracks, target, seats);
  } else {
    syncCurvedBoard(sc.board, sc.boardState, tracks, target, seats, { animate: !ctx.newGame });
  }

  const centerEl = document.createElement('div');
  centerEl.className = 'crib-center';
  let pendingBetweenMount = null;
  let discardCountEl = null;
  let discardBtnEl = null;
  let discardCribOwner = '';
  const discardNeed = legal.required_discards || (orderedSeats.length === 2 ? 2 : 1);

  const renderCutSpread = ({ heading, hint, actionName, enabled, cuts = [] }) => {
    const stage = document.createElement('div');
    stage.className = 'crib-cut-stage';

    if (cuts.length) {
      const cutRow = document.createElement('div');
      cutRow.className = 'fch-row crib-cut-revealed';
      for (const rec of cuts) {
        const slot = document.createElement('div');
        slot.className = 'fch-trick-slot';
        slot.append(renderCardEl(rec.card, { compact: true }));
        const who = document.createElement('span');
        who.className = 'fch-felt-label';
        const label = rec.seat === me ? 'You' : seatName(seats, rec.seat);
        who.textContent = label;
        applyPlayerNameSizing(who, label);
        slot.append(who);
        cutRow.append(slot);
      }
      stage.append(cutRow);
    }

    const head = document.createElement('div');
    head.className = 'crib-cut-head';
    const h = document.createElement('h3');
    h.className = 'crib-cut-title';
    h.textContent = heading;
    head.append(h);
    if (hint) {
      const sub = document.createElement('p');
      sub.className = 'crib-cut-sub';
      sub.textContent = hint;
      head.append(sub);
    }
    stage.append(head);

    const spread = document.createElement('div');
    spread.className = 'crib-cut-spread' + (enabled ? ' is-interactive' : ' is-waiting');
    spread.setAttribute('role', 'group');
    spread.setAttribute('aria-label', heading);

    const slices = 11;
    const expectedDeckCount = actionName === 'cut_starter'
      ? Math.max(1, 52 - (orderedSeats.length * (orderedSeats.length === 2 ? 6 : 5) + (orderedSeats.length === 3 ? 1 : 0)))
      : 52;
    const maxDeckCount = Math.max(1, st.deck_count > 0 ? Math.min(st.deck_count, expectedDeckCount) : expectedDeckCount);
    const maxCutIndex = Math.max(0, maxDeckCount - 1);
    const mid = (slices - 1) / 2;

    for (let i = 0; i < slices; i += 1) {
      const norm = mid > 0 ? (i - mid) / mid : 0;
      const tilt = (norm * 14).toFixed(2);
      const arc = (norm * norm * 12).toFixed(2);
      const rawIdx = maxCutIndex === 0 ? 0 : Math.round(((i + 1) * maxCutIndex) / (slices + 1));
      const cutIndex = Math.min(maxCutIndex, Math.max(0, rawIdx));

      const sliceBtn = document.createElement('button');
      sliceBtn.type = 'button';
      sliceBtn.className = 'crib-cut-slice';
      sliceBtn.style.setProperty('--cut-tilt', `${tilt}deg`);
      sliceBtn.style.setProperty('--cut-arc', `${arc}px`);
      sliceBtn.style.setProperty('--cut-z', String(i + 1));
      sliceBtn.dataset.action = actionName;
      sliceBtn.dataset.cutIndex = String(cutIndex);
      sliceBtn.disabled = !enabled;
      sliceBtn.setAttribute('aria-label', enabled ? `${heading} — cut deck at card ${i + 1} of ${slices}` : `${heading} deck`);
      sliceBtn.append(renderCardEl(null, { back: true, compact: true }));
      if (enabled) {
        sliceBtn.onclick = () => sendLocked(spread, { action: actionName, index: cutIndex });
      }
      spread.append(sliceBtn);
    }

    stage.append(spread);
    return stage;
  };

  if (view.phase === 'cut_for_dealer') {
    const cuts = (st.current_cuts && st.current_cuts.length) ? st.current_cuts : (st.last_cut_result || []);
    centerEl.append(renderCutSpread({
      heading: 'Cut for first deal',
      hint: myTurn ? 'Tap anywhere in the deck · low card deals' : 'Waiting for the table to cut',
      actionName: 'cut_for_dealer',
      enabled: myTurn,
      cuts,
    }));
    if (!myTurn) {
      showTableToast(root, 'Waiting for dealer cut', {
        key: `crib:cutwait:${st.hand_number || 1}`,
        duration: 3400,
      });
    }
  } else if (view.phase === 'discard_to_crib') {
    if ((st.hand_number || 1) === 1 && Array.isArray(st.last_cut_result) && st.last_cut_result.length) {
      const pieces = st.last_cut_result.map((rec) => {
        const who = rec.seat === me ? 'You' : cleanSeatLabel(seats, rec.seat, me);
        return `${who} ${cardShortLabel(rec.card)}`;
      });
      const dealerName = st.dealer === me ? 'You deal' : `${cleanSeatLabel(seats, st.dealer, me)} deals`;
      showTableToast(root, dealerName, {
        key: `crib:cutres:${st.hand_number || 1}:${pieces.join(',')}`,
        detail: `Cut: ${pieces.join(' · ')}`,
        duration: 4400,
      });
    }

    const need = discardNeed;
    const cribOwner = st.dealer === me ? 'Your Crib' : `${possessive(seatName(seats, st.dealer))} Crib`;
    discardCribOwner = cribOwner;
    if (myTurn) {
      const well = document.createElement('div');
      well.className = 'fch-panel bid-well';
      const head = document.createElement('div');
      head.className = 'bid-well-head';
      const title = document.createElement('h3');
      title.textContent = `Build ${cribOwner}`;
      const countSpan = document.createElement('span');
      countSpan.className = 'muted';
      countSpan.textContent = `${cState.selectedCribIds.size}/${need}`;
      discardCountEl = countSpan;
      head.append(title, countSpan);
      well.append(head);

      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn primary';
      b.style.width = '100%';
      b.disabled = cState.selectedCribIds.size !== need;
      b.textContent = `Send ${cState.selectedCribIds.size}/${need} to ${cribOwner}`;
      b.onclick = () => {
        if (cState.selectedCribIds.size !== need) return;
        const ids = [...cState.selectedCribIds];
        cState.selectedCribIds.clear();
        sendLocked(b, { action: 'discard_to_crib', card_ids: ids });
      };
      discardBtnEl = b;
      well.append(b);
      centerEl.append(well);
    } else {
      showTableToast(root, 'Waiting for others to discard to crib', {
        key: `crib:discwait:${st.hand_number || 1}`,
        duration: 3400,
      });
    }
  } else if (view.phase === 'cut_starter') {
    centerEl.append(renderCutSpread({
      heading: 'Cut the starter card',
      hint: myTurn ? 'Tap anywhere in the deck to cut' : 'Waiting for starter cut',
      actionName: 'cut_starter',
      enabled: myTurn,
    }));
    if (!myTurn) {
      showTableToast(root, 'Waiting for starter cut', {
        key: `crib:starterwait:${st.hand_number || 1}`,
        duration: 3400,
      });
    }
  } else if (view.phase === 'pegging') {
    const pegRow = document.createElement('div');
    pegRow.className = 'fch-row crib-peg-row';

    // Starter physically ON TOP of Stock Deck
    const stockSlot = document.createElement('div');
    stockSlot.className = 'fch-trick-slot crib-stock-slot';
    const stack = document.createElement('div');
    stack.className = 'crib-stock-stack';
    stack.append(renderCardEl(null, { back: true, compact: true }));
    if (st.starter) {
      const topStarter = renderCardEl(st.starter, { compact: true });
      topStarter.classList.add('starter-top');
      stack.append(topStarter);
    }
    stockSlot.append(stack);
    const sLbl = document.createElement('span');
    sLbl.className = 'crib-side-label';
    sLbl.textContent = st.starter ? 'Starter' : 'Stock';
    if (st.his_heels_event) {
      const heelsDealer = st.his_heels_event.dealer === me ? 'You' : seatName(seats, st.his_heels_event.dealer);
      showTableToast(root, `His Heels +${st.his_heels_event.points}`, {
        key: `crib:heels:${st.hand_number || 1}`,
        detail: heelsDealer,
        tone: 'warning',
        duration: 4200,
      });
    }
    stockSlot.append(sLbl);
    pegRow.append(stockSlot);

    // Owner-offset played pegging stream (connected last-sequence residue after 31 / Go until next lead)
    const streamCol = document.createElement('div');
    streamCol.className = 'crib-stream-col';
    const stream = document.createElement('div');
    stream.className = 'crib-peg-stream';
    const pile = st.pegging_pile || [];
    const residue = !pile.length && st.last_pegging_sequence?.plays?.length ? st.last_pegging_sequence : null;
    let countValue = st.running_count ?? 0;
    let countCallout = '';

    if (pile.length) {
      pile.forEach((item, idx) => {
        const wrap = document.createElement('div');
        wrap.className = 'peg-card-wrap ' + (item.seat === me ? 'mine' : 'opp');
        wrap.style.setProperty('--peg-tilt', `${PEG_CARD_TILTS[idx % PEG_CARD_TILTS.length]}deg`);
        wrap.append(renderCardEl(item.card, { compact: true }));
        stream.append(wrap);
      });
      const lastPlay = Array.isArray(st.pegging_log) ? st.pegging_log[st.pegging_log.length - 1] : null;
      if (lastPlay && lastPlay.points_scored > 0) {
        countCallout = formatPeggingCallout(lastPlay.reasons, lastPlay.points_scored);
      }
    } else if (residue) {
      stream.classList.add('is-residue');
      residue.plays.forEach((item, idx) => {
        const wrap = document.createElement('div');
        wrap.className = 'peg-card-wrap ' + (item.seat === me ? 'mine' : 'opp');
        wrap.style.setProperty('--peg-tilt', `${PEG_CARD_TILTS[idx % PEG_CARD_TILTS.length]}deg`);
        wrap.append(renderCardEl(item.card, { compact: true }));
        stream.append(wrap);
      });
      countValue = residue.count ?? 0;
      countCallout = formatPeggingCallout(residue.reasons, residue.points || 0);

      const traceText = formatResidueTrace(residue, seats, me);
      if (traceText) {
        const trace = document.createElement('div');
        trace.className = 'crib-trace';
        trace.textContent = traceText;
        streamCol.append(stream, trace);
      } else {
        streamCol.append(stream);
      }

      const who = residue.winner_seat === me ? 'You' : seatName(seats, residue.winner_seat);
      const detail = countCallout || `Count ${residue.count}`;
      showTableToast(root, `${who} · ${detail}`, {
        key: `crib:res:${st.hand_number || 1}:${residue.winner_seat}:${residue.count}:${residue.plays.length}`,
        duration: 3200,
      });
    } else if (myTurn) {
      showTableToast(root, 'Lead any card', {
        key: `crib:lead:${st.hand_number || 1}:${st.running_count ?? 0}`,
        duration: 2800,
      });
    }
    if (!stream.parentNode) streamCol.append(stream);
    pegRow.append(streamCol);

    // Brand's airy felt-integrated serif Count typography (no heavy dark box!)
    const countEl = document.createElement('div');
    countEl.className = 'crib-count-felt' + (countCallout ? ' is-scored' : '');
    countEl.setAttribute('aria-label', countCallout ? `Count ${countValue}, ${countCallout}` : `Count ${countValue}`);
    const countLabel = document.createElement('span');
    countLabel.className = 'crib-count-label';
    countLabel.textContent = 'Count';
    const countNum = document.createElement('strong');
    countNum.className = 'crib-count-num';
    countNum.textContent = String(countValue);
    const countNote = document.createElement('em');
    countNote.className = 'crib-count-note';
    countNote.textContent = countCallout;
    countEl.append(countLabel, countNum, countNote);
    pegRow.append(countEl);

    centerEl.append(pegRow);

    if (legal.can_go) {
      const goBtn = document.createElement('button');
      goBtn.type = 'button';
      goBtn.className = 'btn primary';
      goBtn.textContent = 'Say Go';
      goBtn.onclick = () => sendLocked(goBtn, { action: 'go' });
      centerEl.append(goBtn);
    }
  } else if (view.phase === 'show') {
    const stage = document.createElement('div');
    stage.className = 'crib-show-stage';
    const isCountAloud = st.rules?.scoring_mode === 'count_aloud';
    const scoredShows = st.scored_shows || [];
    const cur = st.current_show;

    // Previously counted hands stay calmly visible above the live hand (Brand 3-row Show flow)
    if (scoredShows.length) {
      const pastList = document.createElement('div');
      pastList.className = 'crib-show-list is-settled';
      scoredShows.forEach((entry, idx) => {
        let claimMeta = '';
        if (entry.claimed_points != null) {
          if (entry.muggins_points > 0 && entry.muggins_by) {
            claimMeta = `Claimed ${entry.claimed_points} · Muggins by ${cleanSeatLabel(seats, entry.muggins_by, me)} (+${entry.muggins_points})`;
          } else if (entry.claimed_points !== entry.awarded_points) {
            claimMeta = `Claimed ${entry.claimed_points} · Scored ${entry.awarded_points}`;
          } else {
            claimMeta = `Claimed ${entry.claimed_points} · Accepted`;
          }
        }
        const { row } = renderShowRow({
          ownerSeat: entry.owner,
          isCrib: Boolean(entry.is_crib),
          cards: entry.cards,
          starter: entry.starter || st.starter,
          awardedPoints: entry.awarded_points,
          rawItems: entry.score?.items || [],
          showKey: `past:${idx}:${entry.owner}:${entry.is_crib ? 'c' : 'h'}`,
          seats,
          me,
          cState,
          compact: true,
          isLive: false,
          hideAutoScore: false,
          claimMetaText: claimMeta,
        });
        pastList.append(row);
      });
      stage.append(pastList);
    }

    if (cur) {
      const slotAdvanceKey = `${st.hand_number || 0}:${cur.owner}:${cur.is_crib ? 'c' : 'h'}:${view.version}`;
      const canAutoAdvance = !isCountAloud
        && myTurn
        && Boolean(legal.can_advance_show)
        && cState.autoAdvancedKey !== slotAdvanceKey;

      let advBtn = null;
      const triggerAutoAdvance = canAutoAdvance
        ? () => {
            if (cState.autoAdvancedKey === slotAdvanceKey) return;
            cState.autoAdvancedKey = slotAdvanceKey;
            if (advBtn?.isConnected) sendLocked(advBtn, { action: 'advance_show' });
            else sendAction({ action: 'advance_show' });
          }
        : null;

      const liveItems = !isCountAloud && st.starter && cur.cards?.length
        ? computeCribbageShowItems(cur.cards, st.starter, Boolean(cur.is_crib))
        : [];

      const { row: liveRow, breakdown: liveBreakdown } = renderShowRow({
        ownerSeat: cur.owner,
        isCrib: Boolean(cur.is_crib),
        cards: cur.cards,
        starter: st.starter,
        awardedPoints: null,
        rawItems: liveItems,
        showKey: `show:${cur.owner}:${cur.is_crib ? 'c' : 'h'}`,
        seats,
        me,
        cState,
        compact: scoredShows.length >= 2,
        isLive: true,
        hideAutoScore: isCountAloud,
        autoAdvanceFn: triggerAutoAdvance,
      });
      stage.append(liveRow);

      // CountAloud claim status: announce as unobtrusive toast instead of persistent banner
      if (cur.claimed_points != null) {
        const who = cur.owner === me ? 'You' : seatName(seats, cur.owner);
        const pts = cur.claimed_points;
        showTableToast(root, `${who} claimed ${pts} ${pts === 1 ? 'point' : 'points'}`, {
          key: `crib:claim:${st.hand_number || 1}:${cur.owner}:${cur.is_crib ? 'c' : 'h'}:${pts}`,
          detail: cur.is_crib ? 'For the crib' : 'For this hand',
          duration: 4000,
        });
      }

      if (legal.can_claim_count) {
        const form = document.createElement('form');
        form.className = 'fch-row crib-claim-controls';
        const inp = document.createElement('input');
        inp.type = 'number';
        inp.inputMode = 'numeric';
        inp.className = 'crib-claim-input';
        inp.min = '0';
        inp.max = '29';
        inp.value = String(cState.claimedPoints);
        inp.setAttribute('aria-label', 'Claimed hand points (0 to 29)');
        inp.oninput = () => {
          const parsed = Number.parseInt(inp.value, 10);
          cState.claimedPoints = Number.isNaN(parsed) ? 0 : Math.max(0, Math.min(29, parsed));
        };
        const btn = document.createElement('button');
        btn.type = 'submit';
        btn.className = 'btn primary';
        btn.textContent = 'Claim Points';
        form.onsubmit = (e) => {
          e.preventDefault();
          if (form.getAttribute('aria-busy') === 'true' || !form.isConnected) return;
          const parsed = Number.parseInt(inp.value, 10);
          const pts = Number.isNaN(parsed) ? 0 : Math.max(0, Math.min(29, parsed));
          cState.claimedPoints = pts;
          sendLocked(form, { action: 'claim_count', points: pts });
        };
        form.append(inp, btn);
        stage.append(form);
      } else if (legal.can_accept_count || legal.can_muggins) {
        const row = document.createElement('div');
        row.className = 'fch-row crib-claim-controls';
        if (legal.can_accept_count) {
          const acc = document.createElement('button');
          acc.type = 'button';
          acc.className = 'btn primary';
          acc.textContent = `Accept ${cur?.claimed_points ?? 0}`;
          acc.onclick = () => sendLocked(row, { action: 'accept_count' });
          row.append(acc);
        }
        if (legal.can_muggins) {
          const mug = document.createElement('button');
          mug.type = 'button';
          mug.className = 'btn';
          mug.textContent = 'Muggins!';
          mug.onclick = () => sendLocked(row, { action: 'muggins' });
          row.append(mug);
        }
        stage.append(row);
      } else if (legal.can_advance_show) {
        advBtn = document.createElement('button');
        advBtn.type = 'button';
        advBtn.className = 'btn primary crib-show-advance';
        const pts = liveBreakdown?.total ?? 0;
        advBtn.textContent = pts > 0 ? `Peg +${pts}` : 'Continue';
        advBtn.onclick = () => {
          cState.autoAdvancedKey = slotAdvanceKey;
          sendLocked(advBtn, { action: 'advance_show' });
        };
        stage.append(advBtn);
      }
    }
    centerEl.append(stage);
  } else if (isSummaryPhase) {
    const feltSummary = document.createElement('div');
    feltSummary.className = 'crib-felt-summary';
    const scoredShows = st.scored_shows || [];
    if (view.finished && st.winner_team) {
      const winTrack = (st.tracks || []).find((t) => t.team_id === st.winner_team);
      const winMemberNames = winTrack?.members?.length
        ? winTrack.members.map((sid) => cleanSeatLabel(seats, sid, me))
        : [st.winner_team];
      const winScore = winTrack?.front_peg ?? winTrack?.score ?? target;
      const skunkTrack = (st.tracks || []).find((t) => t.skunk_status === 'double_skunk')
        || (st.tracks || []).find((t) => t.skunk_status === 'skunk');
      const skunkLabel = skunkTrack?.skunk_status === 'double_skunk'
        ? ' · Double Skunk'
        : (skunkTrack?.skunk_status === 'skunk' ? ' · Skunk' : '');
      const banner = document.createElement('div');
      banner.className = 'crib-winner-banner';
      banner.innerHTML = `<div class="crib-winner-head"><span>${playerNameGroupHtml(winMemberNames, escapeHtml, ' & ')} won${escapeHtml(skunkLabel)}</span><strong>${winScore}</strong></div>`;
      if (!scoredShows.length) {
        const lastWinEv = [...(st.recent_peg_events || [])].reverse().find((ev) => ev.team_id === st.winner_team);
        const pegOutText = st.his_heels_event
          ? `Pegged out — His Heels (+${st.his_heels_event.points})`
          : (lastWinEv?.reason ? `Pegged out — ${lastWinEv.reason}` : (view.summary || 'Pegged out before the Show'));
        const sub = document.createElement('div');
        sub.className = 'crib-felt-breakdown';
        sub.textContent = pegOutText;
        banner.append(sub);
      }
      feltSummary.append(banner);
    }

    if (scoredShows.length) {
      const showList = document.createElement('div');
      showList.className = 'crib-show-list';
      scoredShows.forEach((entry, idx) => {
        let claimMeta = '';
        if (entry.claimed_points != null) {
          if (entry.muggins_points > 0 && entry.muggins_by) {
            claimMeta = `Claimed ${entry.claimed_points} · Muggins by ${cleanSeatLabel(seats, entry.muggins_by, me)} (+${entry.muggins_points})`;
          } else if (entry.claimed_points !== entry.awarded_points) {
            claimMeta = `Claimed ${entry.claimed_points} · Scored ${entry.awarded_points}`;
          } else {
            claimMeta = `Claimed ${entry.claimed_points} · Accepted`;
          }
        }
        const { row } = renderShowRow({
          ownerSeat: entry.owner,
          isCrib: Boolean(entry.is_crib),
          cards: entry.cards,
          starter: entry.starter || st.starter,
          awardedPoints: entry.awarded_points,
          rawItems: entry.score?.items || [],
          showKey: `sum:${idx}:${entry.owner}:${entry.is_crib ? 'c' : 'h'}`,
          seats,
          me,
          cState,
          compact: true,
          isLive: false,
          hideAutoScore: false,
          claimMetaText: claimMeta,
        });
        showList.append(row);
      });
      feltSummary.append(showList);
    }

    centerEl.append(feltSummary);
    if (canBetweenHands) {
      const dealerIdx = orderedSeats.indexOf(st.dealer);
      const nextDealerId = orderedSeats.length
        ? orderedSeats[(dealerIdx >= 0 ? dealerIdx + 1 : 0) % orderedSeats.length]
        : me;
      const nextName = cleanSeatLabel(seats, nextDealerId, me);
      const nextHandNum = (st.hand_number || 1) + 1;
      const nextLabel = nextDealerId === me
        ? `You deal Hand ${nextHandNum}`
        : `${nextName} deals Hand ${nextHandNum}`;
      const onlineSet = new Set(onlineSeatIds || []);
      const shouldLeadAdvance = !ctx.video || nextDealerId === me || !onlineSet.has(nextDealerId);
      pendingBetweenMount = () => {
        const betweenCtrl = mountBetweenHands(centerEl, {
          root,
          transitionKey: `crib:h${st.hand_number || 1}:v${view.version}`,
          nextLabel,
          shufflingLabel: `Shuffling · ${nextLabel}`,
          settleMs: 5200,
          readSurface: feltSummary,
          shouldLeadAdvance,
          onAdvance: () => {
            clearShowTimers(cState);
            sendAction({ action: 'next_hand' });
          },
        });
        feltSummary.addEventListener('click', (e) => {
          if (e.target.closest?.('.crib-combo-chip')) {
            betweenCtrl.extend(2800);
          }
        });
      };
    } else {
      replayOnTable(centerEl, view, ctx);
      if (view.finished) {
        cState.visitCtrl = mountWhileWeVisit(centerEl, { compact: true, showToggle: true });
      }
    }
  }

  // Calm human turn labels (Brand's "• Your turn" / "• Grandpa leads" voice, never screaming ALL-CAPS)
  const pegPileEmpty = view.phase === 'pegging' && !(st.pegging_pile?.length);
  const peerTurnLabel = (seat) => {
    const label = cleanSeatLabel(seats, seat.id, me);
    if (view.phase === 'pegging') return pegPileEmpty ? `${label} leads` : `${possessive(label)} turn`;
    if (view.phase === 'discard_to_crib') return 'To crib';
    if (view.phase === 'cut_for_dealer') return 'Cutting';
    if (view.phase === 'cut_starter') return 'Cuts starter';
    if (view.phase === 'show') return 'Counting';
    return `${possessive(label)} turn`;
  };
  const selfTurnLabel = (() => {
    if (view.phase === 'pegging') return pegPileEmpty ? 'Your lead' : 'Your turn';
    if (view.phase === 'discard_to_crib') return 'To crib';
    if (view.phase === 'cut_for_dealer') return 'Your cut';
    if (view.phase === 'cut_starter') return 'Cut starter';
    if (view.phase === 'show') return legal.can_accept_count ? 'Check count' : 'Your count';
    return 'Your turn';
  })();

  sc.parlor.arenaCenter.replaceChildren(centerEl);
  pendingBetweenMount?.();
  sc.parlor.patchOpponents({
    seats,
    orderedSeatIds: orderedSeats,
    mySeatId: me,
    onlineSeatIds,
    video,
    seatProps: (seat) => {
      const isDealer = st.dealer === seat.id;
      const cribNote = isDealer && st.crib_count > 0 ? `Crib (${st.crib_count})` : '';
      return {
        isTurn: !view.finished && !isSummaryPhase && activeSeats.includes(seat.id),
        turnLabel: peerTurnLabel(seat),
        isDealer,
        pegDotColor: pegColorFor(seat.id),
        statText: '',
        cardCount: handCounts[seat.id] ?? 0,
        calloutText: cribNote || (view.phase === 'discard_to_crib' && discardedMap[seat.id] ? 'Ready' : ''),
        calloutKind: cribNote ? 'brass' : 'subtle',
      };
    },
  });

  // Bottom Player Dock: Hand-Focus elevation + unified lighter-face Play tab across pegging & discard
  const isDiscard = view.phase === 'discard_to_crib' && myTurn;
  const isPeg = view.phase === 'pegging' && myTurn;
  const pegPlayableSet = new Set(isPeg ? (legal.playable_card_ids || []) : []);
  const discardPlayableSet = new Set(isDiscard ? handRaw.map((c) => c.id) : []);

  const choice = isPeg
    ? createCardChoice(root, view, ctx, handRaw, pegPlayableSet, { showFallbackButton: false })
    : null;

  let fanEl = null;
  const syncCribDiscardInPlace = () => {
    if (!isDiscard) return;
    const full = discardNeed > 1 && cState.selectedCribIds.size >= discardNeed;
    if (fanEl) {
      for (const btn of fanEl.querySelectorAll('.fch-card[data-card]')) {
        const cid = Number(btn.dataset.card);
        const sel = cState.selectedCribIds.has(cid);
        const canTap = sel || !full;
        btn.classList.toggle('selected', sel);
        btn.classList.toggle('playable', canTap);
        btn.disabled = !canTap;
        btn.closest('.fch-fan-slot')?.classList.toggle('is-selected', sel);
        btn.setAttribute('aria-pressed', String(sel));
      }
    }
    if (discardCountEl) discardCountEl.textContent = `${cState.selectedCribIds.size}/${discardNeed}`;
    if (discardBtnEl) {
      discardBtnEl.disabled = cState.selectedCribIds.size !== discardNeed;
      discardBtnEl.textContent = `Send ${cState.selectedCribIds.size}/${discardNeed} to ${discardCribOwner}`;
    }
  };

  fanEl = !isSummaryPhase && orderedHand.length
    ? renderHeldFan(orderedHand, {
        prefs,
        playableIds: isDiscard ? discardPlayableSet : (isPeg ? pegPlayableSet : new Set()),
        selectedIds: isDiscard ? cState.selectedCribIds : (choice ? choice.selectedIds : null),
        dimNonPlayable: false,
        handFocus: true,
        choice: isPeg ? choice : null,
        onCardClick: isDiscard
          ? (card) => {
              if (cState.selectedCribIds.has(card.id)) {
                cState.selectedCribIds.delete(card.id);
              } else if (cState.selectedCribIds.size < discardNeed) {
                cState.selectedCribIds.add(card.id);
              } else if (discardNeed === 1) {
                cState.selectedCribIds.clear();
                cState.selectedCribIds.add(card.id);
              } else {
                return;
              }
              syncCribDiscardInPlace();
            }
          : null,
      })
    : null;

  if (fanEl && isDiscard) {
    fanEl.classList.add('crib-discard-fan');
  }

  if (isDiscard) {
    syncCribDiscardInPlace();
    bindRootClear(root, () => {
      if (!cState.selectedCribIds.size) return false;
      cState.selectedCribIds.clear();
      syncCribDiscardInPlace();
      return true;
    });
  } else if (view.phase === 'show' || isSummaryPhase) {
    bindRootClear(root, () => {
      if (!cState.activeComboKey) return false;
      cState.activeComboKey = null;
      let cleared = false;
      for (const fn of cState.comboClearers) {
        if (fn()) cleared = true;
      }
      return cleared;
    });
  } else if (!isPeg || !choice || !fanEl || pegPlayableSet.size === 0) {
    bindRootClear(root, () => false);
  }

  let selfCompanionEl = null;
  if (st.dealer === me && st.crib_count > 0) {
    const crib = document.createElement('div');
    crib.className = 'fch-trick-slot crib-self-crib';
    crib.append(renderCardEl(null, { back: true, compact: true }));
    const lbl = document.createElement('span');
    lbl.className = 'crib-side-label';
    lbl.textContent = `Crib (${st.crib_count})`;
    crib.append(lbl);
    selfCompanionEl = crib;
  }

  sc.dock.patchDock({
    mySeatId: me,
    myName: seatName(seats, me),
    video,
    isTurn: myTurn,
    turnLabel: selfTurnLabel,
    isDealer: st.dealer === me,
    pegDotColor: pegColorFor(me),
    statText: '',
    calloutText: st.dealer === me && !(st.crib_count > 0) ? 'Your crib' : '',
    calloutKind: 'subtle',
    selfCompanionEl,
    fanEl,
    utilityEl: null,
    prefs,
  });

  if (prevPositions.size > 0 && view.phase === 'pegging') {
    for (const el of root.querySelectorAll('.crib-peg-stream .fch-card[data-card]')) {
      const from = prevPositions.get(String(el.dataset.card));
      if (from) animateCardFlight(el, from, { duration: 300 });
    }
    if (fanEl) animateHandReflow(fanEl, prevPositions, { duration: 240 });
  }
}
