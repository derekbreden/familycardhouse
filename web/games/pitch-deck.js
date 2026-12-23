import { portrait, heart, fabric, short, road } from './prints.js';
export { fabric as nertsBack, short as back, road as roadBack };

export const RANK_LABELS = {
  two: '2', three: '3', four: '4', five: '5', six: '6',
  seven: '7', eight: '8', nine: '9', ten: '10',
  jack: 'J', queen: 'Q', king: 'K', ace: 'A',
};


const shapes = {
  hearts: "M20 38C18 33 1 23 1 12A10 10 0 0 1 20 7A10 10 0 0 1 39 12C39 23 22 33 20 38Z",
  diamonds: "M20 0Q27 11 37 20Q27 29 20 40Q13 29 3 20Q13 11 20 0Z",
  spades:
    "M20 0C17 5 1 16 1 24C1 34 13 37 18.5 29Q18 35 12 39H28Q22 35 21.5 29C27 37 39 34 39 24C39 16 23 5 20 0Z",
  clubs:
    "M17 19A10 10 0 1 1 23 19C31 13 40 18 40 26C40 36 26 39 22 30Q22 36 28 39H12Q18 36 18 30C14 39 0 36 0 26C0 18 9 13 17 19Z",
};
export function pip(suit, cls = "") {
  return `<svg aria-hidden="true" class="pip ${cls} ${suit}" viewBox="0 0 40 40"><path fill="currentColor" d="${shapes[suit]}"/></svg>`;
}
function spot(suit, x, y, size, flip = false) {
  return `<path d="${shapes[suit]}" fill="currentColor" transform="translate(${x} ${y}) rotate(${flip ? 180 : 0}) scale(${size / 40}) translate(-20 -20)"/>`;
}

const JESTER_HAT_HIGH_INNER = `<path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/>`;
const JESTER_HAT_LOW_INNER = `<path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linejoin="round" stroke-linecap="round" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" d="M6.3 19.6Q12.0 18.0 17.7 19.6"/><circle cx="3.1" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="12.0" cy="3.5" r="1.55" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="20.9" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/>`;
const JOKER_STAR_HIGH_INNER = `<path fill="currentColor" stroke="none" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>`;
const JOKER_STAR_LOW_INNER = `<path fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>`;

export function jesterHatSvg(high) {
  return high
    ? `<svg class="jester-hat-svg is-high" viewBox="0 0 24 24" aria-hidden="true">${JESTER_HAT_HIGH_INNER}</svg>`
    : `<svg class="jester-hat-svg is-low" viewBox="0 0 24 24" aria-hidden="true">${JESTER_HAT_LOW_INNER}</svg>`;
}

export function jokerStarSvg(high) {
  return high
    ? `<svg class="joker-star-svg is-high" viewBox="0 0 24 24" aria-hidden="true">${JOKER_STAR_HIGH_INNER}</svg>`
    : `<svg class="joker-star-svg is-low" viewBox="0 0 24 24" aria-hidden="true">${JOKER_STAR_LOW_INNER}</svg>`;
}

const ink = "#092f35",
  crimson = "#b53734",
  teal = "#2e7666",
  gold = "#ffc858",
  brassRing = "#d6a442",
  cream = "#fffdf6",
  cheek = "#eea161",
  lowCeladon = "#cddcd5",
  lowCream = "#e9dec6",
  lowRing = "#6c938a";
function jester(high) {
  const outline = ink;
  const trim = high ? gold : lowCream;
  const ring = high ? brassRing : lowRing;
  const a = high ? crimson : teal;
  const b = high ? teal : lowCeladon;
  return `<g transform="translate(58 36) scale(.85)">
  <g stroke="${ring}" fill="none" stroke-linecap="round">
   <circle cx="66" cy="104" r="62" stroke-width="2.1"/><circle cx="66" cy="104" r="57" stroke-width="1.2"/>
   ${Array.from({ length: 30 }, (_, n) => `<path d="M66 48v5" transform="rotate(${n * 12} 66 104)"/>`).join("")}
  </g>
  <g stroke="${outline}" stroke-linecap="round" stroke-linejoin="round" stroke-width="2.8">
    <path fill="${a}" d="M35 75Q23 37 1 53Q4 19 50 26Q77 1 107 12Q91 12 91 53Q131 29 129 85Q109 60 87 84L66 102Z"/>
    <path fill="${b}" d="M53 69Q78 66 93 72C92 14 118 25 121 40C109 3 60 6 53 69ZM35 76Q31 27 5 46Q34 22 49 69Z"/>
    <path fill="${a}" d="M47 106L8 122L29 133L16 159L51 149L65 184L80 150L107 161L100 127L119 108L77 109Z"/>
    <path fill="${b}" d="M47 104L29 133L48 127L65 184L80 129L96 138L84 92Z"/>
    <path fill="${trim}" d="M37 79Q11 91 31 99Q16 113 35 112Q28 127 53 114L69 103L69 81Z"/>
    <path fill="${cream}" d="M43 78L88 68Q96 76 93 87L102 96L93 98Q93 117 74 122Q52 121 47 99Q30 91 43 78Z"/>
    ${high ? `<ellipse cx="75" cy="96" rx="5.5" ry="3.2" fill="${cheek}" opacity="0.52" stroke="none"/>` : ""}
    <path fill="${trim}" d="M32 75Q61 50 98 63L99 73Q62 63 35 84Z"/>
    <path fill="${outline}" d="M74 85Q79 78 87 83L84 86Q79 83 74 85ZM69 101Q76 111 87 99Q79 116 69 101Z"/>
    <path d="M81 89h1m-29-12 1 14m18-23-2-9M43 79q12 0 10 12" fill="none"/>
    ${[
      [4, 53],
      [105, 12],
      [129, 85],
      [8, 122],
      [16, 159],
      [65, 184],
      [107, 161],
      [119, 108],
    ]
      .map(([x, y]) => `<circle cx="${x}" cy="${y}" r="5.2" fill="${trim}"/>`)
      .join("")}
  </g>
  <path fill="${trim}" stroke="${outline}" stroke-width="1.8" stroke-linejoin="round" d="M67 129l7 11-7 11-7-11zM30 2l3 9 9 3-9 3-3 9-3-9-9-3 9-3z"/>
 </g>`;
}

function center({ rank, suit, joker }) {
  if (joker) return jester(joker === "high");
  if (["king", "queen", "jack"].includes(rank)) return portrait(rank, suit);
  if (rank === "ace" && suit === "hearts") {
    return `<g transform="translate(96 126) scale(1.75)">
      <path fill="currentColor" transform="translate(0 -.8) scale(2.04)" d="${heart}"/>
      <path fill="#fff6e1" d="M-14 0 0-11 14 0H10.4V9H3.6V2H-3.6V9H-10.4V0Z"/>
    </g>`;
  }
  if (rank === "ace") return spot(suit, 90, 126, 68);
  const n = Number(RANK_LABELS[rank]);
  const rows = n >= 9 ? [43, 98, 154, 209] : n >= 6 ? [43, 126, 209] : [48, 204];
  let positions = rows.flatMap((y) =>
    n < 4
      ? [[98, y]]
      : [
          [79, y],
          [131, y],
        ],
  );
  if ([3, 5, 9].includes(n)) positions.push([n === 3 ? 98 : 105, 126]);
  if ([7, 8, 10].includes(n)) positions.push([105, n === 10 ? 70.5 : 84]);
  if ([8, 10].includes(n)) positions.push([105, n === 10 ? 181.5 : 168]);
  return positions.map(([x, y]) => spot(suit, x, y, 30, y > 126)).join("");
}

export function face({ face }, { layer, color, fan } = {}) {
  const { rank, suit, joker } = face;
  if (!joker && (!Object.hasOwn(shapes, suit) || !Object.hasOwn(RANK_LABELS, rank))) return '';
  const label = RANK_LABELS[rank];
  const isHigh = joker === "high";
  const index = joker
    ? `<g transform="translate(6 11) scale(1.92)">${isHigh ? JESTER_HAT_HIGH_INNER : JESTER_HAT_LOW_INNER}</g>
    <g transform="translate(10 61) scale(1.58)">${isHigh ? JOKER_STAR_HIGH_INNER : JOKER_STAR_LOW_INNER}</g>
    <text transform="translate(20 151) rotate(-90)" font-size="17.5" letter-spacing="1.5">JOKER</text>`
    : `<text x="29" y="55" font-size="61" ${rank === "ten" ? 'transform="translate(29 0) scale(.70 1) translate(-29 0)"' : ""}>${label}</text>${spot(suit, 29, 84, 42)}`;
  const cls = joker ? (isHigh ? "joker joker-hi" : "joker joker-lo") : suit;
  const ink = color || (joker ? (isHigh ? "#b53734" : "#1e5d52")
    : ["diamonds", "hearts"].includes(suit) ? "#b61d2a" : "#0b2931");
  const shift = fan?.left ? ' transform="translate(-28 0)"' : '';
  const art = layer === 'corner' ? '' : `<g class="pc-art"${shift}>${center(face)}</g>`;
  const inset = fan?.inset ?? 29;
  const corner = fan
    ? `translate(${fan.left ? 180 - inset : inset} 10) scale(${fan.scale}) translate(-29 0)`
    : 'translate(0 2)';
  const foot = fan?.left ? 'translate(30 252) scale(-.51)' : 'rotate(180 90 126) scale(.51)';
  const indices = layer === 'center' ? '' : `<g class="pc-indices" fill="currentColor" text-anchor="middle" font-family="Helvetica Neue,Arial,sans-serif" font-weight="700">
    <g transform="${corner}">${index}</g>
    ${layer === 'corner' ? '' : `<g transform="${foot}">${index}</g>`}
  </g>`;
  return `<svg xmlns="http://www.w3.org/2000/svg" color="${ink}" class="paper ${cls}" viewBox="0 0 180 252" aria-hidden="true">${art}${indices}</svg>`;
}

// The fan shows the scoring threes and the off-jack only in games that use them.
export function pitchFan(rules = {}) {
  const classic = rules.points_mode === 'three';
  const offThree = !classic && rules.points_mode !== 'ten';
  return [
    { rank: classic ? 'two' : 'three', suit: 'hearts' },
    { rank: offThree ? 'three' : 'jack', suit: classic ? 'hearts' : 'diamonds' },
    { rank: 'ace', suit: 'hearts' },
  ].map((card, i) => `<span style="--tilt:${(i-1)*18}deg">${face({ face: card })}</span>`).join('');
}
