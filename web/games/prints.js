// The court, road and fabrics share their geometry with the native vector pages.
const repeat = (n, draw) => Array.from({ length: n }, (_, i) => draw(i)).join('');

const king = `<defs>
    <pattern id="plaid" width="55" height="55" patternUnits="userSpaceOnUse" patternTransform="rotate(22)">
      <path fill="#11544f" d="M0 0H55V55H0Z"/>
      <path stroke="#287e73" stroke-width="15" d="M0 7.5H55M7.5 0V55"/>
      <path fill="#459689" d="M0 0H15V15H0Z"/>
      <path stroke="#e7bd72" stroke-width="1.6" d="M35 0V55M0 35H55"/>
    </pattern>
    <clipPath id="portrait"><path d="M14 14H346V391H282V490H14Z"/></clipPath>
    <g id="back">
      <rect x="-30" y="-99" width="60" height="86" rx="5" fill="#fff5df"/>
      <rect x="-24" y="-93" width="48" height="74" rx="3" fill="#dc3c2d" stroke="none"/>
      <path fill="none" stroke="#ffdf9b" stroke-width="2" d="M0-88L20-58L0-28L-20-58ZM-19-81L19-31M-19-31L19-81M-17-85H17L-17-38H17Z"/>
      <circle cx="0" cy="-58" r="11" fill="#ffdf9b" stroke="none"/>
      <path d="M0-51C-15-63-3-68 0-61C3-68 15-63 0-51Z" fill="#dc3c2d" stroke="none"/>
    </g>
  </defs>
  <g clip-path="url(#portrait)" stroke="#092f35" stroke-linecap="round" stroke-linejoin="round" stroke-width="5.5">
    <g transform="translate(46 37) scale(.88)">
    <path fill="#092f35" d="M-48 520L9 405Q18 348 105 324L181 339L278 441L300 530Z"/>
    <path fill="#f9b950" d="M34 531Q45 374 130 325L209 362L277 535Z"/>
    <path fill="#e3392e" d="M141 347L217 378L189 538L87 502Z"/>
    <path fill="#ffcb91" d="M92 271L90 341L181 400L196 274Z"/>
    <path fill="#fff5df" d="M84 307Q75 333 184 369L162 407L61 330Z"/>
    <path fill="url(#plaid)" d="M80 309L161 417L121 518L-48 521Q-36 392 27 352Q46 327 80 309Z"/>
    <path fill="#83c8b3" d="M62 316L82 302L159 409L91 373L93 351L69 349Z"/>
    <path fill="#fff5df" d="M86 120Q14 142 52 193Q16 206 44 237Q25 258 47 275Q43 300 86 302L117 280L143 131Z"/>
    <path fill="#a2c9bb" stroke="none" d="M85 182Q54 195 60 216Q38 231 66 250Q45 275 86 292L106 265Z"/>
    <path fill="#ffc688" d="M95 139Q141 89 219 108C250 117 261 161 259 190Q266 208 285 214C306 225 287 247 267 242C269 300 240 333 180 330L103 292Q78 272 75 221Q54 164 95 139Z"/>
    <path fill="#f29759" stroke="none" d="M115 151L117 215Q175 177 186 134L222 115L100 119L76 179L91 225Z"/>
    <path fill="#fff5df" d="M75 209C34 159 68 115 122 110L222 103C211 141 163 168 121 161Q133 193 99 228Z"/>
    <path fill="none" stroke-width="3.6" d="M63 185Q75 193 91 182M162 131Q145 146 104 146M53 254Q61 269 80 265"/>
    <g transform="rotate(-11 150 120)">
      <path fill="#ffbd45" d="M65 125L67 44L107 82L143 19L186 80L238 38L229 127Z"/>
      <path fill="#d84a2e" d="M132 71L144 51L157 72L145 89Z" stroke-width="4"/>
      <path fill="#f99535" stroke="none" d="M73 70L106 93L84 81L85 103L69 105ZM158 97L188 80L219 62L193 97Z"/>
      <path fill="#ffcf5c" d="M60 110Q141 86 234 107V128Q145 111 63 134Z"/>
      <path fill="none" stroke-width="8" stroke-dasharray=".2 17" d="M79 118Q141 105 223 116"/>
      <circle r="7" cx="67" cy="44" fill="#ffcd58"/><circle r="7" cx="143" cy="20" fill="#ffcd58"/><circle r="7" cx="238" cy="38" fill="#ffcd58"/>
    </g>
    <ellipse cx="157" cy="232" rx="25" ry="14" fill="#f38359" stroke="none"/>
    <path fill="#fff5df" d="M161 184Q178 149 206 169Q212 178 200 178Q187 173 161 184ZM236 162Q255 142 264 167Q250 162 240 169Z" stroke-width="4"/>
    <path fill="none" d="M184 204Q192 188 200 199M243 191Q251 178 255 189" stroke-width="6"/>
    <path fill="none" stroke-width="4" d="M119 220L164 210M223 202Q226 195 232 199"/>
    <ellipse cx="193" cy="209" rx="29" ry="23" fill="none" transform="rotate(-8 193 209)"/>
    <path fill="none" d="M270 204Q278 177 258 174C222 172 225 212 247 216"/>
    <path d="M250 240Q237 233 239 222M159 199L149 197M167 226L160 229" fill="none" stroke-width="3"/>
    <path fill="#fff5df" d="M271 245Q292 335 236 356Q237 384 211 393Q215 378 206 373Q164 381 152 351Q108 351 109 313Q71 312 80 266Q101 234 111 213C115 257 171 265 198 251L245 244Z"/>
    <path fill="#a2c9bb" stroke="none" d="M97 267Q143 269 156 275Q147 327 209 353Q170 351 144 322L155 342Q126 339 118 302Q91 302 97 267Z"/>
    <path d="M184 273Q220 316 256 269Q259 356 184 273Z" fill="#092f35"/>
    <path d="M217 301Q223 295 234 296Q245 296 248 301Q236 313 217 301Z" fill="#f17a5c" stroke="none"/>
    <path fill="#fff5df" d="M239 236C200 225 180 263 143 251C150 293 214 287 242 258Q257 280 283 265Q294 258 293 246Q282 257 262 240L251 242Z"/>
    <g fill="none" stroke-width="3.4">
      <path d="M167 265Q185 269 202 257M181 324Q194 339 219 339M237 347Q252 340 254 330M136 297Q134 309 144 314"/>
    </g>
    <path fill="#ffc688" d="M107 217C93 180 56 199 67 236Q76 263 104 247"/>
    <path fill="none" stroke-width="4" d="M81 225Q84 211 96 229L89 235"/>
    </g>
    <g transform="translate(208 452) rotate(-12)">
      <g stroke-width="3.8">
        <use href="#back" transform="rotate(-20 0 4)"/>
        <use href="#back" transform="rotate(5 0 4)"/>
        <use href="#back" transform="rotate(29 0 4)"/>
      </g>
      <path fill="#ffc688" d="M-113 59L-72-16Q-60-28-43-17C-38-25-26-25-21-17C-12-23 1-20 1-8Q15-12 17-2L20 23Q19 41-7 43L-47 77Z"/>
      <path d="M-44-17Q-55 21-33 19Q-21 18-21-9L-21-18M-22 10Q-19 25-6 19Q0 16 1-8M-4 19Q5 32 18 18" fill="none" stroke-width="4"/>
      <path fill="#ffbd45" d="M-122 44L-95 5L-15 55L-28 85Z"/>
    </g>
  </g>`;

const queen = `<defs>
    <pattern id="petals" width="52" height="52" patternUnits="userSpaceOnUse" patternTransform="rotate(27)">
      <rect width="52" height="52" fill="#dd3e31"/>
      <path fill="#ffab4a" d="M26 24Q13 3 26 4Q39 3 26 24M26 28Q39 49 26 48Q13 49 26 28M24 26Q3 39 4 26Q3 13 24 26M28 26Q49 13 48 26Q49 39 28 26"/>
      <circle cx="26" cy="26" r="4" fill="#fff5df"/>
    </pattern>
    <clipPath id="portrait"><path d="M14 14H346V380Q284 361 281 423L279 490H14Z"/></clipPath>
    <g id="back">
      <rect x="-30" y="-99" width="60" height="86" rx="5" fill="#fff5df"/>
      <rect x="-24" y="-93" width="48" height="74" rx="3" fill="#216873" stroke="none"/>
      <path fill="none" stroke="#ffdf9b" stroke-width="2" d="M0-88L20-58L0-28L-20-58ZM-19-81L19-31M-19-31L19-81M-17-85H17L-17-38H17Z"/>
      <circle cx="0" cy="-58" r="11" fill="#ffdf9b" stroke="none"/>
      <path d="M0-51C-15-63-3-68 0-61C3-68 15-63 0-51Z" fill="#216873" stroke="none"/>
    </g>
  </defs>
  <g clip-path="url(#portrait)" stroke="#092f35" stroke-linecap="round" stroke-linejoin="round" stroke-width="5.5">
    <g transform="translate(331 42) scale(-.92 .92)">
      <path fill="#092f35" d="M72 173C49 208 67 239 41 272Q13 299 42 326Q26 351 51 364Q40 400 103 397L254 388Q286 388 283 352C311 336 310 313 294 297C328 266 263 228 269 197L246 105Z"/>
      <path fill="none" stroke="#267c77" d="M78 232C83 283 25 286 66 319M90 253C84 287 54 300 91 327M65 344L70 345M275 286Q297 296 286 316"/>
      <path fill="#e34434" d="M-4 535Q0 372 101 335Q157 309 222 338Q283 351 298 525Z"/>
      <path fill="#cb7849" d="M120 271L112 352L174 430L222 378L208 282Z"/>
      <path fill="#ffb946" d="M108 314Q108 359 199 403L176 455L68 330Z"/>
      <path fill="#ffe1a3" d="M204 332Q231 353 178 437L228 428Q274 373 213 319Z"/>
      <path fill="url(#petals)" d="M78 320L184 447L129 534H49Q25 370 78 320Z"/>
      <path fill="#f4aa68" d="M91 193Q121 125 236 127Q262 148 265 191L292 229Q302 244 273 247C277 307 221 340 166 317Q126 305 92 253Z"/>
      <path fill="#d88551" stroke="none" d="M111 163Q181 137 232 139L164 205L132 263L116 249Z"/>
      <path fill="#092f35" d="M65 212C9 170 41 121 67 121C72 70 126 75 147 99C200 73 279 102 276 169Q247 172 214 136Q198 171 154 190Q145 214 118 233L85 214Z"/>
      <path fill="none" stroke="#287e77" d="M130 112Q94 92 86 132Q54 137 57 165M114 156Q107 178 82 174M187 131Q177 159 135 168M247 132Q249 148 264 154"/>
      <path fill="#f4aa68" d="M118 227Q108 194 88 208Q63 228 94 251L112 253"/>
      <path fill="none" stroke-width="4" d="M91 225Q96 215 106 232L100 235"/>
      <circle cx="107" cy="258" r="10" fill="#ffbf49"/>
      <path fill="#ffbf49" d="M107 265Q87 288 106 301Q127 289 107 265Z"/>
      <ellipse cx="163" cy="239" rx="25" ry="13" fill="#e5744d" stroke="none"/>
      <path fill="#092f35" stroke="none" d="M165 189Q182 163 207 175Q214 179 205 184Q183 178 165 189ZM231 168Q252 150 264 172Q248 167 237 175Z"/>
      <path fill="none" stroke-width="6.5" d="M163 204Q170 207 175 215Q195 189 209 211M232 195L239 198Q249 185 259 197"/>
      <circle cx="198" cy="214" r="6" fill="#092f35"/>
      <circle cx="254" cy="201" r="5.2" fill="#092f35"/>
      <path fill="none" stroke-width="4" d="M171 198L179 208M256 242Q262 238 269 246M200 257L195 263"/>
      <path d="M203 261Q236 276 263 256C253 299 220 302 203 261Z" fill="#092f35"/>
      <path d="M218 280Q235 275 244 284Q230 292 218 280Z" fill="#ee6d5e" stroke="none"/>
      <path d="M210 266Q236 275 259 262L253 271Q235 282 217 273Z" fill="#fff5df" stroke="none"/>
      <g transform="rotate(-13 172 118)">
        <path fill="#ffc54e" d="M99 123L81 65L124 89L126 46L158 74L182 20L204 70L237 37L236 81L274 53L254 127Z"/>
        <g fill="#ffca50" stroke-width="4">
          <circle r="6" cx="82" cy="65"/><circle r="6" cx="126" cy="46"/><circle r="7" cx="182" cy="20"/><circle r="6" cx="237" cy="37"/><circle r="6" cx="274" cy="53"/>
        </g>
        <path fill="#d93630" d="M182 100Q146 78 166 70Q175 67 182 77Q190 65 198 70Q216 81 182 100Z" stroke-width="3.5"/>
        <path fill="#ffc54e" d="M93 112Q178 85 260 111L258 131Q179 107 97 133Z"/>
        <path d="M110 117Q178 99 250 119" stroke="#092f35" stroke-width="7" stroke-dasharray=".5 15" fill="none"/>
      </g>
      <path fill="none" stroke="#fff5df" stroke-width="15" stroke-dasharray=".5 17" d="M102 334Q169 392 228 349"/>
    </g>
    <g transform="translate(156 454) scale(-1 1) rotate(-7)">
      <g stroke-width="3.8">
        <use href="#back" transform="rotate(-20 0 4)"/>
        <use href="#back" transform="rotate(5 0 4)"/>
        <use href="#back" transform="rotate(29 0 4)"/>
      </g>
      <path fill="#f4aa68" d="M-113 59L-72-16Q-60-28-43-17C-38-25-26-25-21-17C-12-23 1-20 1-8Q15-12 17-2L20 23Q19 41-7 43L-47 77Z"/>
      <path d="M-44-17Q-55 21-33 19Q-21 18-21-9L-21-18M-22 10Q-19 25-6 19Q0 16 1-8M-4 19Q5 32 18 18" fill="none" stroke-width="4"/>
      <path fill="#237467" d="M-122 44L-95 5L-15 55L-28 85Z"/>
    </g>
  </g>`;

const jack = `<defs>
    <pattern id="plaid" width="55" height="55" patternUnits="userSpaceOnUse" patternTransform="rotate(22)">
      <path fill="#11544f" d="M0 0H55V55H0Z"/>
      <path stroke="#287e73" stroke-width="15" d="M0 7.5H55M7.5 0V55"/>
      <path fill="#459689" d="M0 0H15V15H0Z"/>
      <path stroke="#e7bd72" stroke-width="1.6" d="M35 0V55M0 35H55"/>
    </pattern>
    <clipPath id="portrait"><path d="M14 14H346V391H282V490H14Z"/></clipPath>
    <g id="back">
      <rect x="-30" y="-99" width="60" height="86" rx="5" fill="#fff5df"/>
      <rect x="-24" y="-93" width="48" height="74" rx="3" fill="#216873" stroke="none"/>
      <path fill="none" stroke="#ffdf9b" stroke-width="2" d="M0-88L20-58L0-28L-20-58ZM-19-81L19-31M-19-31L19-81M-17-85H17L-17-38H17Z"/>
      <circle cx="0" cy="-58" r="11" fill="#ffdf9b" stroke="none"/>
      <path d="M0-51C-15-63-3-68 0-61C3-68 15-63 0-51Z" fill="#216873" stroke="none"/>
    </g>
  </defs>
  <g clip-path="url(#portrait)" stroke="#092f35" stroke-linecap="round" stroke-linejoin="round" stroke-width="5.5">
<g stroke="#092f35" stroke-width="5.7" stroke-linecap="round" stroke-linejoin="round">
<path fill="#217671" d="M11 499Q20 377 109 350L185 328L262 372L316 505Z"/>
<path fill="#fec558" d="M87 402L147 345L205 392L158 485Z"/>
<path fill="#e78248" d="M117 286L118 357L176 385L199 312Z"/>
<path fill="#fff4d9" d="M100 330L180 378L143 418L90 352ZM187 341L179 378L209 406L213 368Z"/>
<path fill="#1b776e" d="M91 333L50 386L92 387L73 413L185 501L147 416Z"/>
<path d="M37 406L138 496M22 427L109 500M16 453L75 503" stroke="#e5b94a" stroke-width="9"/>
<path fill="#702e27" d="M88 125C44 149 52 180 72 189Q41 220 73 243Q45 267 75 285Q48 331 95 320Q103 336 124 320L247 167L241 130Z"/>
<path fill="#eea161" d="M116 152C184 118 243 125 254 177Q254 213 271 222C300 232 285 254 260 248Q256 290 225 317C190 351 124 312 103 260Q66 270 67 229Q66 200 107 211Z"/>
<path fill="#dc703d" stroke="none" d="M121 225L102 204L115 153L238 145L252 180Q185 177 163 213L143 236Z"/>
<path fill="#702e27" d="M95 141Q80 196 99 211L114 243Q130 238 123 211Q174 211 180 170Q204 187 222 161L242 138Z"/>
<path stroke-width="4" fill="none" d="M82 229Q88 217 99 235L92 242M135 265Q148 302 185 312"/>
<path stroke="none" fill="#e9704c" d="M135 246Q159 220 187 239Q194 263 150 263Q131 262 135 246"/>
<g fill="#983e32" stroke="none"><circle cx="150" cy="247" r="3.6"/><circle cx="162" cy="241" r="3.6"/><circle cx="176" cy="246" r="3.6"/></g>
<path fill="#092f35" stroke-width="3" d="M161 205Q178 182 206 196Q188 194 161 205M230 182Q247 163 260 184L255 186Q241 176 230 182"/>
<path fill="none" d="M172 224Q187 209 203 222M231 209Q244 196 254 206M224 233Q228 246 243 249" />
<path fill="#092f35" d="M180 268Q217 287 246 258Q225 325 180 268Z"/>
<path fill="#ff8863" stroke="none" d="M203 284Q215 282 224 287Q216 296 203 284Z"/>
<path fill="#f9bc46" d="M67 175Q32 103 122 92C126 70 178 38 223 74Q269 70 270 117Q221 161 161 173Z"/>
<path fill="#f58f3c" stroke="none" d="M74 164Q60 120 105 117Q95 155 134 141C178 122 203 96 243 95L244 122L80 176Z"/>
<path fill="none" stroke-width="4" d="M125 96Q132 116 153 128M221 78Q230 92 216 118"/>
<path fill="#e53e33" d="M60 180Q102 130 236 117L238 151Q136 161 77 199Z"/>
<path fill="#fff3d0" d="M100 160Q97 79 279 18Q281 61 244 79L257 77Q235 108 186 112L198 118Q145 123 100 160Z"/>
<path fill="none" stroke-width="4" d="M103 150Q124 108 248 44"/>
<path fill="#092f35" d="M171 159Q293 82 329 133Q325 158 238 151L218 151Z"/>
<path fill="#d43f2d" d="M151 150Q277 70 329 133Q277 121 212 152L148 162Z"/>
<circle cx="105" cy="160" r="20" fill="#ffd268"/>
<path d="M95 161L103 148L115 159L107 173Z" fill="#d43f2d" stroke-width="3.5"/>
</g>
    <g transform="translate(201 449) rotate(-12)">
      <g stroke-width="3.8">
        <use href="#back" transform="rotate(-20 0 4)"/>
        <use href="#back" transform="rotate(5 0 4)"/>
        <use href="#back" transform="rotate(29 0 4)"/>
      </g>
      <path fill="#eea161" d="M-113 59L-72-16Q-60-28-43-17C-38-25-26-25-21-17C-12-23 1-20 1-8Q15-12 17-2L20 23Q19 41-7 43L-47 77Z"/>
      <path d="M-44-17Q-55 21-33 19Q-21 18-21-9L-21-18M-22 10Q-19 25-6 19Q0 16 1-8M-4 19Q5 32 18 18" fill="none" stroke-width="4"/>
      <path fill="#ffbd45" d="M-122 44L-95 5L-15 55L-28 85Z"/>
    </g>
  </g>`;

const portraits = { king, queen, jack };
const secondSuit = {
  '#11544f':'#94432f', '#287e73':'#cc592d', '#459689':'#f5843f', '#83c8b3':'#ffd378',
  '#dd3e31':'#116162', '#ffab4a':'#79b6a4',
};
const secondJack = {
  ...secondSuit, '#e53e33':'#126462', '#d43f2d':'#107068', '#1b776e':'#983e32', '#217671':'#bf3f32',
};

// Every mounted card has its own paint servers, including duplicate faces in Nerts.
let serial = 0;
function isolate(drawing) {
  const scope = 'fch-print-' + (++serial) + '-';
  return drawing.replace(/(id="|href="#|url\(#)([a-zA-Z]+)/g, '$1' + scope + '$2');
}

export function portrait(rank, suit) {
  const alternate = rank === 'queen' ? ['clubs','spades'].includes(suit) : ['diamonds','spades'].includes(suit);
  const inks = rank === 'jack' ? secondJack : secondSuit;
  const drawing = alternate
    ? portraits[rank].replace(/#[a-f0-9]{6}/g, color => inks[color] ?? color)
    : portraits[rank];
  const fit = rank === 'jack' && alternate ? 'translate(133 66) scale(-.24 .24)' : 'translate(47 66) scale(.24)';
  return `<g transform="${fit}">${isolate(drawing)}</g>`;
}

export const heart = "M0 12C-2.7 8-12 2.7-12-4.4C-12-11.8-3.9-13.4 0-7.6C3.9-13.4 12-11.8 12-4.4C12 2.7 2.7 8 0 12Z";
function key(x, y, angle = 0) {
  return `<path transform="translate(${x} ${y}) rotate(${angle})" d="M-6 0Q-2-1.5 0-4Q2-1.5 6 0Q2 1.5 0 4Q-2 1.5-6 0Z" fill="#fff4d7"/>`;
}

const fir = `<path d="M-2 3V-18L-17-15L-9-26L-15-24L-4-43L-9-41L0-65L9-41L4-43L15-24L9-26L17-15L2-18V3Z" fill="#ce392b" stroke="#fff4d7" stroke-width="3.9"/>
<path d="M0-50V-22M0-29L-6-33M0-22L6-26" fill="none" stroke="#fff4d7" stroke-width="1.7"/>
<path d="M0-18V4" fill="none" stroke="#ce392b" stroke-width="4.5"/>`;
const oak = `<path d="M-27-39C-35-53-23-68-13-64C-7-81 9-83 17-68C32-72 40-51 31-41C44-19 13-13 1-25C-18-8-44-24-27-39Z" fill="#ce392b" stroke="#fff4d7" stroke-width="3.5"/>
<path d="M-1 3V-34M-1-12L-21-27M0-21L14-34" fill="none" stroke="#ce392b" stroke-width="5.7"/>
<path d="M-1-55V-25M-1-46L10-55M-1-36L-13-45M7-32L18-40M-7-22L-15-28" fill="none" stroke="#fff4d7" stroke-width="2.5"/>`;

const scene = `
<circle cx="200" cy="136" r="46" fill="#fff4d7"/>
<circle cx="200" cy="136" r="52.5" fill="none" stroke="#fff4d7" stroke-width="2.6"/>
${repeat(33, i => `<path fill="#fff4d7" transform="rotate(${-76 + i * 4.75} 200 136)"
  d="M198 78L200 ${[58,51,61,46][i % 4]}L202 78Q200 80 198 78Z"/>`)}
<path d="M47 106C53 94 63 93 72 98C72 76 101 74 103 96Q113 93 121 101H84L104 106Z" fill="#fff4d7"/>
<path d="M296 118Q297 107 307 108C305 97 316 92 323 97C328 85 344 87 345 103Q354 104 357 111H334L343 114Z" fill="#fff4d7"/>
<path d="M49 69Q49 51 55 49Q59 47 72 47C55 49 62 61 49 69ZM103 52Q111 44 121 48T143 50Q121 57 115 66L117 56Q109 52 103 52Z" fill="#fff4d7"/>
<path d="M351 69Q351 51 345 49Q341 47 328 47C345 49 338 61 351 69ZM297 52Q289 44 279 48T257 50Q279 57 285 66L283 56Q291 52 297 52Z" fill="#fff4d7"/>
<g transform="translate(83 59) scale(0.94)">
<path d="${heart}" fill="#fff4d7"/>
</g>
<g transform="translate(317 59) scale(0.94)">
<path d="${heart}" fill="#fff4d7"/>
</g>
<path d="M38 137Q94 134 162 162L213 166Q281 109 362 136V274H38Z" fill="#fff4d7"/>
<path d="M38 188Q92 169 154 178Q209 183 246 174Q297 158 362 167V272H38Z" fill="#ce392b"/>
<path d="M38 181Q87 163 139 169M276 157Q315 146 362 158" fill="none" stroke="#ce392b" stroke-width="2.5"/>
<path d="M38 210C109 178 144 189 182 190C217 193 293 213 362 185V277H38Z" fill="#fff4d7"/>
<path d="M38 229C93 202 158 190 193 205C233 222 304 225 362 199V277H38Z" fill="#ce392b"/>
<path d="M195 179C187 188 155 185 155 195Q155 204 198 214L195 222C164 215 141 209 141 196C141 181 173 185 179 179Z" fill="#fff4d7"/>
<path d="M195 184C177 191 155 187 155 196C155 203 183 204 213 215L204 218C164 211 149 204 149 196Q149 187 195 184Z" fill="#ce392b"/>
<g transform="translate(287 158) scale(0.82)">
${fir}
</g>
<g transform="translate(317 158) scale(0.54)">
${fir}
</g>
<g transform="translate(342 161) scale(0.61)">
${fir}
</g>
<g transform="translate(72 176) scale(0.83)">
${oak}
</g>
<g transform="translate(121 171) scale(0.59)">
${oak}
</g>
<g transform="translate(210 180) scale(1.05)">
<rect x="-50" y="-29" width="100" height="33" rx="0" fill="#ce392b"/>
<path d="M-46 1V-27L-13-57L20-27V1Z" fill="#fff4d7"/>
<path d="M-44-29L-13-57H36L57-29H18L-14-49Z" fill="#ce392b"/>
<path d="M12-54V-63H21V-54ZM10-63H23V-68H10Z" fill="#ce392b"/>
<path d="M-52-24L-13-60L25-24L21-20L-13-51L-47-20Z" fill="#ce392b"/>
<path d="M-51-24L-13-60L25-24" fill="none" stroke="#fff4d7" stroke-width="2"/>
<path d="M-26 2V-11A13 13 0 0 1 0-11V2Z" fill="#ce392b"/>
<path d="M-23 2V-11A10 10 0 0 1-3-11V2Z" fill="#fff4d7"/>
<path d="M-21 2V-11A8 8 0 0 1-5-11V2Z" fill="#ce392b"/>
<circle cx="-10" cy="-5" r="1.7" fill="#fff4d7"/>
<g transform="translate(-13 -35) scale(0.63)">
<path d="${heart}" fill="#ce392b"/>
</g>
<rect x="24" y="-20" width="10" height="14" rx="0" fill="#fff4d7"/>
<path d="M29 -20V-6M25 -14H33" fill="none" stroke="#ce392b" stroke-width="1.9"/>
<rect x="38" y="-20" width="10" height="14" rx="0" fill="#fff4d7"/>
<path d="M43 -20V-6M39 -14H47" fill="none" stroke="#ce392b" stroke-width="1.9"/>
<path d="M-1 -54H32" fill="none" stroke="#fff4d7" stroke-width="1.6"/>
<path d="M4 -49H36" fill="none" stroke="#fff4d7" stroke-width="1.6"/>
<path d="M9 -44H40" fill="none" stroke="#fff4d7" stroke-width="1.6"/>
<path d="M14 -39H44" fill="none" stroke="#fff4d7" stroke-width="1.6"/>
<path d="M19 -34H48" fill="none" stroke="#fff4d7" stroke-width="1.6"/>
</g>
<path d="M52 280H83Q103 280 111 257C118 236 137 231 139 247Q140 260 129 259Q118 257 125 250" fill="none" stroke="#fff4d7" stroke-width="3.3"/>
<path d="M73 274C49 271 42 249 60 236C56 255 73 256 73 274ZM80 272C60 254 66 235 83 229C74 244 92 253 80 272ZM87 271C94 257 81 234 111 226C101 239 107 252 87 271ZM105 272C116 258 128 266 131 275C123 271 118 280 105 272Z" fill="#fff4d7"/>
<g transform="translate(56 231) scale(0.35)">
<path d="M0-13Q4-5 10 0Q4 5 0 13Q-4 5-10 0Q-4-5 0-13Z" fill="#fff4d7"/>
</g>
<g transform="translate(103 220) scale(0.3)">
<path d="M0-13Q4-5 10 0Q4 5 0 13Q-4 5-10 0Q-4-5 0-13Z" fill="#fff4d7"/>
</g>
<g transform="translate(400 0) scale(-1 1)">
<path d="M52 280H83Q103 280 111 257C118 236 137 231 139 247Q140 260 129 259Q118 257 125 250" fill="none" stroke="#fff4d7" stroke-width="3.3"/>
<path d="M73 274C49 271 42 249 60 236C56 255 73 256 73 274ZM80 272C60 254 66 235 83 229C74 244 92 253 80 272ZM87 271C94 257 81 234 111 226C101 239 107 252 87 271ZM105 272C116 258 128 266 131 275C123 271 118 280 105 272Z" fill="#fff4d7"/>
<g transform="translate(56 231) scale(0.35)">
<path d="M0-13Q4-5 10 0Q4 5 0 13Q-4 5-10 0Q-4-5 0-13Z" fill="#fff4d7"/>
</g>
<g transform="translate(103 220) scale(0.3)">
<path d="M0-13Q4-5 10 0Q4 5 0 13Q-4 5-10 0Q-4-5 0-13Z" fill="#fff4d7"/>
</g>
</g>
`;

export const road = `<svg class="back road-back" aria-hidden="true" stroke-linejoin="round" stroke-linecap="round" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 560">

<rect x="0" y="0" width="400" height="560" rx="24" fill="#fff4d7"/>
<rect x="13" y="13" width="374" height="534" rx="15" fill="#ce392b"/>
<rect x="21" y="21" width="358" height="518" rx="11" fill="none" stroke="#fff4d7" stroke-width="2.8"/>
<rect x="35" y="35" width="330" height="490" rx="8" fill="none" stroke="#fff4d7" stroke-width="2.4"/>
${repeat(22, i => key(53 + i * 14, 28) + key(53 + i * 14, 532))}
${repeat(33, i => key(28, 56 + i * 14, 90) + key(372, 56 + i * 14, 90))}
<rect x="38" y="38" width="324" height="484" rx="0" fill="#ce392b"/>
${scene}
<g transform="rotate(180 200 280)">${scene}</g>
<circle cx="200" cy="280" r="63" fill="#ce392b"/>
<circle cx="200" cy="280" r="59" fill="none" stroke="#fff4d7" stroke-width="2.8"/>
${repeat(10, i => `<path transform="rotate(${i * 36} 200 280) translate(200 238) scale(.98)" fill="#fff4d7" d="${heart}"/>`)}
<circle cx="200" cy="280" r="31" fill="#fff4d7"/>
<circle cx="200" cy="280" r="27" fill="none" stroke="#ce392b" stroke-width="2.7"/>
<g transform="translate(200 280) scale(1.8)">
<path d="M0-13Q4-5 10 0Q4 5 0 13Q-4 5-10 0Q-4-5 0-13Z" fill="#ce392b"/>
</g>
<g transform="translate(200 280) scale(0.85)">
<path d="M0-13Q4-5 10 0Q4 5 0 13Q-4 5-10 0Q-4-5 0-13Z" fill="#fff4d7"/>
</g>
</svg>`;

export const shortPrint = `<rect width="112" height="156" rx="7" fill="#fff7de"/><rect x="5" y="5" width="102" height="146" rx="4" fill="#a63631"/><rect x="10" y="10" width="92" height="136" rx="4" fill="none" stroke="#ffd8a0" stroke-width="2.8"/><g transform="translate(11 16) scale(.8)" opacity=".82"><path fill="#ffe8be" d="M24 51L56 25L87 51H79V66H62V52H50V66H32V51ZM18 64C33 60 50 72 63 71L62 75Q38 73 18 83Z"/><path fill="#fff9dc" d="M51 44C43 35 54 33 56 38C59 33 69 35 61 44L56 49Z"/></g><g transform="rotate(180 56 78)"><g transform="translate(11 16) scale(.8)" opacity=".82"><path fill="#ffe8be" d="M24 51L56 25L87 51H79V66H62V52H50V66H32V51ZM18 64C33 60 50 72 63 71L62 75Q38 73 18 83Z"/><path fill="#fff9dc" d="M51 44C43 35 54 33 56 38C59 33 69 35 61 44L56 49Z"/></g></g><path fill="#ffe9c1" d="M56 71L62 78L56 85L50 78Z"/>`;
export const short = `<svg class="back short-back" aria-hidden="true" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 112 156">${shortPrint}</svg>`;

// Pattern, badge and ink follow DECK_BACKS in fch-games.
// Luminance, ink-to-ground polarity, stripe axis and medallion shape all vary so even 17px grayscale swatches stay distinct.
const prints = [
  {
    ink: '#b82722', ring: '#9c1e1a', rim: '#fff0cd', border: '#9c1e1a', scale: 2.1,
    motif: `<path fill="#fff0cd" d="M0 -3C-16-21 16-21 0-3M-3 0C-21-16-21 16-3 0M0 3C16 21-16 21 0 3M3 0C21 16 21-16 3 0"/><circle fill="#ffc654" r="3.6"/>`,
    field: `<g transform="translate(24 24)"><use href="#m"/></g>`,
  },
  {
    ink: '#162748', ring: '#162748', rim: '#fff0cd', border: '#162748', scale: 2.05,
    motif: `<path fill="#fff0cd" d="M-15 -7L-7 -15H4L-15 4ZM-15 12L12 -15H15V-6L-6 15H-15ZM2 15L15 2V11L11 15Z"/>`,
    field: `<path stroke="#fff0cd" stroke-width="14" d="M-24 24L24 -24M-24 72L72 -24M24 72L72 24"/><path stroke="#7eb4d6" stroke-width="3" d="M-10 24L24 -10M-10 72L72 -10M38 72L72 38"/>`,
  },
  {
    ink: '#145944', ring: '#145944', rim: '#fff0cd', border: '#145944', shape: 'diamond', scale: 2.0,
    motif: `<path fill="#fff0cd" d="M-14-14H0V0H14V14H0V0H-14Z"/>`,
    field: `<rect x="0" y="0" width="24" height="24" fill="#fff0cd"/><rect x="24" y="24" width="24" height="24" fill="#63b599"/><path d="M0 24H48M24 0V48" stroke="#0d3d2f" stroke-width="2.5"/>`,
  },
  {
    ink: '#e6a635', ring: '#fff4d6', rim: '#3a1e08', border: '#75400e', scale: 1.65,
    motif: `<g fill="#3a1e08"><circle r="8.5"/>${repeat(12, i => `<path transform="rotate(${i*30})" d="M0-12L3.3-19L0-23.5L-3.3-19Z"/>`)}</g>`,
    field: `<use href="#m" transform="translate(24 24) scale(.72)"/><circle cx="0" cy="0" r="3.2" fill="#3a1e08"/><circle cx="48" cy="0" r="3.2" fill="#3a1e08"/><circle cx="0" cy="48" r="3.2" fill="#3a1e08"/><circle cx="48" cy="48" r="3.2" fill="#3a1e08"/>`,
  },
  {
    ink: '#481b3a', ring: '#fff0cd', rim: '#481b3a', border: '#481b3a', scale: 2.05,
    motif: `<path fill="#481b3a" fill-rule="evenodd" d="M-16 0L0-15L16 0H12V13H-12V0ZM0 8C-12 -1 -4 -4 0 0C4 -4 12 -1 0 8Z"/>`,
    field: `<g transform="translate(24 24) scale(.75)"><path fill="#b96d88" fill-rule="evenodd" d="M-16 0L0-15L16 0H12V13H-12V0ZM0 8C-12 -1 -4 -4 0 0C4 -4 12 -1 0 8Z"/></g><circle cx="6" cy="6" r="2.2" fill="#fff0cd"/><circle cx="42" cy="42" r="2.2" fill="#fff0cd"/>`,
  },
  {
    ink: '#3a9c9e', ring: '#094448', rim: '#fff2cd', border: '#094448', scale: 1.65,
    motif: `<path d="M-2 11Q-18 7-16-13Q3-12-2 11M4-7Q15-17 18-7Q17 5 3 10ZM-2-2Q1 4 0 18" fill="#fff2cd" stroke="#fff2cd" stroke-width="2" stroke-linecap="round"/>`,
    field: `<path d="M12 0V48M36 0V48" stroke="#083e42" stroke-width="10"/><path d="M24 0V48" stroke="#fff2cd" stroke-width="3.2"/>`,
  },
  {
    ink: '#d87a4a', ring: '#5c2110', rim: '#ffefcb', border: '#5c2110', scale: 1.65,
    motif: `<path d="M-21 14L-3-15L5-2L11-10L23 14Z" fill="#ffefcb"/><path d="M-10 14L-4 5L3 14Z" fill="#5c2110"/>`,
    field: `<path d="M-3 28L24 1L51 28M-3 52L24 25L51 52M-3 4L24-23L51 4" fill="none" stroke="#561f0d" stroke-width="10"/>`,
  },
  {
    ink: '#c8d1da', ring: '#1f283b', rim: '#fff2cf', border: '#273046', scale: 1.65,
    motif: `<path fill="#fff2cf" d="M0-23Q5-2 23 0Q4 5 0 23Q-4 4-23 0Q-5-3 0-23ZM13-18L15-14L19-12L15-10L13-5L11-10L7-12L11-14Z"/>`,
    field: `<path d="M0 0L48 48M48 0L0 48M24 0L48 24L24 48L0 24Z" fill="none" stroke="#2c354c" stroke-width="3.2"/><circle cx="24" cy="24" r="3.5" fill="#1f283b"/>`,
  },
];

export function fabric(index) {
  const safe = Number.isFinite(index)
    ? ((Math.trunc(index) % prints.length) + prints.length) % prints.length
    : 0;
  const { ink, ring = ink, rim = '#fff0cd', border = ink, shape = 'circle', scale, field, motif } = prints[safe];
  const medallion = shape === 'diamond'
    ? `<rect x="-49" y="-49" width="98" height="98" rx="10" transform="rotate(45)" fill="${ring}"/>
       <rect x="-42" y="-42" width="84" height="84" rx="7" transform="rotate(45)" stroke="${rim}" stroke-width="3.5" fill="none"/>`
    : `<circle r="61" fill="${ring}"/>
       <circle r="54" stroke="${rim}" stroke-width="3.5" fill="none"/>
       ${repeat(24, i => `<circle transform="rotate(${i * 15})" cy="47" r="2.1" fill="${rim}"/>`)}`;
  return isolate(`<svg xmlns="http://www.w3.org/2000/svg" class="back nerts-back" aria-hidden="true" viewBox="0 0 240 336">
    <defs>
      <g id="m">${motif}</g>
      <pattern id="fabric" width="48" height="48" patternUnits="userSpaceOnUse">
        <rect width="48" height="48" fill="${ink}"/>${field}
      </pattern>
    </defs>
    <rect width="240" height="336" rx="16" fill="#fff4df"/>
    <rect x="9" y="9" width="222" height="318" rx="10" fill="url(#fabric)" stroke="${border}" stroke-width="3"/>
    <rect x="15" y="15" width="210" height="306" rx="8" fill="none" stroke="${rim}" stroke-width="2"/>
    <g transform="translate(120 168)">
      ${medallion}
      <use href="#m" transform="scale(${scale})"/>
    </g>
  </svg>`);
}
