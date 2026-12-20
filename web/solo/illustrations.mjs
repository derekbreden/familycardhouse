import { face, deckDefs, back } from '../../docs/studies/pitch/deck.mjs';

const card = (rank, suit) => face({face: {rank, suit}});
const jack = card('jack', 'diamonds'), queen = card('queen', 'hearts');
const ace = card('ace', 'spades'), three = card('three', 'hearts');
const seven = card('seven', 'spades');
const king = card('king', 'clubs');
const aceRed = card('ace', 'hearts');

function fan(cards, spread) {
  return cards.map((item, i) =>
    `<span style="--tilt:${(i - (cards.length - 1) / 2) * spread}deg">${item}</span>`
  ).join('');
}

function pegboard() {
  let holes = '';
  for (const y of [17, 31, 48, 62]) {
    for (let i = 0; i < 15; i++) {
      holes += `<circle cx="${16 + i*12 + Math.floor(i/5)*10}" cy="${y}" r="3.2" fill="#60301c"/>`;
    }
  }
  const peg = (x, y, color) => `<g transform="translate(${x} ${y})">
    <ellipse rx="12" ry="3" cx="7" fill="#552509" opacity=".4"/>
    <path d="M-3 0l-3-33h12L3 0Z" fill="${color}" stroke="#562314" stroke-opacity=".4"/>
    <ellipse cy="-33" rx="6.2" ry="3.3" fill="${color}"/>
    <path d="M-3-29l2 23" stroke="#fff" opacity=".5" stroke-width="2"/>
  </g>`;
  return `<svg viewBox="-4 -42 228 132" aria-hidden="true" class="board">
    <rect width="220" height="86" rx="9" fill="#924526"/>
    <rect width="220" height="79" rx="9" fill="#edb971"/>
    <path d="M7 39h206M75 8v63M145 8v63" stroke="#ae6932"/>
    ${holes}${peg(99,17,'#2f5378')}${peg(123,17,'#2f5378')}
    ${peg(159,48,'#c63327')}${peg(183,48,'#c63327')}
  </svg>`;
}

const art = {
  hand: fan([ace, three, king, jack, seven, queen], 13),
  pitch: fan([three, jack, aceRed], 18),
  wash: Array.from({ length: 11 }, (_, i) =>
    `<span style="--tilt:${i*360/11}deg">${back}</span>`).join(''),
  nerts: fan([aceRed, card('two', 'hearts'), three], 12),
  bridge: fan([ace, king, queen, jack], 16),
  crib: pegboard(),
  tiles: [...'CAT'].map((c, i) => `<span><i>${c}</i><sub>${i ? 1 : 3}</sub></span>`).join(''),
};

document.body.insertAdjacentHTML('afterbegin', deckDefs);
for (const el of document.querySelectorAll('[data-art]')) {
  el.setAttribute('aria-hidden', 'true');
  el.innerHTML = art[el.dataset.art];
}
