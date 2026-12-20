var u={ace:"A",king:"K",queen:"Q",jack:"J",ten:"10",nine:"9",eight:"8",seven:"7",six:"6",five:"5",four:"4",three:"3",two:"2"};var w={hearts:"M20 38C18 33 1 23 1 12A10 10 0 0 1 20 7A10 10 0 0 1 39 12C39 23 22 33 20 38Z",diamonds:"M20 0Q27 11 37 20Q27 29 20 40Q13 29 3 20Q13 11 20 0Z",spades:"M20 0C17 5 1 16 1 24C1 34 13 37 18.5 29Q18 35 12 39H28Q22 35 21.5 29C27 37 39 34 39 24C39 16 23 5 20 0Z",clubs:"M17 19A10 10 0 1 1 23 19C31 13 40 18 40 26C40 36 26 39 22 30Q22 36 28 39H12Q18 36 18 30C14 39 0 36 0 26C0 18 9 13 17 19Z"};function d(t,e,n,r,o=!1){return`<path d="${w[t]}" fill="currentColor" transform="translate(${e} ${n}) rotate(${o?180:0}) scale(${r/40}) translate(-20 -20)"/>`}var y='<path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/>',v='<path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linejoin="round" stroke-linecap="round" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" d="M6.3 19.6Q12.0 18.0 17.7 19.6"/><circle cx="3.1" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="12.0" cy="3.5" r="1.55" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="20.9" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/>',b='<path fill="currentColor" stroke="none" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>',Q='<path fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>';var l="#182b44",f="#bb302d",j="#5a2d82",_="#1b5e6b",s="#e5a636",g="#fff7e1";function C(t){let e=t?j:_,n=t?s:l;return`<g transform="translate(58 36) scale(.85)">
  <g stroke="${s}" fill="none">
   <circle cx="66" cy="104" r="62" stroke-width="2"/><circle cx="66" cy="104" r="57"/>
   ${Array.from({length:30},(r,o)=>`<path d="M66 48v5" transform="rotate(${o*12} 66 104)"/>`).join("")}
  </g>
  <g stroke="${l}" stroke-linejoin="round" stroke-width="2.6">
    <path fill="${e}" d="M35 75Q23 37 1 53Q4 19 50 26Q77 1 107 12Q91 12 91 53Q131 29 129 85Q109 60 87 84L66 102Z"/>
    <path fill="${n}" d="M53 69Q78 66 93 72C92 14 118 25 121 40C109 3 60 6 53 69ZM35 76Q31 27 5 46Q34 22 49 69Z"/>
    <path fill="${e}" d="M47 106L8 122L29 133L16 159L51 149L65 184L80 150L107 161L100 127L119 108L77 109Z"/>
    <path fill="${n}" d="M47 104L29 133L48 127L65 184L80 129L96 138L84 92Z"/>
    <path fill="${s}" d="M37 79Q11 91 31 99Q16 113 35 112Q28 127 53 114L69 103L69 81Z"/>
    <path fill="${g}" d="M43 78L88 68Q96 76 93 87L102 96L93 98Q93 117 74 122Q52 121 47 99Q30 91 43 78Z"/>
    <path fill="${s}" d="M32 75Q61 50 98 63L99 73Q62 63 35 84Z"/>
    <path fill="${l}" d="M74 85Q79 78 87 83L84 86Q79 83 74 85ZM69 101Q76 111 87 99Q79 116 69 101Z"/>
    <path d="M81 89h1m-29-12 1 14m18-23-2-9M43 79q12 0 10 12" fill="none"/>
    ${[[4,53],[105,12],[129,85],[8,122],[16,159],[65,184],[107,161],[119,108]].map(([r,o])=>`<circle cx="${r}" cy="${o}" r="5.2" fill="${s}"/>`).join("")}
  </g>
  <path fill="${s}" d="M67 129l7 11-7 11-7-11zM30 2l3 9 9 3-9 3-3 9-3-9-9-3 9-3z"/>
 </g>`}function Z(t,e){let n=e==="spades"||e==="clubs"?l:f,r=t==="jack"?`<path fill="${f}" d="M18 35Q-4 16 26 14Q43-2 71 19L68 35Z"/>
   <path fill="${s}" d="M31 28Q34 9 9 3Q10 15 31 28Z"/>`:`<path fill="${s}" d="M18 32L9 7L30 21L41 3L53 20L72 8L66 32Z"/><path fill="${f}" d="M41 11l5 9-5 6-5-6Z"/>`,o=`<g stroke="${l}" stroke-width="2.2" stroke-linejoin="round">
   <path fill="${n}" d="M1 101V82L33 60L80 78L94 106Z"/>
   <path fill="${s}" d="M26 35Q3 56 18 62Q6 78 21 78Q6 93 29 91L47 69L47 39Z"/>
   <path fill="${g}" d="M34 37L63 32L66 46L72 52L65 54Q66 75 49 72L32 62L32 55Q22 51 27 45Z"/>
   <path d="M50 46q6-6 12-2m-7 3h3m-3 13l8-1M24 49l-5 11m10-1-8 14m4 1-3 9" stroke-linecap="round" fill="none"/>
   ${t==="king"?`<path fill="${s}" d="M33 54Q42 67 51 55L63 56L68 62L55 61L64 69L57 85L35 72Z"/>`:""}
   ${r}<path fill="${s}" d="M17 30L68 26V35L17 40Z"/>
   <path stroke-width="4" d="M23 35l39-4" stroke-dasharray="4 3"/>
   <path fill="${s}" d="M20 97l58-29 4 7-50 28Z"/>
   <path fill="${l}" d="M4 95l10-9 3 10Z"/>
   <path d="M82 26l4 70M79 51h12" stroke-width="4"/>
   ${t==="queen"?`<circle fill="${f}" cx="82" cy="31" r="10"/><circle fill="${s}" cx="82" cy="31" r="4"/>`:`<path fill="${s}" d="M82 12L76 32L82 47L88 32Z"/>`}
 </g>`;return`<g transform="translate(55 20)"><rect x=".5" y=".5" width="96" height="210" fill="none" stroke="${l}"/>${o}<g transform="rotate(180 48.5 105)">${o}</g>${d(e,83,11,15)}</g>`}function A({rank:t,suit:e,joker:n}){if(n)return C(n==="high");if(["king","queen","jack"].includes(t))return Z(t,e);if(t==="ace")return d(e,90,126,68);let r=Number(u[t]),i=(r>=9?[43,98,154,209]:r>=6?[43,126,209]:[48,204]).flatMap(a=>r<4?[[98,a]]:[[79,a],[131,a]]);return[3,5,9].includes(r)&&i.push([r===3?98:105,126]),[7,8,10].includes(r)&&i.push([105,r===10?70.5:84]),[8,10].includes(r)&&i.push([105,r===10?181.5:168]),i.map(([a,h])=>d(e,a,h,30,h>126)).join("")}function k({face:t}){let{rank:e,suit:n,joker:r}=t,o=u[e],i=r==="high",a=r?`<g transform="translate(6 11) scale(1.92)">${i?y:v}</g>
    <g transform="translate(10 61) scale(1.58)">${i?b:Q}</g>
    <text transform="translate(20 151) rotate(-90)" font-size="17.5" letter-spacing="1.5">JOKER</text>`:`<text x="29" y="55" font-size="61" ${e==="ten"?'textLength="49" lengthAdjust="spacingAndGlyphs"':""}>${o}</text>${d(n,29,84,42)}`;return`<svg class="paper ${n||(i?"joker joker-hi":"joker joker-lo")}" viewBox="0 0 180 252" aria-hidden="true">
   ${A(t)}
   <g fill="currentColor" text-anchor="middle" font-family="Helvetica Neue,Arial,sans-serif" font-weight="700">
    <g transform="translate(0 2)">${a}</g>
    <g transform="rotate(180 90 126) scale(.51)">${a}</g>
   </g></svg>`}var L=`<svg width="0" height="0" aria-hidden="true" style="position:absolute">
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
     ${Array.from({length:12},(t,e)=>`<ellipse ry="22" rx="7" fill="none" stroke="#fff2d9" transform="rotate(${e*30}) translate(0 -9)"/>`).join("")}
     <circle r="16" fill="#fff2d9"/><g color="#9f3434">${d("spades",0,0,20)}</g>
    </g>
   </symbol>
  </defs></svg>`,m='<svg class="back" aria-hidden="true" viewBox="0 0 112 156"><use href="#back"/></svg>';var c=(t,e)=>k({face:{rank:t,suit:e}}),$=c("jack","diamonds"),O=c("queen","hearts"),H=c("ace","spades"),x=c("three","hearts"),E=c("king","clubs"),M=c("ace","hearts");function p(t,e){return t.map((n,r)=>`<span style="--tilt:${(r-(t.length-1)/2)*e}deg">${n}</span>`).join("")}function N(){let t="";for(let n of[17,31,48,62])for(let r=0;r<15;r++)t+=`<circle cx="${16+r*12+Math.floor(r/5)*10}" cy="${n}" r="3.2" fill="#60301c"/>`;let e=(n,r,o)=>`<g transform="translate(${n} ${r})">
    <ellipse rx="12" ry="3" cx="7" fill="#552509" opacity=".4"/>
    <path d="M-3 0l-3-33h12L3 0Z" fill="${o}" stroke="#562314" stroke-opacity=".4"/>
    <ellipse cy="-33" rx="6.2" ry="3.3" fill="${o}"/>
    <path d="M-3-29l2 23" stroke="#fff" opacity=".5" stroke-width="2"/>
  </g>`;return`<svg viewBox="-4 -42 228 132" aria-hidden="true" class="board">
    <rect width="220" height="86" rx="9" fill="#924526"/>
    <rect width="220" height="79" rx="9" fill="#edb971"/>
    <path d="M7 39h206M75 8v63M145 8v63" stroke="#ae6932"/>
    ${t}${e(99,17,"#2f5378")}${e(123,17,"#2f5378")}
    ${e(159,48,"#c63327")}${e(183,48,"#c63327")}
  </svg>`}var R={pitch:p([x,$,M],18),wash:Array.from({length:11},(t,e)=>`<span style="--tilt:${e*360/11}deg">${m}</span>`).join(""),nerts:p([M,c("two","hearts"),x],12),bridge:p([H,E,O,$],16),crib:N(),tiles:[..."CAT"].map((t,e)=>`<span><i>${t}</i><sub>${e?1:3}</sub></span>`).join("")};document.body.insertAdjacentHTML("afterbegin",L);for(let t of document.querySelectorAll("[data-art]"))t.setAttribute("aria-hidden","true"),t.innerHTML=R[t.dataset.art];
