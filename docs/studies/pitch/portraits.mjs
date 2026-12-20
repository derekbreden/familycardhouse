// Illustrated camera-off stills for the four practice seats. 120 × 96.
const backgrounds = {
  Grandpa: ["#e09a78", "#f6c194"],
  May: ["#79a6ac", "#bfdbd5"],
  Frank: ["#e5b45f", "#f6ce89"],
  Jo: ["#ad98ba", "#e1c5be"],
};
const frames = {
  Grandpa: `
  <path fill="#e7ded1" d="M39 59Q22 37 36 25q2-12 18-13Q69 3 80 17q12 3 10 21l-6 22"/>
  <path fill="#fff9e9" d="M35 29q-1-13 15-15 22-15 33 6-16-9-23 3-11-3-25 6"/>
  <path fill="#436051" d="M7 99q3-19 36-24h32q35 5 39 24"/>
  <path fill="#c78157" d="M48 62v15q10 18 25 0V62"/>
  <path fill="#fbf5df" d="M40 76l10-5 10 11 12-11 10 5-8 14-13-7-11 7z"/>
  <path fill="#f1ab7f" d="M39 44q-12-7-9 6t10 10q4 15 21 15t22-15q11-3 10-14-2-9-10-2L79 28Q65 14 46 29z"/>
  <path fill="#c67656" d="M60 43l5 11-7 1z"/>
  <g fill="#633827" stroke="#202e35" stroke-width="2.6">
    <g fill="#fff3cd" fill-opacity=".21"><rect x="37" y="39" width="20" height="15" rx="7"/><rect x="64" y="39" width="20" height="15" rx="7"/></g>
    <path d="M57 44q3-3 7 0M37 42l-5-2m52 2 5-2" fill="none"/>
  </g>
  <path d="M41 36l10-2m19 0q7-1 10 2" fill="none" stroke="#ffecd8" stroke-width="3"/>
  <g fill="#2f2725"><ellipse cx="49" cy="46" rx="2" ry="2.8"/><ellipse cx="73" cy="46" rx="2" ry="2.8"/>
    <path d="M51 60q10 13 19 0"/></g>
  <path fill="#fff3dd" d="M45 61q5-9 15-5 10-4 16 5-10 3-16-2-5 5-15 2"/>
  <path stroke="#7b8e71" stroke-width="2" d="M25 91l3 6m5-8 4 8m54-9-3 8m-5-6-2 7"/>
`,
  May: `
  <path fill="#643622" d="M41 20Q30 8 52 3q24-4 22 13Q99 26 87 62L32 60Q20 33 41 20"/>
  <path fill="#af5543" d="M2 98q7-22 47-24h20q40 2 46 24"/>
  <path fill="#f5b387" d="M48 62l-2 13q18 27 28 1l-4-14"/>
  <path fill="#d38865" d="M49 68l20-4 3 8-19 10z"/>
  <path fill="#ffc49d" d="M36 43q-10-8-8 3t9 10Q41 67 56 72 70 73 79 57q9-1 11-11t-9-2L72 24Q39 31 36 43"/>
  <path fill="#643622" d="M30 29q28-27 47-6 12 9 5 20l-6-10-5-9Q43 45 30 40z"/>
  <g fill="none" stroke="#67332d" stroke-width="2.3"><path d="M41 42q4-4 9-2m11-1q6-2 10 2"/>
    <path stroke="#b34e44" d="M49 60q7 7 14-1"/></g>
  <g fill="#432e29"><ellipse cx="46" cy="47" rx="2" ry="2.7"/><ellipse cx="65" cy="46" rx="2" ry="2.7"/></g>
  <path fill="#d6815f" d="M56 45l-4 9 6 1z"/>
  <g fill="#ec977e"><ellipse cx="42" cy="54" rx="5" ry="2.5"/><ellipse cx="70" cy="53" rx="5" ry="2.5"/></g>
  <path stroke="#fbd8a4" fill="none" stroke-width="2" d="M39 78q19 29 41 1M34 57a4 6 0 1 0 1 0m47 0a4 6 0 1 0 1 0"/>
  <path stroke="#975238" fill="none" stroke-width="2" d="M44 15Q53 4 66 9M33 33q4-10 18-12"/>
`,
  Frank: `
  <path fill="#303038" d="M37 48Q22 27 36 19q-6-12 14-10 20-9 27 3 18 3 12 29l-7 11z"/>
  <path fill="#2e5268" d="M5 98q3-15 37-22l34-2q35 7 40 24"/>
  <path fill="#a96544" d="M49 63l-2 13q14 16 28-1l-2-20"/>
  <path fill="#d08b60" d="M37 43Q24 33 30 50q3 9 9 7 7 20 23 19 16-2 21-20 8-1 9-11t-9-3L76 23Q57 30 42 25z"/>
  <path fill="#3f3030" d="M37 43l6 10q4 5 11 2 9-4 15 1 10 0 13-14l1 12q-2 24-21 25-20 0-24-24z"/>
  <path d="M43 38q5-3 11-1m13 0q5-3 10 0" fill="none" stroke="#3f3030" stroke-width="3"/>
  <g fill="#2d2727"><ellipse cx="50" cy="44" rx="2" ry="2.7"/><ellipse cx="71" cy="43" rx="2" ry="2.7"/></g>
  <path d="M60 41l-4 10 7 1" fill="#a5583e"/>
  <path fill="#ffeedc" d="M53 59q7 2 15 0-4 10-15 0"/>
  <path stroke="#598399" stroke-width="2.5" fill="none" d="M36 80v20m-9-17v17m56-21v20m9-16v17M18 88l87-1M46 76q12 20 29-1"/>
  <path stroke="#5f4941" stroke-width="2" fill="none" d="M38 19q4 6 22 1M46 14q8 2 20-1"/>
`,
  Jo: `
  <path fill="#413238" d="M24 89Q9 80 21 64 13 51 25 44q-6-16 10-22 3-12 19-12Q75 1 81 19q20 0 15 21 14 6 6 24 15 17-6 26z"/>
  <path fill="#f4e1bd" d="M9 98q1-17 37-22h27q32 2 38 22"/>
  <path fill="#ac6448" d="M47 56l-2 22q15 19 28-2l-4-19"/>
  <path stroke="#c96352" stroke-width="5" d="M30 37q26-40 59-4" fill="none"/>
  <path fill="#c9815b" d="M36 45q-9-5-7 5 2 8 9 7 7 17 22 16 13-1 21-16 7-1 8-9t-9-4q-3-13-19-18-7 13-25 14"/>
  <path fill="none" stroke="#482629" stroke-width="2.3" d="M40 43q2-4 10-3m11-1q5-3 11 1"/>
  <g fill="#2d2020"><ellipse cx="46" cy="48" rx="2" ry="2.6"/><ellipse cx="65" cy="46" rx="2" ry="2.6"/></g>
  <path fill="#a75b44" d="M55 45l-3 9 7 1z"/>
  <path fill="#872f31" d="M46 59q8 2 19-1-8 13-19 1"/>
  <path fill="#ffefd7" d="M48 60q8 1 15-1-8 7-15 1"/>
  <g fill="#fbd197"><circle cx="33" cy="56" r="3"/><circle cx="84" cy="55" r="3"/></g>
  <path stroke="#ae574a" stroke-width="3" d="M20 86h22m34 0h25M12 94h97"/>
`,
};
export function portrait(seat) {
  const [sky, floor] = backgrounds[seat];
  return `<svg viewBox="0 0 120 96" aria-hidden="true" stroke-linecap="round">
 <rect width="120" height="96" fill="${sky}"/>
 <path fill="${floor}" d="M0 80L120 6v90H0z"/>
 ${frames[seat]}</svg>`;
}
