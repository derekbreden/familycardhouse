import { ranks } from "./deal.mjs";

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

const ink = "#182b44",
  red = "#bb302d",
  gold = "#e5a636",
  cream = "#fff7e1";
function jester(high) {
  const a = high ? red : ink,
    b = high ? ink : red;
  return `<g transform="translate(58 36) scale(.85)">
  <g stroke="${gold}" fill="none">
   <circle cx="66" cy="104" r="62" stroke-width="2"/><circle cx="66" cy="104" r="57"/>
   ${Array.from({ length: 30 }, (_, n) => `<path d="M66 48v5" transform="rotate(${n * 12} 66 104)"/>`).join("")}
  </g>
  <g stroke="${ink}" stroke-linejoin="round" stroke-width="2.6">
    <path fill="${a}" d="M35 75Q23 37 1 53Q4 19 50 26Q77 1 107 12Q91 12 91 53Q131 29 129 85Q109 60 87 84L66 102Z"/>
    <path fill="${b}" d="M53 69Q78 66 93 72C92 14 118 25 121 40C109 3 60 6 53 69ZM35 76Q31 27 5 46Q34 22 49 69Z"/>
    <path fill="${a}" d="M47 106L8 122L29 133L16 159L51 149L65 184L80 150L107 161L100 127L119 108L77 109Z"/>
    <path fill="${b}" d="M47 104L29 133L48 127L65 184L80 129L96 138L84 92Z"/>
    <path fill="${gold}" d="M37 79Q11 91 31 99Q16 113 35 112Q28 127 53 114L69 103L69 81Z"/>
    <path fill="${cream}" d="M43 78L88 68Q96 76 93 87L102 96L93 98Q93 117 74 122Q52 121 47 99Q30 91 43 78Z"/>
    <path fill="${gold}" d="M32 75Q61 50 98 63L99 73Q62 63 35 84Z"/>
    <path fill="${ink}" d="M74 85Q79 78 87 83L84 86Q79 83 74 85ZM69 101Q76 111 87 99Q79 116 69 101Z"/>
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
      .map(([x, y]) => `<circle cx="${x}" cy="${y}" r="5.2" fill="${gold}"/>`)
      .join("")}
  </g>
  <path fill="${gold}" d="M67 129l7 11-7 11-7-11zM30 2l3 9 9 3-9 3-3 9-3-9-9-3 9-3z"/>
 </g>`;
}

function court(rank, suit) {
  const mantle = suit === "spades" || suit === "clubs" ? ink : red;
  const hat =
    rank === "jack"
      ? `<path fill="${red}" d="M18 35Q-4 16 26 14Q43-2 71 19L68 35Z"/>
   <path fill="${gold}" d="M31 28Q34 9 9 3Q10 15 31 28Z"/>`
      : `<path fill="${gold}" d="M18 32L9 7L30 21L41 3L53 20L72 8L66 32Z"/><path fill="${red}" d="M41 11l5 9-5 6-5-6Z"/>`;
  const half = `<g stroke="${ink}" stroke-width="2.2" stroke-linejoin="round">
   <path fill="${mantle}" d="M1 101V82L33 60L80 78L94 106Z"/>
   <path fill="${gold}" d="M26 35Q3 56 18 62Q6 78 21 78Q6 93 29 91L47 69L47 39Z"/>
   <path fill="${cream}" d="M34 37L63 32L66 46L72 52L65 54Q66 75 49 72L32 62L32 55Q22 51 27 45Z"/>
   <path d="M50 46q6-6 12-2m-7 3h3m-3 13l8-1M24 49l-5 11m10-1-8 14m4 1-3 9" stroke-linecap="round" fill="none"/>
   ${rank === "king" ? `<path fill="${gold}" d="M33 54Q42 67 51 55L63 56L68 62L55 61L64 69L57 85L35 72Z"/>` : ""}
   ${hat}<path fill="${gold}" d="M17 30L68 26V35L17 40Z"/>
   <path stroke-width="4" d="M23 35l39-4" stroke-dasharray="4 3"/>
   <path fill="${gold}" d="M20 97l58-29 4 7-50 28Z"/>
   <path fill="${ink}" d="M4 95l10-9 3 10Z"/>
   <path d="M82 26l4 70M79 51h12" stroke-width="4"/>
   ${rank === "queen" ? `<circle fill="${red}" cx="82" cy="31" r="10"/><circle fill="${gold}" cx="82" cy="31" r="4"/>` : `<path fill="${gold}" d="M82 12L76 32L82 47L88 32Z"/>`}
 </g>`;
  return `<g transform="translate(55 20)"><rect x=".5" y=".5" width="96" height="210" fill="none" stroke="${ink}"/>${half}<g transform="rotate(180 48.5 105)">${half}</g>${spot(suit, 83, 11, 15)}</g>`;
}

function center({ rank, suit, joker }) {
  if (joker) return jester(joker === "high");
  if (["king", "queen", "jack"].includes(rank)) return court(rank, suit);
  if (rank === "ace") return spot(suit, 90, 126, 68);
  const n = Number(ranks[rank]);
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

export function face({ face }) {
  const { rank, suit, joker } = face;
  const label = ranks[rank];
  const index = joker
    ? `<text x="29" y="50" font-size="40" letter-spacing="-2">${joker === "high" ? "HI" : "LO"}</text>
    <path transform="translate(7 59)" fill="${joker === "high" ? "currentColor" : "none"}" stroke="currentColor" stroke-width="3" stroke-linejoin="round" d="M22 2L28 16L43 17L31 27L35 42L22 33L9 42L13 27L1 17L16 16Z"/>
    <text transform="translate(20 151) rotate(-90)" font-size="17.5" letter-spacing="1.5">JOKER</text>`
    : `<text x="29" y="55" font-size="61" ${rank === "ten" ? 'textLength="49" lengthAdjust="spacingAndGlyphs"' : ""}>${label}</text>${spot(suit, 29, 84, 42)}`;
  return `<svg class="paper ${suit || "joker"}" viewBox="0 0 180 252" aria-hidden="true">
   ${center(face)}
   <g fill="currentColor" text-anchor="middle" font-family="Helvetica Neue,Arial,sans-serif" font-weight="700">
    <g transform="translate(0 2)">${index}</g>
    <g transform="rotate(180 90 126) scale(.51)">${index}</g>
   </g></svg>`;
}

export const deckDefs = `<svg width="0" height="0" aria-hidden="true" style="position:absolute">
  <defs>
   <pattern id="linen" width="12" height="12" patternUnits="userSpaceOnUse">
    <path stroke="#fff2d9" stroke-width="1" fill="none" d="M-6 6L6-6M0 12L12 0M6 18L18 6M-6 6L6 18M0 0L12 12M6-6L18 6"/>
    <circle cx="6" cy="6" r="2" fill="#ffe7c6"/>
   </pattern>
   <symbol id="back" viewBox="0 0 112 156">
    <rect width="112" height="156" rx="8" fill="#fcf6e5"/>
    <rect x="5" y="5" width="102" height="146" rx="5" fill="#9f3434"/>
    <rect x="8" y="8" width="96" height="140" rx="4" stroke="#fff2d9" stroke-width="1.5" fill="url(#linen)"/>
    <rect x="13" y="13" width="86" height="130" rx="3" fill="none" stroke="#982a2b" stroke-width="3"/>
    <path fill="#9f3434" stroke="#fff2d9" stroke-width="2" d="M56 21L91 78L56 135L21 78Z"/>
    <g transform="translate(56 78)">
     ${Array.from({ length: 12 }, (_, n) => `<ellipse ry="22" rx="7" fill="none" stroke="#fff2d9" transform="rotate(${n * 30}) translate(0 -9)"/>`).join("")}
     <circle r="16" fill="#fff2d9"/><g color="#9f3434">${spot("spades", 0, 0, 20)}</g>
    </g>
   </symbol>
  </defs></svg>`;
export const back = `<svg class="back" aria-hidden="true" viewBox="0 0 112 156"><use href="#back"/></svg>`;
