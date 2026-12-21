var $e={clubs:"\u2663",diamonds:"\u2666",hearts:"\u2665",spades:"\u2660"},vt={clubs:"Clubs",diamonds:"Diamonds",hearts:"Hearts",spades:"Spades"},ke={two:"2",three:"3",four:"4",five:"5",six:"6",seven:"7",eight:"8",nine:"9",ten:"10",jack:"J",queen:"Q",king:"K",ace:"A"};var De={hearts:!0,diamonds:!0,spades:!1,clubs:!1},kt='<svg class="jester-hat-svg is-high" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/></svg>',bt='<svg class="jester-hat-svg is-low" viewBox="0 0 24 24" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linejoin="round" stroke-linecap="round" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" d="M6.3 19.6Q12.0 18.0 17.7 19.6"/><circle cx="3.1" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="12.0" cy="3.5" r="1.55" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="20.9" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/></svg>',yt='<svg class="joker-star-svg is-high" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" stroke="none" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/></svg>',xt='<svg class="joker-star-svg is-low" viewBox="0 0 24 24" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/></svg>';function ve(t){return t?kt:bt}function wt(t){return t?yt:xt}function _t(t){let e=t?.face||t;if(!e)return{label:"?",suit:"",suitKey:"",rankKey:"",red:!1,isJoker:!1,isHighJoker:!1};if(e.kind==="joker"||e.joker){let o=String(e.joker||e.tier||"").toLowerCase()==="high";return{label:o?"High":"Low",suit:o?"\u2605":"\u2606",suitKey:o?"joker-hi":"joker-lo",rankKey:o?"high_joker":"low_joker",red:!1,isJoker:!0,isHighJoker:o}}let s=String(e.suit||"").toLowerCase(),a=String(e.rank||"").toLowerCase(),r=$e[s]||e.suit||"";return{label:ke[a]||String(e.rank||""),suit:r,suitKey:s,rankKey:a,red:s==="hearts"||s==="diamonds",isJoker:!1,isHighJoker:!1}}function Je(t,{displayMode:e="fanSide",pitchRole:s=null,trumpSuitForAccent:a=null,isMandatoryKeeper:r=!1,isMarkedDiscard:n=!1,playable:i=!1,selected:o=!1,winner:d=!1,dimmed:g=!1,compact:c=!1,back:x=!1,deckBack:w="burgundy",equalJokers:U=!1,onClick:B=null}={}){let R=i||B?"button":"div",L=document.createElement(R);if(R==="button"&&(L.type="button"),x)return L.className=`fch-card back back-${w}`+(c?" compact":"")+(i?" playable":""),L.innerHTML='<span class="back-emblem">\u2660</span>',B&&(L.onclick=B),L;let h=_t(t),S=!!s?.isTrump,H=U||h.isHighJoker,C="fch-card";if(C+=e==="cascadeTop"?" cascade-top":" fan-side",h.red&&(C+=" red"),h.suitKey&&(C+=" "+(h.isJoker&&U?"joker-equal":h.suitKey)),S){C+=" is-trump";let $=s?.effectiveTrump||a;$&&(C+=` trump-${$}`)}c&&(C+=" compact"),i&&(C+=" playable"),o&&(C+=" selected"),d&&(C+=" winner"),g&&(C+=" dimmed"),n&&(C+=" marked-discard"),L.className=C,L.setAttribute("aria-label",h.isJoker?U?"Joker":h.isHighJoker?"High Joker":"Low Joker":`${h.label} of ${vt[h.suitKey]||h.suit}`);let Z=h.label==="10",ee=h.isJoker?`<span class="rk joker-rk">${ve(H)}</span>`:`<span class="rk${Z?" is-ten":""}">${pe(h.label)}</span>`,u=h.isJoker?`<span class="sp joker-sp">${wt(H)}</span>`:`<span class="sp">${pe(h.suit)}</span>`;if(e==="cascadeTop"){let $=h.isJoker?`<span class="center-pip joker-emblem" aria-hidden="true">${ve(H)}</span>`:`<span class="center-pip" aria-hidden="true">${pe(h.suit)}</span>`;L.innerHTML=`
      <span class="cascade-strip">${ee}${u}</span>
      ${$}
    `}else{let $="";if(s?.kind==="off_jack"&&s.effectiveTrump){let Q=$e[s.effectiveTrump]||"";$=`<span class="micro-trump${De[s.effectiveTrump]?" red":""}" title="Off-Jack trump">${Q}</span>`}else if(s?.kind==="off_three"&&s.effectiveTrump){let Q=$e[s.effectiveTrump]||"";$=`<span class="micro-trump${De[s.effectiveTrump]?" red":""}" title="Off-Three trump">${Q}</span>`}let N=h.rankKey==="king"||h.rankKey==="queen"||h.rankKey==="jack",F;h.isJoker?F=c?`<span class="center-joker" aria-hidden="true">${ve(H)}</span>`:`<span class="center-pip joker-emblem" aria-hidden="true">${ve(H)}</span>`:N?F=`<span class="center-court" aria-hidden="true"><b>${h.rankKey==="king"?"\u2654":h.rankKey==="queen"?"\u2655":"\u2657"}</b><i>${pe(h.suit)}</i></span>`:F=`<span class="center-pip" aria-hidden="true">${pe(h.suit)}</span>`;let se=n?'<span class="discard-x" aria-hidden="true">\xD7</span>':"";L.innerHTML=`
      <span class="jumbo-strip">${ee}${u}${$}</span>
      ${F}
      ${se}
    `}return B&&(L.onclick=B),L}function pe(t){return String(t).replace(/[&<>"']/g,e=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"})[e])}var Lt={hearts:"M20 38C18 33 1 23 1 12A10 10 0 0 1 20 7A10 10 0 0 1 39 12C39 23 22 33 20 38Z",diamonds:"M20 0Q27 11 37 20Q27 29 20 40Q13 29 3 20Q13 11 20 0Z",spades:"M20 0C17 5 1 16 1 24C1 34 13 37 18.5 29Q18 35 12 39H28Q22 35 21.5 29C27 37 39 34 39 24C39 16 23 5 20 0Z",clubs:"M17 19A10 10 0 1 1 23 19C31 13 40 18 40 26C40 36 26 39 22 30Q22 36 28 39H12Q18 36 18 30C14 39 0 36 0 26C0 18 9 13 17 19Z"};function fe(t,e,s,a,r=!1){return`<path d="${Lt[t]}" fill="currentColor" transform="translate(${e} ${s}) rotate(${r?180:0}) scale(${a/40}) translate(-20 -20)"/>`}var $t='<path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/>',Mt='<path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linejoin="round" stroke-linecap="round" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" d="M6.3 19.6Q12.0 18.0 17.7 19.6"/><circle cx="3.1" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="12.0" cy="3.5" r="1.55" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="20.9" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/>',St='<path fill="currentColor" stroke="none" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>',Ct='<path fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>';var he="#182b44",be="#bb302d",jt="#5a2d82",X="#e5a636",Me="#fff7e1";function Et(t){let e=t?he:"#272727",s=t?X:"#ababab",a=t?jt:"#686868",r=t?X:e;return`<g transform="translate(58 36) scale(.85)">
  <g stroke="${s}" fill="none">
   <circle cx="66" cy="104" r="62" stroke-width="2"/><circle cx="66" cy="104" r="57"/>
   ${Array.from({length:30},(n,i)=>`<path d="M66 48v5" transform="rotate(${i*12} 66 104)"/>`).join("")}
  </g>
  <g stroke="${e}" stroke-linejoin="round" stroke-width="2.6">
    <path fill="${a}" d="M35 75Q23 37 1 53Q4 19 50 26Q77 1 107 12Q91 12 91 53Q131 29 129 85Q109 60 87 84L66 102Z"/>
    <path fill="${r}" d="M53 69Q78 66 93 72C92 14 118 25 121 40C109 3 60 6 53 69ZM35 76Q31 27 5 46Q34 22 49 69Z"/>
    <path fill="${a}" d="M47 106L8 122L29 133L16 159L51 149L65 184L80 150L107 161L100 127L119 108L77 109Z"/>
    <path fill="${r}" d="M47 104L29 133L48 127L65 184L80 129L96 138L84 92Z"/>
    <path fill="${s}" d="M37 79Q11 91 31 99Q16 113 35 112Q28 127 53 114L69 103L69 81Z"/>
    <path fill="${t?Me:"#fafafa"}" d="M43 78L88 68Q96 76 93 87L102 96L93 98Q93 117 74 122Q52 121 47 99Q30 91 43 78Z"/>
    <path fill="${s}" d="M32 75Q61 50 98 63L99 73Q62 63 35 84Z"/>
    <path fill="${e}" d="M74 85Q79 78 87 83L84 86Q79 83 74 85ZM69 101Q76 111 87 99Q79 116 69 101Z"/>
    <path d="M81 89h1m-29-12 1 14m18-23-2-9M43 79q12 0 10 12" fill="none"/>
    ${[[4,53],[105,12],[129,85],[8,122],[16,159],[65,184],[107,161],[119,108]].map(([n,i])=>`<circle cx="${n}" cy="${i}" r="5.2" fill="${s}"/>`).join("")}
  </g>
  <path fill="${s}" d="M67 129l7 11-7 11-7-11zM30 2l3 9 9 3-9 3-3 9-3-9-9-3 9-3z"/>
 </g>`}function At(t,e){let s=e==="spades"||e==="clubs"?he:be,a=e==="hearts"||e==="spades",n=t==="jack"?`<path fill="${a?be:"#27577c"}" d="M18 35Q-4 16 26 14Q43-2 71 19L68 35Z"/>
   <path fill="${X}" d="M31 28Q34 9 9 3Q10 15 31 28Z"/>`:`<path fill="${X}" d="M18 32L9 7L30 21L41 3L53 20L72 8L66 32Z"/><path fill="${be}" d="M41 11l5 9-5 6-5-6Z"/>`,i=`<g stroke="${he}" stroke-width="2.2" stroke-linejoin="round">
   <path fill="${s}" d="M1 101V82L33 60L80 78L94 106Z"/>
   <path fill="${X}" d="M26 35Q3 56 18 62Q6 78 21 78Q6 93 29 91L47 69L47 39Z"/>
   <path fill="${Me}" d="M34 37L63 32L66 46L72 52L65 54Q66 75 49 72L32 62L32 55Q22 51 27 45Z"/>
   <path d="M50 46q6-6 12-2m-7 3h3m-3 13l8-1M24 49l-5 11m10-1-8 14m4 1-3 9" stroke-linecap="round" fill="none"/>
   ${t==="king"?`<path fill="${X}" d="M33 54Q42 67 51 55L63 56L68 62L55 61L64 69L57 85L35 72Z"/>`:""}
   ${n}<path fill="${X}" d="M17 30L68 26V35L17 40Z"/>
   <path stroke-width="4" d="M23 35l39-4" stroke-dasharray="4 3"/>
   <path fill="${X}" d="M20 97l58-29 4 7-50 28Z"/>
   <path fill="${he}" d="M4 95l10-9 3 10Z"/>
   <path d="M82 26l4 70M79 51h12" stroke-width="4"/>
   ${t==="queen"?`<circle fill="${be}" cx="82" cy="31" r="10"/><circle fill="${X}" cx="82" cy="31" r="4"/>`:`<path fill="${X}" d="M82 12L76 32L82 47L88 32Z"/>`}
 </g>`,o=`<g transform="${a?"translate(97 0) scale(-1 1)":"translate(0 0)"}">
    ${i}<path fill="${Me}" d="M61 2H96V41L79 48L61 36Z"/>
    ${fe(e,79,21,e==="diamonds"?38:33)}</g>`;return`<g transform="translate(55 20)"><rect x=".5" y=".5" width="96" height="210" fill="none" stroke="${he}"/>${o}<g transform="rotate(180 48.5 105)">${o}</g></g>`}function Tt({rank:t,suit:e,joker:s}){if(s)return Et(s==="high");if(["king","queen","jack"].includes(t))return At(t,e);if(t==="ace")return fe(e,90,126,68);let a=Number(ke[t]),n=(a>=9?[43,98,154,209]:a>=6?[43,126,209]:[48,204]).flatMap(i=>a<4?[[98,i]]:[[79,i],[131,i]]);return[3,5,9].includes(a)&&n.push([a===3?98:105,126]),[7,8,10].includes(a)&&n.push([105,a===10?70.5:84]),[8,10].includes(a)&&n.push([105,a===10?181.5:168]),n.map(([i,o])=>fe(e,i,o,30,o>126)).join("")}function Se({face:t}){let{rank:e,suit:s,joker:a}=t,r=ke[e],n=a==="high",i=a?`<g transform="translate(6 11) scale(1.92)">${n?$t:Mt}</g>
    <g transform="translate(10 61) scale(1.58)">${n?St:Ct}</g>
    <text transform="translate(20 151) rotate(-90)" font-size="17.5" letter-spacing="1.5">JOKER</text>`:`<text x="29" y="55" font-size="61" ${e==="ten"?'textLength="49" lengthAdjust="spacingAndGlyphs"':""}>${r}</text>${fe(s,29,84,42)}`;return`<svg class="paper ${s||(n?"joker joker-hi":"joker joker-lo")}" viewBox="0 0 180 252" aria-hidden="true">
   <g class="pc-art">${Tt(t)}</g>
   <g fill="currentColor" text-anchor="middle" font-family="Helvetica Neue,Arial,sans-serif" font-weight="700">
    <g transform="translate(0 2)">${i}</g>
    <g transform="rotate(180 90 126) scale(.51)">${i}</g>
   </g></svg>`}var Ze=`<svg width="0" height="0" aria-hidden="true" style="position:absolute">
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
     <circle r="16" fill="#fff2d9"/><g color="#9f3434">${fe("spades",0,0,20)}</g>
    </g>
   </symbol>
  </defs></svg>`,Qe='<svg class="back" aria-hidden="true" viewBox="0 0 112 156"><use href="#back"/></svg>';var ne=(t,e)=>Se({face:{rank:t,suit:e}}),qe=ne("jack","diamonds"),Ht=ne("queen","hearts"),Nt=ne("ace","spades"),ze=ne("three","hearts"),Pt=ne("king","clubs"),Ue=ne("ace","hearts");function Ce(t,e){return t.map((s,a)=>`<span style="--tilt:${(a-(t.length-1)/2)*e}deg">${s}</span>`).join("")}function Bt(){let t="";for(let s of[17,31,48,62])for(let a=0;a<15;a++)t+=`<circle cx="${16+a*12+Math.floor(a/5)*10}" cy="${s}" r="3.2" fill="#60301c"/>`;let e=(s,a,r)=>`<g transform="translate(${s} ${a})">
    <ellipse rx="12" ry="3" cx="7" fill="#552509" opacity=".4"/>
    <path d="M-3 0l-3-33h12L3 0Z" fill="${r}" stroke="#562314" stroke-opacity=".4"/>
    <ellipse cy="-33" rx="6.2" ry="3.3" fill="${r}"/>
    <path d="M-3-29l2 23" stroke="#fff" opacity=".5" stroke-width="2"/>
  </g>`;return`<svg viewBox="-4 -42 228 132" aria-hidden="true" class="board">
    <rect width="220" height="86" rx="9" fill="#924526"/>
    <rect width="220" height="79" rx="9" fill="#edb971"/>
    <path d="M7 39h206M75 8v63M145 8v63" stroke="#ae6932"/>
    ${t}${e(99,17,"#2f5378")}${e(123,17,"#2f5378")}
    ${e(159,48,"#c63327")}${e(183,48,"#c63327")}
  </svg>`}var Rt={pitch:Ce([ze,qe,Ue],18),wash:Array.from({length:11},(t,e)=>`<span style="--tilt:${e*360/11}deg">${Qe}</span>`).join(""),nerts:Ce([Ue,ne("two","hearts"),ze],12),bridge:Ce([Nt,Pt,Ht,qe],16),crib:Bt(),tiles:[..."CAT"].map((t,e)=>`<span><i>${t}</i><sub>${e?1:3}</sub></span>`).join("")};document.body.insertAdjacentHTML("afterbegin",Ze);for(let t of document.querySelectorAll("[data-art]"))t.setAttribute("aria-hidden","true"),t.innerHTML=Rt[t.dataset.art];var T=class extends Error{code;constructor(e,s){super(s),this.name="InviteLinkError",this.code=e}},je="familycardhouse.com",Kt="familycardhouse";function Te(t){let e=t.trim().toLowerCase();return e.startsWith("[")&&e.endsWith("]")?e.slice(1,-1):e}function Ot(t){let e=t.split(".");if(e.length!==4)return null;let s=[];for(let a of e){if(!/^\d{1,3}$/.test(a))return null;let r=Number(a);if(!Number.isInteger(r)||r<0||r>255)return null;s.push(r)}return s}function We(t){let e=Te(t);return e==="localhost"||e==="127.0.0.1"||e==="10.0.2.2"||e==="::1"||e==="0:0:0:0:0:0:0:1"}function It(t){let e=Te(t);if(!e||We(e))return!1;let s=Ot(e);if(s)return s[0]===0&&s[1]===0&&s[2]===0&&s[3]===0||s[0]===255&&s[1]===255&&s[2]===255&&s[3]===255?!1:s[0]===10||s[0]===172&&s[1]>=16&&s[1]<=31||s[0]===192&&s[1]===168||s[0]===169&&s[1]===254||s[0]===100&&s[1]>=64&&s[1]<=127;if(e.includes(":")){let r=e.split(":",1)[0],n=Number.parseInt(r,16);return!Number.isNaN(n)&&((n&65024)===64512||(n&65472)===65152)}let a=e.endsWith(".")?e.slice(0,-1):e;for(let r of[".local",".lan",".home.arpa"])if(a.endsWith(r)){let n=a.slice(0,-r.length);if(n.length>0&&!n.startsWith(".")&&!n.endsWith(".")&&!n.includes(".."))return!0}return!1}function Fe(t,e,s){let a=Te(e);if(!a)throw new T("MISSING_HOST","The invite link is missing a host address.");let r=t==="https"?443:80,n=s?Number(s):r;if(!Number.isInteger(n)||n<1||n>65535)throw new T("INVALID_PORT","Port must be between 1 and 65535.");let i=We(a),o=It(a);if(t==="http"&&!i&&!o)throw new T("INSECURE_PUBLIC_HTTP",`Plain HTTP is only allowed for home Wi-Fi or loopback hosts. Use https:// for '${a}'.`);let d=a.includes(":")?`[${a}]`:a,g=n===r?`${t}://${d}`:`${t}://${d}:${n}`;return{scheme:t,host:a,port:n,displayString:g,isLoopback:i,isLocalNetwork:o}}function Dt(t){let e=t.trim();if(!e||/[\s\x00-\x1f\x7f]/.test(e))throw new T("INVALID_URL","Enter a valid house origin URL.");let s;try{s=new URL(e)}catch{throw new T("INVALID_URL","Enter a valid https:// or local Wi-Fi http:// origin.")}let a=s.protocol.replace(/:$/,"").toLowerCase();if(a!=="https"&&a!=="http")throw new T("UNTRUSTED_SCHEME",`Unsupported link scheme '${a}'.`);if(s.username||s.password)throw new T("EMBEDDED_CREDENTIALS","Invite links must not include embedded usernames or passwords.");return Fe(a,s.hostname,s.port)}function Ee(t){let e=t.trim();if(!e)throw new T("MISSING_INVITE_CODE","The invite link does not include a join code.");if(!/^[A-Za-z0-9_-]{4,128}$/.test(e))throw new T("INVALID_INVITE_CODE","The invite join code contains unsupported characters.");return e}function Ve(t){let e=t.trim().replace(/\/{2,}/g,"/");for(;e.length>1&&e.endsWith("/");)e=e.slice(0,-1);if(!e||e==="/")return"";e.startsWith("/")||(e=`/${e}`);let s=e.split("/").filter(Boolean);for(let a of s)if(a==="."||a===".."||!/^[A-Za-z0-9_-]+$/.test(a))throw new T("INVALID_HOUSE_PATH","The invite link contains an invalid house path.");return`/${s.join("/")}`}function Ae(t){let s=(t.startsWith("#")?t.slice(1):t).trim();return!s||s.length>512||/[\x00-\x1f\x7f]/.test(s)?null:s}function ye(t,e,s,a){let r=a?`#${a}`:"",n=s?`/join/${s}`:"/";return`${t.displayString}${e}${n}${r}`}function He(t){let e=t.trim();if(!e)throw new T("EMPTY","Paste a Family Card House invite link.");if(/[\s\x00-\x1f\x7f]/.test(e))throw new T("INVALID_URL","Invite links cannot contain spaces or control characters.");let s;try{s=new URL(e)}catch{throw new T("INVALID_URL","That does not look like a valid invite link.")}let a=s.protocol.replace(/:$/,"").toLowerCase();if(s.username||s.password)throw new T("EMBEDDED_CREDENTIALS","Invite links must not include embedded usernames or passwords.");if(a===Kt){let R=s.searchParams.get("url");if(R){let $=He(R),N=Ae(s.hash)??$.seatFragment;return{...$,seatFragment:N,destinationURL:$.destinationURL.split("#")[0]+(N?"#"+N:""),sourceKind:"custom_scheme"}}let L=s.hostname.toLowerCase(),h=s.pathname.split("/").filter(Boolean);if(L!=="join"&&h[0]?.toLowerCase()!=="join")throw new T("INVALID_URL","Custom scheme links must use familycardhouse://join.");let S=L==="join"?h[0]:h[1],H=Ee(s.searchParams.get("code")??S??""),C=s.searchParams.get("host")??s.searchParams.get("origin")??`https://${je}`,Z=Dt(C),ee=Ve(s.searchParams.get("house")??""),u=Ae(s.hash);return{origin:Z,housePath:ee,inviteCode:H,seatFragment:u,destinationURL:ye(Z,ee,H,u),sourceKind:"custom_scheme"}}if(a!=="https"&&a!=="http")throw new T("UNTRUSTED_SCHEME",`Unsupported link scheme '${a}'.`);let r=Fe(a,s.hostname,s.port),n;a==="https"?n=r.host===je||r.host.endsWith(`.${je}`)?"app_link":"direct_https":r.isLoopback?n="loopback_http":n="local_network_http";let i=s.pathname.split("/").filter(Boolean),o=Ae(s.hash);if(!i.length&&/^seat=[a-fA-F0-9]{32}$/.test(o??""))return{origin:r,housePath:"",inviteCode:"",seatFragment:o,destinationURL:ye(r,"","",o),sourceKind:n};let d=i.findIndex(R=>R.toLowerCase()==="join");if(d===-1)throw new T("MISSING_INVITE_CODE","The invite link does not include a /join path.");let g=i.slice(0,d),c=Ve(g.length>0?`/${g.join("/")}`:""),x=i.slice(d+1);if(x.length>1)throw new T("INVALID_INVITE_CODE","Unexpected path segments after /join/.");let w=s.searchParams.get("invite"),U=Ee(w??x[0]??s.searchParams.get("code")??""),B=w&&x[0]?ye(r,c,Ee(x[0]),null)+"?invite="+U+(o?"#"+o:""):ye(r,c,U,o);return{origin:r,housePath:c,inviteCode:U,seatFragment:o,destinationURL:B,sourceKind:n}}var Ye="fch_personal_prefs_v1",Ne={display_name:"",index_size:"large",handedness:"right",high_contrast:!1,appearance:"system",video_layout:"around_table",auto_join_audio:!0,auto_join_camera:!0,prefer_low_bandwidth:!1},Xe=[["standard","Standard"],["large","Large"],["extra_large","Extra Large"]],et=[["right","Right"],["left","Left"]],tt=[["system","Match device"],["dark","Dark parlor"],["light","Light card room"]],at=[["around_table","Around the table"],["top_strip","Across the top"],["side_dock","Along the side"],["floating_tiles","Floating"],["audio_only","Audio only"],["external_call","On another call"]];function st(t){let e={...Ne};for(let[s,a]of Object.entries(Ne))typeof a=="boolean"&&typeof t?.[s]=="boolean"&&(e[s]=t[s]);for(let[s,a]of Object.entries({index_size:Xe,handedness:et,appearance:tt,video_layout:at}))a.some(([r])=>r===t?.[s])&&(e[s]=t[s]);return typeof t?.display_name=="string"&&(e.display_name=t.display_name.trim().slice(0,32)),e}function Pe(){let t;try{t=JSON.parse(localStorage.getItem(Ye))}catch{}return st({...t,...window.__FCH_NATIVE_PREFS__})}var rt=globalThis.matchMedia?.("(prefers-color-scheme: dark)");function nt(t){let e=t==="system"?rt?.matches?"dark":"light":t;document.documentElement.dataset.theme=e,document.querySelector("meta[name=theme-color]")?.setAttribute("content",e==="dark"?"#0b251e":"#f1ede4")}rt?.addEventListener("change",()=>{document.documentElement.dataset.appearance==="system"&&nt("system")});function Be(t){let e=document.documentElement.dataset;e.handedness=t.handedness,e.indexSize=t.index_size,e.contrast=String(t.high_contrast),e.appearance=t.appearance,nt(t.appearance)}function Jt(t){let e=st(t);try{localStorage.setItem(Ye,JSON.stringify(e))}catch{}return window.__FCH_NATIVE_PREFS__&&(window.__FCH_NATIVE_PREFS__=e),window.fchNative?.savePersonalPrefs?.(e),Be(e),e}function p(t,e,s){let a=document.createElement(t);return e&&(a.className=e),s!=null&&(a.textContent=s),a}function le(t,e,s="Done"){let a=p("dialog","sheet");a.id=t,a.setAttribute("aria-labelledby",t+"-title");let r=p("div","sheet-head"),n=p("h2","",e);n.id=t+"-title";let i=p("button","plain",s);n.tabIndex=-1,n.autofocus=!0,i.onclick=()=>a.close();let o=p("div","sheet-body");return r.append(n,i),a.append(r,o),document.body.append(a),a.addEventListener("close",()=>a.remove(),{once:!0}),{dialog:a,head:r,heading:n,done:i,body:o}}function it({title:t,message:e,action:s,danger:a=!1}){return new Promise(r=>{let{dialog:n,done:i,body:o}=le("confirm-choice",t,"Cancel"),d=p("button","btn primary"+(a?" destructive":""),s);d.onclick=()=>n.close("yes"),o.append(p("p","",e),d),n.addEventListener("close",()=>r(n.returnValue==="yes"),{once:!0}),n.showModal(),i.focus()})}function oe(t,e,s,a,r){let n=p("div","sheet-row choice-row"),i=p("div","choices");i.setAttribute("role","radiogroup"),i.setAttribute("aria-label",e);for(let[o,d]of s){let g=p("label"),c=p("input");c.type="radio",c.name=t,c.value=o,c.checked=a===o,c.onchange=()=>r(t,o),g.append(c,p("span","",d)),i.append(g)}return n.append(p("span","",e),i),n}function ue(t,e,s,a){let r=p("label","sheet-row"),n=p("input","switch");return n.type="checkbox",n.name=t,n.checked=s,n.onchange=()=>a(t,n.checked),r.append(p("span","",e),n),r}function Ge(t,e,s,a,r){let n=p("label","sheet-row"),i=p("select");i.name=t;for(let[o,d]of s)i.add(new Option(d,o,!1,a===o));return i.onchange=()=>r(t,i.value),n.append(p("span","",e),i),n}function Zt(t){let e=t==="tiles",s=p("div",e?"deck-preview tile-preview":"deck-preview");if(s.setAttribute("aria-hidden","true"),e)for(let[a,r]of[["Q",10],["U",1],["I",1],["Z",10]]){let n=p("span","tile-piece",a);n.append(p("span","pts",r)),s.append(n)}else for(let[a,r]of[["ace","spades"],["king","hearts"],["queen","clubs"],["jack","diamonds"],["ten","spades"]])s.append(Je({rank:a,suit:r}));return s}function ot({prefs:t=Pe(),kind:e,onChange:s,solo:a=!1}={}){let{dialog:r,body:n}=le("prefs-dialog","Settings");function i(d,g){t=Jt(d?{...t,[d]:g}:Ne),s?.(t)}function o(){let d=p("label","sheet-row"),g=p("input");g.type="text",g.name="display_name",g.maxLength=32,g.value=t.display_name,g.autocomplete="given-name",g.onchange=()=>{i("display_name",g.value),g.value=t.display_name},d.append(p("span","","Your name"),g);let c=p("button","plain danger","Reset settings");c.onclick=async()=>{await it({title:"Reset settings?",action:"Reset settings",danger:!0,message:"Clear your saved name and restore card, appearance, and video settings on this device?"})&&(i(),o(),n.scrollTop=0,r.querySelector(".sheet-head button").focus())},n.replaceChildren(Zt(e),oe("index_size","Card & tile size",Xe,t.index_size,i),oe("high_contrast","Suit colors",[[!1,"Classic"],[!0,"4-Color"]],t.high_contrast,i),oe("handedness","Playing hand",et,t.handedness,i),Ge("appearance","Appearance",tt,t.appearance,i)),a?n.append(d):n.append(p("h3","","Your seat & video"),d,Ge("video_layout","Video layout",at,t.video_layout,i),ue("auto_join_audio","Join with microphone",t.auto_join_audio,i),ue("auto_join_camera","Join with camera",t.auto_join_camera,i),ue("prefer_low_bandwidth","Use less data for video",t.prefer_low_bandwidth,i)),n.append(c)}return o(),r.showModal(),r}var J={thirteen:{total:"13",target:52,title:"Both threes score 3.",math:[7,3,3],bid:8,minBids:[5,6,7],minDefault:{"3v3":6,"2v2v2":5}},ten:{total:"10",target:52,title:"Only the trump three scores 3.",math:[7,3],bid:6,minBids:[4,5,6],minDefault:{"3v3":5,"2v2v2":4}},three:{total:"4",target:11,title:"Four ways to score 1.",math:[1,1,1,1],bid:2,minBids:[2,3],minDefault:{"3v3":2,"2v2v2":2}}};function ae(t,e){return J[t].minDefault[e==="2v2v2"?"2v2v2":"3v3"]}function xe(t,e,s){let a=e==="three",r=s===6,n=t.six_player_teams==="2v2v2"?"2v2v2":"3v3",i=a?6:r&&t.deal_cards===8?8:9,o=J[e].minBids,d=r?o.includes(t.min_bid)?t.min_bid:ae(e,n):a?2:5;Object.assign(t,{points_mode:e,award_game_point:a,trump_only:!a,six_player_teams:n,deal_cards:i,keep_cards:6,min_bid:d,max_bid:Number(J[e].total),allow_moon:!a,allow_call_joker:!1,enable_cut_ritual:!1})}var Qt={pitch:{points_mode:"thirteen",target_score:52,call_partner:!0,trump_only:!0,six_player_teams:"3v3",deal_cards:9,keep_cards:6,min_bid:5,stick_dealer:!1,first_joker_high:!0,allow_call_joker:!1,low_to_captor:!1,must_bid_to_win:!0,auto_discard:!0,enable_cut_ritual:!1},tiles:{auto_challenge_all_words:!0,free_challenges:!0,extra_high_value_tiles:0,manual_count_aloud:!1},cribbage:{target_score:121,scoring_mode:"verified_auto",enable_skunk_tracking:!0},bridge:{scoring_mode:"chicago",allow_undo_agreement:!1},rolling_green:{deck_count:4,hand_size:7,include_jokers:!0},nerts:{nerts_pile_size:13,target_score:100,flip_count:3}};function ge(t,e,s){let a={...Qt[t]};for(let[r,n]of Object.entries(e||{}))n!=null&&(a[r]=n);if(t==="pitch"){s!=null&&(a.call_partner=s===5);let r=Object.hasOwn(J,a.points_mode)?a.points_mode:"thirteen";(!Number.isInteger(e?.target_score)||e.target_score<1||e.target_score>999)&&(a.target_score=J[r].target),a.six_player_teams=a.six_player_teams==="2v2v2"?"2v2v2":"3v3",s===6&&(e?.stick_dealer==null&&(a.stick_dealer=!0),e?.min_bid==null&&(a.min_bid=ae(r,a.six_player_teams))),xe(a,r,s)}return a}function me(t){return J[t.points_mode].total+"-point"}function lt(t,e,s){let a=ge(t,e,s),r=(...n)=>n.filter(Boolean).join(" \xB7 ");switch(t){case"pitch":return r(me(a)+" to "+a.target_score,s===6&&(a.six_player_teams==="2v2v2"?"Three teams of 2":"Two teams of 3"),s===6&&a.points_mode!=="three"&&(a.deal_cards===8?"8 each + 6 kitty":"9 each, no kitty"),a.low_to_captor?"Trick winner takes low":a.points_mode==="three"?"Low takes itself":"Two takes itself",a.points_mode!=="three"&&(a.first_joker_high?"Equal jokers":"High & low jokers"),s===6&&"Min bid "+a.min_bid,s===6&&(a.stick_dealer?"Stick dealer":"All pass redeals"),a.must_bid_to_win?"Bid to win":"First to "+a.target_score);case"tiles":{let n=["q","z","x"].map(i=>[i,a.extra_high_value_tiles+(a["extra_"+i]||0)]);return r(a.auto_challenge_all_words?"Check every word":a.free_challenges?"Free challenges":"Miss a challenge, lose a turn",n.filter(([,i])=>i).map(([i,o])=>"+"+o+" "+i.toUpperCase()).join(", "),a.manual_count_aloud?"Count aloud":"Automatic scoring")}case"cribbage":return r(a.target_score+" holes",a.scoring_mode==="count_aloud"?"Count aloud with Muggins":"Automatic count",a.enable_skunk_tracking&&"Skunks");case"bridge":return r(a.scoring_mode==="rubber"?"Rubber":"Chicago",a.deals_per_match&&a.deals_per_match+" deals",a.allow_undo_agreement?"Table-agreed takebacks":"No takebacks");case"rolling_green":return r(a.deck_count+" decks "+(a.include_jokers?"with jokers":"without jokers"),a.hand_size+" cards each");case"nerts":return r(a.nerts_pile_size+"-card pile","Flip "+a.flip_count,"Play to "+a.target_score);default:return""}}function ct(t,e,s){let a=p("div","vignette");return a.setAttribute("role","img"),a.setAttribute("aria-label",t),a.innerHTML=`<svg viewBox="0 0 340 ${e}" aria-hidden="true" fill="none" stroke-linejoin="round" stroke-linecap="round">${s}</svg>`,a}function I(t,e,s,a,r=0){return`<g transform="translate(${s} ${a}) rotate(${r})">
    <rect x="-21" y="-19" rx="5" width="42" height="42" fill="#9e6336"/>
    <rect x="-21" y="-22" rx="5" width="42" height="42" fill="#f3d29d" stroke="#c58c54"/>
    <path fill="none" d="M-19 8v-24q0-4 4-4h30" stroke="#fff2cd" stroke-width="1.6"/>
    <text x="-14" y="6" fill="#342417" font-size="27" font-weight="600">${t}</text>
    <text x="18" y="16" text-anchor="end" fill="#342417" font-size="13" font-weight="650">${e}</text>
  </g>`}function qt(t){return ct(t?t+" extra sets of Q, Z and X joining the bag":"Q, Z and X resting outside the bag",135,`
    <g class="raised-art">
      <path d="M228 53c-11-10-17-28-9-30q17 5 32 1t34 1q17-3 24 2l-15 28q53 74-31 71-88 7-35-73Z" fill="#35836e" stroke="#195442" stroke-width="1.4"/>
      <path d="M233 57q-24 55 9 66-44-7-9-66m49-1q3 47-13 68 59 1 13-68" fill="#1e6553"/>
      <path d="M220 25q39-15 87 2-45 13-87-2" fill="#103d32"/>
      <path d="M230 49q29 10 65 1m-61 5q30 9 61 0q26 0 25 24m-30-25q16 1 18 33" stroke="#e0c596" stroke-width="3"/>
      ${t>1?`
        <g transform="translate(15 4) scale(.94)">
          ${I("Q",10,40,50,-8)}${I("Z",10,96,39,4)}${I("X",8,151,30,11)}
          ${I("Q",10,58,108,6)}${I("Z",10,114,96,-6)}${I("X",8,169,86,10)}
        </g>`:t?`
        ${I("Q",10,82,72,-12)}${I("Z",10,140,52,6)}${I("X",8,202,36,14)}`:`
        ${I("Q",10,46,86,-6)}${I("Z",10,100,84,5)}${I("X",8,154,86,-4)}`}
    </g>`)}function zt(){return ct("Z, I and P on a triple word score beside a shared paper sheet where 76 is crossed out and 118 is written beneath it.",132,`
    <g class="raised-art">
      <rect x="53" y="15" width="48" height="70" rx="4" fill="#973944"/>
      <text x="77" y="32" text-anchor="middle" fill="white" font-size="14" font-weight="700">3W</text>
      ${I("Z",10,29,60)}${I("I",1,77,60)}${I("P",3,125,60)}
      <g transform="translate(190 9) rotate(3 68 53)">
        <path d="M0 0h136v118H0z" fill="#fffcf5" stroke="#d6d0bf"/>
        <path d="M67 9q-2 41 0 97" stroke="#626961"/>
        <g font-family="Georgia,serif" font-style="italic" font-size="19" fill="#283d54" text-anchor="middle">
          <text x="33" y="28">You</text><text x="102" y="28">Jo</text>
          <text x="33" y="59">76</text><text x="102" y="59">89</text>
          <text x="33" y="94" font-size="24">118</text>
        </g>
        <path d="M15 63l37-21" stroke="#283d54" stroke-width="1.8"/>
      </g>
    </g>`)}function Ut(t,e,s,a,r,n){let i=p("div","sheet-row"),o=p("div","stepper"),d=p("input");d.type="number",d.inputMode="numeric",d.min=a,d.max=r,d.value=s,d.required=!0,d.name=t,d.setAttribute("aria-label",e);let g=p("button","","\u2212"),c=p("button","","+");function x(){g.disabled=d.valueAsNumber<=a,c.disabled=d.valueAsNumber>=r,d.validity.valid&&n(t,d.valueAsNumber)}return g.setAttribute("aria-label","Decrease "+e.toLowerCase()),c.setAttribute("aria-label","Increase "+e.toLowerCase()),g.onclick=()=>{d.stepDown(),x()},c.onclick=()=>{d.stepUp(),x()},d.oninput=x,g.disabled=s<=a,c.disabled=s>=r,o.append(g,d,c),i.append(p("span","",e),o),i}function Vt({body:t,head:e,done:s,cancel:a,rules:r,readOnly:n,solo:i,seats:o,onChange:d}){e.insertAdjacentHTML("afterbegin",`<svg class="fan" viewBox="0 0 134 126" aria-hidden="true">
          <use href="#pr-back" transform="translate(2 31) rotate(-24 35 40) scale(.64)"/>
          <use href="#pr-face-JD" transform="translate(32 8) rotate(-6 32 43) scale(.66)"/>
          <use href="#pr-face-AS" transform="translate(57 15) rotate(15 36 45) scale(.69)"/>
        </svg>`);let g=p("div","pitch-settings"),c=l=>g.querySelector(l),x=l=>[...g.querySelectorAll(l)],w={...r},U=o,B=w.target_score!==J[w.points_mode].target,R=o===6&&w.min_bid!==ae(w.points_mode,w.six_player_teams),L=o===6&&w.stick_dealer===!1;g.innerHTML=String.raw`
    <svg class="defs" aria-hidden="true" xmlns="http://www.w3.org/2000/svg">
    <defs>
      <symbol id="pr-down" viewBox="0 0 24 24"><path d="m5 9 7 7 7-7"/></symbol>

      <symbol id="pr-heart" viewBox="0 0 24 24"><path d="M12 22.6C10 19.3.6 13.4.6 7.7.6.9 8.2-1 12 5.2 15.8-1 23.4.9 23.4 7.7c0 5.7-9.4 11.6-11.4 14.9Z"/></symbol>
      <symbol id="pr-diamond" viewBox="0 0 24 24"><path d="M12 .2Q16 6.9 21.2 12L12 23.8 2.8 12Q8 6.3 12 .2Z"/></symbol>
      <symbol id="pr-spade" viewBox="0 0 24 24"><path d="M12 .3C10.1 3.7 1 8.7 1 14a5.6 5.6 0 0 0 10 3.3c-.2 3.1-1.8 4.8-4.1 5.9h10.2c-2.3-1.1-3.9-2.8-4.1-5.9A5.6 5.6 0 0 0 23 14C23 8.7 13.9 3.7 12 .3Z"/></symbol>
      <symbol id="pr-club" viewBox="0 0 24 24"><path d="M12 .6C6.5.6 4 7.4 8.9 10.6 3.5 8 .4 11.2.4 15c0 5.6 7.2 7.5 10.5 2.5-.1 2.3-1 4.4-3.8 5.8H17c-2.8-1.4-3.7-3.5-3.8-5.8 3.3 5 10.4 3.1 10.4-2.5 0-3.8-3.1-7-8.5-4.4C20 7.4 17.5.6 12 .6Z"/></symbol>
      <pattern id="pr-lattice" width="16" height="16" patternUnits="userSpaceOnUse">
        <path fill="#1a5942" d="M0 0h16v16H0z"/><path stroke="#f2ebcf" stroke-width="1" fill="none" d="M0 0l16 16M0 16 16 0"/><circle cx="8" cy="8" r="2.7" fill="#f2ebcf"/>
      </pattern>
      <g id="pr-back">
        <rect x="1" y="1" width="98" height="138" rx="8" fill="#fffdf5" stroke="#c2c5b9" stroke-width="2"/>
        <rect x="7" y="7" width="86" height="126" rx="4" fill="url(#pr-lattice)" stroke="#134330" stroke-width="3"/>
        <path fill="#ffffe9" stroke="#1a5942" stroke-width="3" d="M50 30 78 70 50 110 22 70Z"/>
        <use href="#pr-club" x="35" y="55" width="30" height="30" fill="#1a5942"/>
      </g>

      <!-- A two-way court portrait, engraved in four inks. -->
      <g id="pr-knave-head" stroke="#182c3a" stroke-linejoin="round" stroke-linecap="round" stroke-width="1.7">
        <path fill="#ffe0b1" d="M37 20l18-2 3 9-4 11 3 6-10 6-6-4 1-6-5-1v-5l-4-2 4-5Z"/>
        <path fill="#102c3d" d="M37 21q-7 4-6 11l-2 7 6 3-2-9 4-5m16-10c8-1 9 7 7 12 0 7 6 7 2 13-7 4-11-3-11-7l1-8-4 2v-8Z"/>
        <path d="M54 24c4 2-2 14 6 15m-3-15c3 3 0 8 3 11M32 36v2" fill="none" stroke="#fff9dd" stroke-width="1.3"/>
        <path d="M37.5 25l5-1 3 2m-7 2h3m-3 7h4" fill="none" stroke-width="1.45"/>
        <circle cx="40" cy="28" r="1.3" fill="#152e39"/>
        <path fill="var(--cap,#c43340)" d="M32 22Q24 10 38 10l20 1 3 9-13-3Z"/>
        <path fill="#f6cb6d" d="M32 20q16-8 27-3l-1 5-9-1-17 4Z"/>
      </g>
      <g id="pr-court-frame" fill="#fffaf0" stroke="#182c3a" stroke-width="2.4" stroke-linejoin="round">
        <path d="M26 6H95V87H74V134H5V53H26Z"/>
      </g>
      <g id="pr-doublet" stroke="#182c3a" stroke-width="1.9" stroke-linejoin="round">
        <path fill="#235475" d="M6 70V54H26L39 43H56L65 49H94V70Z"/>
        <path fill="#c63140" d="M6 70V54H29L48 70ZM55 47L65 48 84 70H72Z"/>
        <path fill="#f6cc77" d="M34 44L72 64 68 70 27 51ZM78 60L87 44 93 47 83 66Z"/>
        <path fill="#fffbeb" d="M36 43L40 39 47 44 56 39 60 43 51 52Z"/>
        <path stroke="#fff2c8" fill="none" d="M9 58L22 67M18 57L31 67M63 55L73 66"/>
        <path stroke-width="1.5" fill="none" d="M34 49L63 65M94 52H91"/>
        <path fill="#f2c25d" d="M67 69Q68 55 79 56L86 69Z"/>
      </g>
      <g id="pr-clasp" stroke="#172f42" stroke-width="2">
        <circle cx="50" cy="70" r="8" fill="#f6c870"/>
        <circle cx="50" cy="70" r="3.5" fill="#af293b"/>
      </g>
      <g id="pr-motley" stroke="#1b3445" stroke-linecap="round" stroke-linejoin="round" stroke-width="2.35">
        <path fill="#244d79" d="M29 43Q7 23 13 12C15 8 31 7 43 26Q53-1 72 11L58 40Z"/>
        <path fill="#cc3143" d="M15 36q1-26 25-12 1-9 16-13l-5 15q29-21 34 12L67 48 29 50Z"/>
        <path fill="#266b7f" d="M41 39Q68 4 81 24 65 23 66 51L40 43Z"/>
        <path fill="#e4b55f" d="M28 74L9 69l9 23 18-3 14 20 15-18 17 2 9-25-21 6-20-9Z"/>
        <path fill="#c42b3e" d="m18 80 21-12h21l22 12-19 4-13 18-15-18Z"/>
        <path fill="#275582" d="M34 75l16 26 16-26-16 9Z"/>
        <path fill="#fff7d8" d="m22 66 18 6 21-2 16-4-7 16-10-2-10 9-9-9-11 2Z"/>
        <path fill="#1d435c" d="M27 43C15 62 23 72 42 68l23 1q22-2 8-25Z"/>
        <path fill="#ffe4bc" d="M30 41q-8 9 0 19c1 9 17 20 20 20s19-11 20-20q9-10 0-19Z"/>
        <path fill="#ffe4bc" d="M18 35l8-3 16 5 10-13 7 13 15-6 8 4-10 13q-23-9-44 0Z"/>
        <path fill="#e7b964" d="M27 40q24-7 46 0l-1 8q-22-8-44 0Z"/>
        <path fill="#b5293f" stroke-width="1.6" d="m50 31 5 8-5 7-5-7Z"/>
        <path fill="none" d="M33 53q5-6 11 0m12 0q5-6 11 0M39 63q12 15 22 0"/>
        <circle cx="50" cy="58" r="4.4" stroke-width="1.6" fill="#ca3243"/>
        <path d="m33 57 4 4m30-4-4 4" stroke="#d85946" stroke-width="3.5"/>
        <g fill="#f7cf78">
          <circle cx="13" cy="34" r="5"/><circle cx="84" cy="35" r="5"/><circle cx="54" cy="10" r="5"/>
          <circle cx="19" cy="93" r="4"/><circle cx="81" cy="93" r="4"/>
        </g>
        <text x="50" y="131" fill="#213545" text-anchor="middle" stroke="none" font-family="Georgia,serif" font-size="22" font-weight="bold" textLength="88" lengthAdjust="spacingAndGlyphs">JOKER</text>
      </g>
      <filter id="pr-mono" color-interpolation-filters="sRGB"><feColorMatrix type="saturate" values="0"/></filter>
      <g id="pr-mini-fan">
        <rect x="-15" y="-11" width="15" height="21" rx="2.5" fill="#f7f3e5" stroke="#103628" stroke-width="1.2" transform="rotate(-14 -7 0)"/>
        <rect x="0" y="-11" width="15" height="21" rx="2.5" fill="#f7f3e5" stroke="#103628" stroke-width="1.2" transform="rotate(14 7 0)"/>
        <rect x="-8.5" y="-12" width="17" height="24" rx="2.7" fill="#fffdf6" stroke="#103628" stroke-width="1.35"/>
      </g>
      <g id="pr-mini-back">
        <rect x="0" y="0" width="22" height="31" rx="3.2" fill="#fffdf5" stroke="#103628" stroke-width="1.35"/>
        <rect x="2.6" y="2.6" width="16.8" height="25.8" rx="1.8" fill="url(#pr-lattice)" stroke="#134330" stroke-width="1.1"/>
      </g>
      <g id="pr-faces"></g>
    </defs>
    </svg>
    <div class="play">
      <h2><label for="pr-points">Play to</label></h2>
      <span id="pr-message" role="alert"></span>
      <label class="target">
        <input id="pr-points" type="text" name="target_score" autocomplete="off" inputmode="numeric" enterkeyhint="done"
          required pattern="\s*0*[1-9][0-9]{0,2}\s*" aria-label="Play to" aria-describedby="pr-message" spellcheck="false" value="52">
        <span>points</span>
      </label>
    </div>

    <section class="rule-block scoring" aria-labelledby="pr-mode-title">
      <div class="heading">
        <h2 id="pr-mode-title">Points per hand</h2>
        <div class="options-grid" role="radiogroup" aria-labelledby="pr-mode-title">
        <label class="choice"><input type="radio" name="points_mode" value="thirteen" checked><span>13-point</span></label>
        <label class="choice"><input type="radio" name="points_mode" value="ten" ><span>10-point</span></label>
        <label class="choice"><input type="radio" name="points_mode" value="three" ><span>4-point</span></label>
        <i class="joins" aria-hidden="true"></i>
      </div>
      </div>
      <div class="pr-felt">
        <div class="intro">
          <h3 id="pr-counter" aria-live="polite"></h3>
          <div class="deck">
            <span><svg aria-hidden="true" viewBox="0 0 24 24"><use href="#pr-heart"/></svg>Hearts trump</span>
            <span id="pr-size"></span><span id="pr-suits"></span>
          </div>
        </div>
        <div class="stage">
          <figure class="pane lineup" role="img">
            <div class="pr-place"><span class="pr-card" data-card="AH" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AH"/></svg></span><span class="val">+1</span></div>
            <div class="pr-place"><span class="pr-card" data-card="JH" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-JH"/></svg></span><span class="val">+1</span></div>
            <div class="pr-place"><span class="pr-card" data-card="JD" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-JD"/></svg></span><span class="val">+1</span></div>
            <div class="pr-place"><span class="pr-card" data-card="joker" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-joker"/></svg></span><span class="val">+1</span></div>
            <div class="pr-place"><span class="pr-card second" data-card="joker" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-joker"/></svg></span><span class="val">+1</span></div>
            <div class="pr-place"><span class="pr-card" data-card="10H" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-10H"/></svg></span><span class="val">+1</span></div>
            <div class="pr-place treble"><span class="pr-card" data-card="3H" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-3H"/></svg></span><span class="val">+3</span></div>
            <div class="pr-place treble off3"><span class="pr-card" data-card="3D" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-3D"/></svg></span><span class="val">+3</span></div>
            <div class="pr-place"><span class="pr-card" data-card="2H" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-2H"/></svg></span><span class="val">+1</span></div>
          </figure>
          <div class="pane classic" inert>
            <figure class="trumps" role="img" aria-label="High, the highest trump dealt, shown by the ace of hearts. Jack of hearts. Low, the lowest trump dealt, shown by the two of hearts. One point each.">
              <div class="pr-place"><span class="pr-card" data-card="AH" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AH"/></svg></span><span class="val">High <b>+1</b></span></div>
              <div class="pr-place"><span class="pr-card" data-card="JH" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-JH"/></svg></span><span class="val">Jack <b>+1</b></span></div>
              <div class="pr-place"><span class="pr-card" data-card="2H" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-2H"/></svg></span><span class="val">Low <b>+1</b></span></div>
            </figure>
            <div class="game">
              <div class="game-title"><strong>Game <b>+1</b></strong><span>Most pips taken across all suits</span></div>
              <figure class="pips" role="img" aria-label="In every suit a ten counts 10 pips, ace 4, king 3, queen 2, jack 1.">
                <div class="pr-place"><span class="pr-card" data-card="pip-10S" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-10S"/></svg></span><span class="worth">10 pips</span></div>
                <div class="pr-place"><span class="pr-card" data-card="pip-AH" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-AH"/></svg></span><span class="worth">4 pips</span></div>
                <div class="pr-place"><span class="pr-card" data-card="pip-KC" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-KC"/></svg></span><span class="worth">3 pips</span></div>
                <div class="pr-place"><span class="pr-card" data-card="pip-QD" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-QD"/></svg></span><span class="worth">2 pips</span></div>
                <div class="pr-place"><span class="pr-card" data-card="pip-JS" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-JS"/></svg></span><span class="worth">1 pip</span></div>
              </figure>
            </div>
          </div>
        </div>
        <div class="tally">
          <div class="eq-note stack">
            <p class="pane" data-points-pane="13">The off-jack (J♦) and off-three (3♦) are trump.</p>
            <p class="pane" data-points-pane="10">J♦ stays trump. 3♦ plays as a plain diamond (0).</p>
            <p class="pane" data-points-pane="4">Highest &amp; lowest trump dealt <span class="break">· </span><span>no jokers, off-jack or scoring threes.</span></p>
          </div>
          <div class="equation stack"></div>
        </div>
      </div>
    </section>

    <section class="rule-block teams six-only" aria-labelledby="pr-teams-title">
      <div class="heading">
        <h2 id="pr-teams-title">Teams</h2>
        <div class="options-grid" role="radiogroup" aria-labelledby="pr-teams-title">
          <label class="choice"><input type="radio" name="six_player_teams" value="3v3" checked><span>Two teams of 3</span></label>
          <label class="choice"><input type="radio" name="six_player_teams" value="2v2v2"><span>Three teams of 2</span></label>
          <i class="joins" aria-hidden="true"></i>
        </div>
      </div>
      <div class="lesson">
        <figure class="oval-felt" id="pr-teams-fig" role="img">
          <svg viewBox="0 0 292 162" aria-hidden="true">
            <rect x="3" y="3" width="286" height="156" rx="78" fill="var(--baize)" stroke="var(--oval-border)" stroke-width="1.5"/>
            <rect x="10" y="10" width="272" height="142" rx="71" fill="none" stroke="#c4e9d655" stroke-width="1"/>
            <g class="teams-3v3">
              <polygon points="146,133 56,54 236,54" fill="none" stroke="#adf0c9" stroke-width="2.2" stroke-linejoin="round" opacity=".92"/>
              <polygon points="146,29 56,108 236,108" fill="none" stroke="#fffdf4" stroke-width="1.8" stroke-dasharray="4 4" stroke-linejoin="round" opacity=".62"/>
              <g class="pr-seat-pill pill-cream" transform="translate(146 133)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Pat</text></g>
              <g class="pr-seat-pill pill-cream" transform="translate(56 54)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Jo</text></g>
              <g class="pr-seat-pill pill-cream" transform="translate(236 54)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Sam</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(146 29)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Ed</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(56 108)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">May</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(236 108)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Lou</text></g>
            </g>
            <g class="teams-2v2v2">
              <line x1="56" y1="54" x2="236" y2="108" stroke="#fffdf4" stroke-width="2" stroke-dasharray="4.5 4.5" opacity=".7"/>
              <line x1="56" y1="108" x2="236" y2="54" stroke="#adf0c9" stroke-width="2.4" opacity=".92"/>
              <line x1="146" y1="29" x2="146" y2="133" stroke="#fffdf4" stroke-width="2.4" opacity=".94"/>
              <g class="pr-seat-pill pill-cream" transform="translate(146 133)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Pat</text></g>
              <g class="pr-seat-pill pill-cream" transform="translate(146 29)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Ed</text></g>
              <g class="pr-seat-pill pill-mint" transform="translate(56 108)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">May</text></g>
              <g class="pr-seat-pill pill-mint" transform="translate(236 54)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Sam</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(56 54)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Jo</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(236 108)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Lou</text></g>
            </g>
          </svg>
        </figure>
        <div class="stack">
          <div class="pane" data-when="teams-3v3">
            <h3>Alternating seats, two teams.</h3>
            <p>Every player sits between two opponents so tricks stay contested. All three teammates pool points on a two-column score sheet.</p>
          </div>
          <div class="pane" data-when="teams-2v2v2" inert>
            <h3>Opposite partners, three pairs.</h3>
            <p>Your partner sits straight across from you. Both defending pairs try to set the bidder, but each pair keeps only the points it takes.</p>
          </div>
        </div>
      </div>
    </section>

    <section class="rule-block deal six-only" aria-labelledby="pr-deal-title">
      <div class="heading">
        <h2 id="pr-deal-title">The deal</h2>
        <div class="pr-deal-controls">
          <div class="options-grid pane" role="radiogroup" aria-labelledby="pr-deal-title">
            <label class="choice"><input type="radio" name="deal_cards" value="9" checked><span>9 each, no kitty</span></label>
            <label class="choice"><input type="radio" name="deal_cards" value="8"><span>8 each + 6 kitty</span></label>
            <i class="joins" aria-hidden="true"></i>
          </div>
          <span class="no-kitty-lock pane" inert>6 each · 16 undealt</span>
        </div>
      </div>
      <div class="lesson">
        <figure class="oval-felt" id="pr-deal-fig" role="img">
          <svg viewBox="0 0 292 162" aria-hidden="true">
            <rect x="3" y="3" width="286" height="156" rx="78" fill="var(--baize)" stroke="var(--oval-border)" stroke-width="1.5"/>
            <rect x="10" y="10" width="272" height="142" rx="71" fill="none" stroke="#c4e9d655" stroke-width="1"/>
            <!-- Six fixed seat fans: identical geometry across all three deal states -->
            <g class="pr-fan" transform="translate(146 27)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(56 52)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(236 52)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(56 110)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(236 110)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(146 135)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <!-- Empty kitty slot (9 each, no kitty) -->
            <g class="deal-none">
              <rect x="135" y="61" width="22" height="31" rx="3.2" fill="none" stroke="#c4e9d6" stroke-width="1.4" stroke-dasharray="3.5 3" opacity=".62"/>
              <text x="146" y="105" text-anchor="middle" fill="#c9e4d5" font-size="11.5" font-weight="580" opacity=".88">No kitty</text>
            </g>
            <!-- Uncovered 6-card kitty + clean +6 delta on bottom chair -->
            <g class="deal-kitty">
              <g transform="translate(131 60)">
                <use href="#pr-mini-back" transform="translate(0 3) rotate(-6 11 15)"/>
                <use href="#pr-mini-back" transform="translate(4 1.5)"/>
                <use href="#pr-mini-back" transform="translate(8 0) rotate(5 11 15)"/>
              </g>
              <g transform="translate(173 75)">
                <rect x="-11" y="-10" width="22" height="20" rx="10" fill="#adf0c9"/>
                <text y="4.2" text-anchor="middle" fill="#0c3c2b" font-size="12" font-weight="780">6</text>
              </g>
              <path d="M146 95 L146 115 M141 110 L146 116 L151 110" stroke="#adf0c9" stroke-width="2.4" fill="none" stroke-linecap="round" stroke-linejoin="round"/>
              <g transform="translate(182 135)">
                <rect x="-16" y="-11" width="32" height="22" rx="11" fill="#adf0c9"/>
                <text y="4.2" text-anchor="middle" fill="#0c3c2b" font-size="12.5" font-weight="780">+6</text>
              </g>
            </g>
            <!-- 4-point classic: 6 each, 16 undealt face down -->
            <g class="deal-classic">
              <g transform="translate(131 61)">
                <use href="#pr-mini-back" transform="translate(0 3) rotate(-6 11 15)"/>
                <use href="#pr-mini-back" transform="translate(4 1.5)"/>
                <use href="#pr-mini-back" transform="translate(8 0) rotate(5 11 15)"/>
              </g>
              <g transform="translate(176 76)">
                <rect x="-14" y="-10" width="28" height="20" rx="10" fill="#0f382b" stroke="#c4e9d688" stroke-width="1.2"/>
                <text y="4.2" text-anchor="middle" fill="#fffdf4" font-size="11.5" font-weight="720">16</text>
              </g>
              <text x="146" y="106" text-anchor="middle" fill="#c9e4d5" font-size="11.5" font-weight="580">Left face down</text>
            </g>
          </svg>
        </figure>
        <div class="stack">
          <div class="pane" data-when="deal-9">
            <h3>All 54 cards dealt out.</h3>
            <p>Nine cards go to every chair with nothing left in the middle. After trump is named, off-suits sweep away and you play the trumps you hold (up to six).</p>
          </div>
          <div class="pane" data-when="deal-8-3v3" inert>
            <h3>Bidder and teammates share a 6-card kitty.</h3>
            <p>Eight cards go to each chair and six wait face down in the middle. After trump is named, the bidder and both teammates look through all six—passing the kitty to fill each hand—and burn extras over six.</p>
          </div>
          <div class="pane" data-when="deal-8-2v2v2" inert>
            <h3>Bidder and partner share a 6-card kitty.</h3>
            <p>Eight cards go to each chair and six wait face down in the middle. After trump is named, the bidder and opposite partner look through all six—passing the kitty to fill each hand—and burn extras over six.</p>
          </div>
          <div class="pane" data-when="deal-6" inert>
            <h3>Six cards each, sixteen left face down.</h3>
            <p>From a 52-card deck, thirty-six cards go out and sixteen stay untouched in the middle. Play the six cards you’re dealt.</p>
          </div>
        </div>
      </div>
    </section>

    <section class="rule-block low" aria-labelledby="pr-two-title">
      <div class="heading">
        <h2 id="pr-two-title">Two of trump</h2>
        <div class="options-grid" role="radiogroup" aria-labelledby="pr-two-title">
        <label class="choice"><input type="radio" name="low_to_captor" value="false" checked><span>Two takes itself</span></label>
        <label class="choice"><input type="radio" name="low_to_captor" value="true" ><span>Trick winner</span></label>
        <i class="joins" aria-hidden="true"></i>
      </div>
      </div>
      <div class="lesson">
        <figure class="trick" role="img">
          <div class="seat">May<small>plays 2♥</small></div>
          <div class="pr-played"><span class="pr-card" data-card="2H" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-2H"/></svg></span><span class="pr-card" data-card="AH" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AH"/></svg></span></div>
          <div class="seat">Pat<small>wins trick</small></div>
          <svg class="trail" viewBox="0 0 186 36" aria-hidden="true" preserveAspectRatio="none">
            <path class="to-may" d="M60 8Q50 24 25 18m9-6-10 6 7 9"/>
            <path class="to-pat" d="M62 8C79 36 131 35 160 18m-11-3 12 3-5 11"/>
          </svg>
          <span class="award">+1</span>
        </figure>
        <div class="stack">
          <div class="pane" data-when="self">
            <h3>May keeps the point.</h3>
            <p>Pat’s ace wins the trick, but May gets the low point for playing the two.</p>
          </div>
          <div class="pane" data-when="trick">
            <h3>Pat takes the point.</h3>
            <p>Pat’s ace beats May’s two. The low point goes to whoever wins the trick.</p>
          </div>
          <div class="pane" data-when="low-self" inert>
            <h3>May keeps the point.</h3>
            <p>Pat’s ace wins the trick. May scores for playing the lowest trump.</p>
          </div>
          <div class="pane" data-when="low-trick" inert>
            <h3>Pat takes the point.</h3>
            <p>May plays the lowest trump. Pat wins the trick and gets the low point.</p>
          </div>
        </div>
      </div>
    </section>
    <details><summary class="more">
      <span>House variations</span><svg class="icon caret" aria-hidden="true"><use href="#pr-down"/></svg>
    </summary>
    <div class="fold">
      <div class="fold-inner">
        <section class="rule-block jokers" aria-labelledby="pr-rank-title">
          <div class="heading">
            <h2 id="pr-rank-title">Jokers</h2>
            <div class="joker-controls">
              <div class="options-grid pane" role="radiogroup" aria-labelledby="pr-rank-title">
        <label class="choice"><input type="radio" name="first_joker_high" value="true" checked><span>Equal</span></label>
        <label class="choice"><input type="radio" name="first_joker_high" value="false" ><span>High &amp; low</span></label>
        <i class="joins" aria-hidden="true"></i>
      </div>
              <span class="no-jokers pane" inert>Standard 52-card deck</span>
            </div>
          </div>
          <div class="lesson">
            <div class="stack">
              <figure class="pane jack-row" role="img">
                <span class="pr-card" data-card="JD" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-JD"/></svg></span><span class="pr-card" data-card="joker" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-joker"/></svg></span><span class="pr-card second" data-card="joker" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-joker"/></svg></span><span class="pr-card" data-card="10H" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-10H"/></svg></span>
                <div class="rank-names">
                  <span>Off-jack</span><span class="tied">Equal</span><strong>High</strong><strong>Low</strong><span>Ten</span>
                </div>
              </figure>
              <figure class="pack pane" inert role="img" aria-label="The four suits of a standard 52-card deck.">
                <span class="pr-card" style="--tilt:-24deg" data-card="AS" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AS"/></svg></span><span class="pr-card" style="--tilt:-8deg" data-card="AH" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AH"/></svg></span><span class="pr-card" style="--tilt:8deg" data-card="AC" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AC"/></svg></span><span class="pr-card" style="--tilt:24deg" data-card="AD" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AD"/></svg></span>
              </figure>
            </div>
            <div class="stack">
              <div class="pane" data-when="equal">
                <h3>First joker played wins.</h3>
                <p>Both rank just below the off‑jack. If both land in one trick, the first beats the second.</p>
              </div>
              <div class="pane" data-when="high">
                <h3>High always beats low.</h3>
                <p>The color joker beats the gray one, even if the gray joker hits the table first.</p>
              </div>
              <div class="pane" data-when="none">
                <h3>Four suits, no jokers.</h3>
                <p>The ten of hearts sits right below the jack of hearts. Each jack stays in its own suit.</p>
              </div>
            </div>
          </div>
        </section>
        <section class="rule-block min-bid six-only" aria-labelledby="pr-minbid-title">
          <div class="heading">
            <h2 id="pr-minbid-title">Minimum bid</h2>
            <div class="options-grid" id="pr-minbid-opts" role="radiogroup" aria-labelledby="pr-minbid-title">
              <label class="choice"><input type="radio" name="min_bid" value="5"><span>5</span></label>
              <label class="choice"><input type="radio" name="min_bid" value="6" checked><span>6</span></label>
              <label class="choice"><input type="radio" name="min_bid" value="7"><span>7</span></label>
              <i class="joins" aria-hidden="true"></i>
            </div>
          </div>
          <div class="lesson">
            <figure class="auction-tray" id="pr-minbid-fig" role="img">
              <div class="tray-label">Opening auction</div>
              <div class="bid-chips" id="pr-bid-chips"></div>
            </figure>
            <div class="stack">
              <div>
                <h3 id="pr-minbid-head">Opening bids start at 6.</h3>
                <p id="pr-minbid-copy"></p>
              </div>
            </div>
          </div>
        </section>
        <section class="rule-block all-pass six-only" aria-labelledby="pr-pass-title">
          <div class="heading">
            <h2 id="pr-pass-title">If everyone passes</h2>
            <div class="options-grid" role="radiogroup" aria-labelledby="pr-pass-title">
              <label class="choice"><input type="radio" name="stick_dealer" value="true" checked><span>Stick the dealer</span></label>
              <label class="choice"><input type="radio" name="stick_dealer" value="false"><span>Redeal</span></label>
              <i class="joins" aria-hidden="true"></i>
            </div>
          </div>
          <div class="lesson">
            <figure class="oval-felt" id="pr-pass-fig" role="img">
              <svg viewBox="0 0 292 162" aria-hidden="true">
                <rect x="3" y="3" width="286" height="156" rx="78" fill="var(--baize)" stroke="var(--oval-border)" stroke-width="1.5"/>
                <rect x="10" y="10" width="272" height="142" rx="71" fill="none" stroke="#c4e9d655" stroke-width="1"/>
                <g class="pr-pass-chip" transform="translate(56 108)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pr-pass-chip" transform="translate(56 54)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pr-pass-chip" transform="translate(146 29)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pr-pass-chip" transform="translate(236 54)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pr-pass-chip" transform="translate(236 108)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pass-stick">
                  <path d="M210 116 Q186 130 176 132" stroke="#adf0c9" stroke-width="2" fill="none" stroke-dasharray="3 3"/>
                  <g transform="translate(146 132)">
                    <rect x="-56" y="-14" width="112" height="28" rx="14" fill="#fffdf4" stroke="#adf0c9" stroke-width="2.2"/>
                    <text id="pr-stick-pill" y="4.5" text-anchor="middle" fill="#103b2d" font-size="13" font-weight="750">Dealer · Bid 6</text>
                  </g>
                </g>
                <g class="pass-redeal">
                  <g class="pr-pass-chip" transform="translate(146 133)"><rect x="-38" y="-11" width="76" height="22" rx="11"/><text y="4">Dealer pass</text></g>
                  <path d="M135 67 A13 13 0 1 1 154 78 M153 71 L156 79 L148 79" stroke="#adf0c9" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round"/>
                  <text x="146" y="100" text-anchor="middle" fill="#fffdf4" font-size="11.5" font-weight="680">Next dealer</text>
                </g>
              </svg>
            </figure>
            <div class="stack">
              <div class="pane" data-when="pass-stick">
                <h3 id="pr-stick-head">Dealer takes 6.</h3>
                <p>If all five other chairs pass, the dealer cannot pass and must open at the minimum bid and name trump.</p>
              </div>
              <div class="pane" data-when="pass-redeal" inert>
                <h3>Pass the deck and redeal.</h3>
                <p>If all six players pass, nobody is forced into a bad hand. The deal moves one chair clockwise and cards go out again.</p>
              </div>
            </div>
          </div>
        </section>
        <section class="rule-block winning" aria-labelledby="pr-win-title">
          <div class="heading">
            <h2 id="pr-win-title">Winning</h2>
            <div class="options-grid" role="radiogroup" aria-labelledby="pr-win-title">
        <label class="choice"><input type="radio" name="must_bid_to_win" value="true" checked><span>Bid to win</span></label>
        <label class="choice"><input type="radio" name="must_bid_to_win" value="false" ><span>First to 52</span></label>
        <i class="joins" aria-hidden="true"></i>
      </div>
          </div>
          <div class="lesson">
            <figure class="scorebook" role="img">
              <svg class="book" viewBox="0 0 280 182" aria-hidden="true">
                <defs>
                  <g id="pr-spiral">
                    <circle cx="0" cy="15" r="3.8" fill="#998c73"/>
                    <path stroke="#3c524e" fill="none" stroke-linecap="round" stroke-width="4.5" d="M0 15C-5-3 5-3 5 6"/>
                    <path stroke="#d4d8c8" fill="none" stroke-linecap="round" stroke-width="1.3" d="M-.6 12Q-3 .4 3.6 3.5"/>
                  </g>
                </defs>
                <rect x="2" y="10" width="276" height="171" rx="6" fill="#ded7c5"/>
                <rect x="2" y="7.5" width="276" height="171" rx="6" fill="#fff9e9" stroke="#c5bcaa"/>
                <rect x="2" y="6" width="276" height="169" rx="5" fill="#fffdf4" stroke="#d6cdbc"/>
                <use href="#pr-spiral" x="18"/><use href="#pr-spiral" x="39.7"/><use href="#pr-spiral" x="61.4"/><use href="#pr-spiral" x="83.1"/><use href="#pr-spiral" x="104.8"/><use href="#pr-spiral" x="126.5"/><use href="#pr-spiral" x="148.2"/><use href="#pr-spiral" x="169.9"/><use href="#pr-spiral" x="191.6"/><use href="#pr-spiral" x="213.3"/><use href="#pr-spiral" x="235"/><use href="#pr-spiral" x="256.7"/>
                <g id="pr-pad-2col" fill="currentColor" text-anchor="middle">
                  <g class="handwriting" font-size="23">
                    <text id="pr-bidder" x="70" y="42" transform="rotate(-3 70 45)">Pat</text>
                    <text id="pr-defender" x="210" y="42" transform="rotate(2 210 45)">May</text>
                  </g>
                  <g font-size="13.5" fill="#526475" font-weight="550">
                    <text id="pr-bid-label" x="70" y="64"></text>
                    <text x="210" y="64">Defense</text>
                  </g>
                  <g class="handwriting" font-size="22" fill="#53697a">
                    <text id="pr-bs" x="70" y="91"></text><text id="pr-ds" x="210" y="91"></text>
                  </g>
                  <g class="handwriting" font-size="29">
                    <text id="pr-be" x="70" y="125"></text><text id="pr-de" x="210" y="125"></text>
                  </g>
                  <text class="keepPlaying handwriting" id="pr-play-on" x="140" y="160" font-size="20" transform="rotate(-1 140 160)"></text>
                  <g class="winMark">
                    <path d="M237 97c-41-9-69 5-66 21 3 22 76 21 79-3 2-14-23-23-53-16" stroke="#b6353e" stroke-width="2.8" stroke-linecap="round" fill="none"/>
                    <text id="pr-won" class="handwriting" fill="#126048" x="140" y="160" font-size="22" transform="rotate(-2 140 160)"></text>
                  </g>
                </g>
                <g id="pr-pad-3col" fill="currentColor" text-anchor="middle" display="none">
                  <path d="M96 28v104M186 28v104" stroke="#cfc6b2" stroke-width="1.2"/>
                  <g class="handwriting" font-size="19">
                    <text x="49" y="42">We</text>
                    <text x="141" y="42">May·Sam</text>
                    <text x="232" y="42">Jo·Lou</text>
                  </g>
                  <g font-size="12.5" fill="#526475" font-weight="550">
                    <text id="pr-bid-label-3" x="49" y="62"></text>
                    <text x="141" y="62">Defense</text>
                    <text x="232" y="62">Defense</text>
                  </g>
                  <g class="handwriting" font-size="19" fill="#53697a">
                    <text id="pr-bs3" x="49" y="90"></text><text id="pr-ds3a" x="141" y="90"></text><text id="pr-ds3b" x="232" y="90"></text>
                  </g>
                  <g class="handwriting" font-size="25">
                    <text id="pr-be3" x="49" y="123"></text><text id="pr-de3a" x="141" y="123"></text><text id="pr-de3b" x="232" y="123"></text>
                  </g>
                  <text class="keepPlaying handwriting" id="pr-play-on-3" x="140" y="160" font-size="19" transform="rotate(-1 140 160)"></text>
                  <g class="winMark">
                    <path d="M167 98c-36-9-60 4-57 19 3 20 66 19 68-3 2-12-20-21-46-14" stroke="#b6353e" stroke-width="2.6" stroke-linecap="round" fill="none"/>
                    <text id="pr-won-3" class="handwriting" fill="#126048" x="140" y="160" font-size="20" transform="rotate(-2 140 160)"></text>
                  </g>
                </g>
              </svg>
            </figure>
            <div class="stack">
              <div class="pane" data-when="bid"><h3>Win on your own bid.</h3><p id="pr-bid-story"></p></div>
              <div class="pane" data-when="first"><h3 id="pr-first-title"></h3><p id="pr-first-story"></p></div>
            </div>
          </div>
        </section>
      </div>
    </div>
    </details>`;let h=c("#pr-points"),S=()=>({mode:J[r.points_mode].total,score:r.target_score,two:r.low_to_captor?"trick":"self",rank:r.first_joker_high?"equal":"high",win:r.must_bid_to_win?"bid":"first",teams:r.six_player_teams==="2v2v2"?"2v2v2":"3v3",deal:r.points_mode==="three"?"6":r.deal_cards===8?"8":"9",minBid:r.min_bid,stick:r.stick_dealer?"stick":"redeal"});function H(){let l={H:"heart",D:"diamond",S:"spade",C:"club"},f={A:[[50,70,55]],2:[[50,31,42],[50,109,42]],3:[[50,28,36],[50,70,36],[50,112,36]],10:[...[21,54,86,119].flatMap(v=>[[36.8,v,20],[63.2,v,20]]),[50,37,21],[50,103,21]]},b='<rect x=".8" y=".8" width="98.4" height="138.4" rx="7.4" fill="var(--paper-stock,#fffdf6)" stroke="var(--edge-stock,#cec9b8)" stroke-width="1.6"/>',m=v=>'<g transform="rotate(180 50 70)">'+v+"</g>";function M(v){if(v==="joker"||v==="low")return'<use href="#pr-motley"'+(v==="low"?' filter="url(#pr-mono)"':"")+"/>";let E=v.startsWith("pip-"),P=v.slice(E?4:0,-1),y=v.at(-1),V="HD".includes(y)?"var(--pr-card-ink,#c12e3e)":"#172e28";function O(D,K,z){return'<use fill="'+V+'" x="'+(D-z/2)+'" y="'+(K-z/2)+'" width="'+z+'" height="'+z+'" href="#pr-'+l[y]+'"/>'}function W(D,K,z,Y){return'<text x="'+D+'" y="'+K+'" font-size="'+z+'" fill="'+V+'" font-family="Arial,sans-serif" font-weight="bold" text-anchor="middle" textLength="'+Y+'" lengthAdjust="spacingAndGlyphs">'+P+"</text>"}if(E)return W(50,62,68,P==="10"?78:52)+O(50,102,52);let G=P==="10"?W(15.25,25,28,26)+O(14,37.5,20):W(13.5,26.5,31,19)+O(13.5,39,21);if(P==="J"){let K=(y==="H"?'<use href="#pr-knave-head" transform="translate(90 0) scale(-1 1)"/>':'<use href="#pr-knave-head" style="--cap:#285678"/>')+O(78,26,y==="H"?30:34)+'<use href="#pr-doublet"/>';return G+m(G)+'<use href="#pr-court-frame"/>'+K+m(K)+'<use href="#pr-clasp"/>'}return G+m(G)+f[P].map(([D,K,z])=>K>70?m(O(100-D,140-K,z)):O(D,K,z)).join("")}let j=new Set(x("[data-card]").map(v=>v.dataset.card).concat(["low"]));c("#pr-faces").innerHTML=[...j].map(v=>'<g id="pr-face-'+v+'">'+b+M(v)+"</g>").join("")}H();for(let{total:l,math:f}of Object.values(J)){let b=document.createElement("div");b.dataset.pointsPane=l,b.className="pane",b.innerHTML=f.join("<i>+</i>")+"<i>=</i><b>"+l+" points</b>",c(".equation").append(b)}let C=l=>/^[1-9][0-9]{0,2}$/.test(l),Z=l=>l.trim().replace(/^0+(?=[0-9])/,"");function ee(l){return l==="4"?{title:"Low trump",self:"Low takes itself",trick:"Trick winner takes low"}:{title:"Two of trump",self:"Two takes itself",trick:"Trick winner takes 2"}}function u(l,f){let b=c(l);b&&b.textContent!==String(f)&&(b.textContent=f)}function $(l,f){!l||l===g||l===document.documentElement||l===document.body||(l.inert=!f)}function N(){let l=J[r.points_mode].minBids,f=c("#pr-minbid-opts");if(!f)return;f.style.setProperty("--count",String(l.length));let b=[...f.querySelectorAll(".choice")];if(n){b.forEach((m,M)=>{let j=l[M];m.hidden=j!==r.min_bid,j!=null&&(m.querySelector("span").textContent=String(j))});return}b.forEach((m,M)=>{let j=l[M],v=m.querySelector("input");j==null?(m.hidden=!0,v&&(v.disabled=!0,v.checked=!1)):(m.hidden=!1,v&&(v.disabled=!1,v.value=String(j),v.checked=j===r.min_bid),m.querySelector("span").textContent=String(j))})}function F({mode:l,score:f,win:b,teams:m}){let M=o===4||o===6,j=o===6&&m==="2v2v2",[v,E]=M?["We","They"]:["Pat","May"],P=J[r.points_mode].bid,y=f<=P,V=Math.max(0,f-P-2),O=y?"Set":V+P,W=Number(l)-(y?0:P),G=Math.max(0,f-Math.ceil(W/2)),D=G+W,K=E+(M?" win":" wins")+"!";if(u(".winning .choice:nth-child(2) span","First to "+f),c("#pr-pad-2col").setAttribute("display",j?"none":"inline"),c("#pr-pad-3col").setAttribute("display",j?"inline":"none"),j){let Y=Math.max(1,Math.ceil(W*.65)),ie=Math.max(0,W-Y),re=Math.max(0,f-Math.ceil(Y/2)),ce=re+Y,de=Math.max(0,re-4),_=de+ie;u("#pr-bid-label-3","Bid "+P),u("#pr-bs3",V),u("#pr-be3",O),u("#pr-ds3a",re),u("#pr-de3a",ce),u("#pr-ds3b",de),u("#pr-de3b",_),u("#pr-play-on-3","past "+f+" \xB7 play on \u2193"),u("#pr-won-3","\u2713 May & Sam win!"),u("#pr-bid-story","May & Sam pass "+f+" on defense. To win, they still have to make their own bid and finish with at least "+f+"."),u("#pr-first-title","First to "+f+" wins."),u("#pr-first-story","May & Sam reach "+ce+" on defense. That\u2019s enough to win, even though we won the bid.");let Ie=y?" and are set":", "+V+" to "+O;c(".scorebook").setAttribute("aria-label","We bid "+P+Ie+". May & Sam on defense, "+re+" to "+ce+". Jo & Lou on defense, "+de+" to "+_+". "+(b==="bid"?"Play on.":"May & Sam win!"));return}u("#pr-bidder",v),u("#pr-defender",E),u("#pr-bid-label","Bid "+P),u("#pr-bs",V),u("#pr-be",O),u("#pr-ds",G),u("#pr-de",D),u("#pr-play-on","past "+f+" \xB7 play on \u2193"),u("#pr-won","\u2713 "+K),u("#pr-bid-story",E+(M?" pass ":" passes ")+f+" on defense. To win, "+(M?"they still have to make their":"she still has to make her")+" own bid and finish with at least "+f+"."),u("#pr-first-title","First to "+f+" wins."),u("#pr-first-story",E+(M?" reach ":" reaches ")+D+" on defense. That\u2019s enough to win, even though "+(M?"we":"Pat")+" won the bid.");let z=y?M?" and are set":" and is set":", "+V+" to "+O;c(".scorebook").setAttribute("aria-label",v+(M?" bid ":" bids ")+P+z+". "+E+" on defense, "+G+" to "+D+". "+(b==="bid"?"Play on.":K))}function se(l){let{mode:f,rank:b,two:m,win:M,teams:j,deal:v,minBid:E,stick:P}=l,y=f==="4",V=b==="high",O=f==="13",W=o===6,G=J[r.points_mode];Object.assign(g.dataset,{mode:f,rank:b,two:m,win:M,teams:j,dealMode:v,stick:P}),g.classList.toggle("is-six",W);for(let _ of x(".six-only"))_.hidden=!W;u("#pr-counter",G.title),u("#pr-size",y?"52 cards":"54 cards"),u("#pr-suits",y?"All four suits":"Trump only");for(let _ of x(".pane[data-points-pane]"))$(_,f===_.dataset.pointsPane);u(".off3 .val",O?"+3":"0"),$(c(".classic"),y),$(c(".lineup"),!y);let D=V?"high joker, low joker":"two equal jokers";c(".lineup").setAttribute("aria-label",(O?"Nine":"Eight")+" scoring cards. Ace of hearts, jack of hearts, off-jack of diamonds, "+D+", ten of hearts, one point each. Three of hearts, three points. Three of diamonds, "+(O?"three points.":"not trump, zero.")+" Two of hearts, one point.");for(let _ of x(".second"))_.querySelector("use").setAttribute("href",V?"#pr-face-low":"#pr-face-joker");let K=ee(f);u("#pr-two-title",K.title),u(".low .choice:first-child span",K.self);let z=y?"the two of hearts, the lowest trump dealt":"the two of hearts";c(".trick").setAttribute("aria-label","May plays "+z+". Pat wins with the ace. "+(m==="self"?"May keeps":"Pat takes")+" the low point."),$(c(".joker-controls .options-grid"),!y);for(let _ of x("input[name=first_joker_high]"))_.disabled=y;$(c(".no-jokers"),y),$(c(".jack-row"),!y),$(c(".pack"),y),c(".jack-row").setAttribute("aria-label","Off-jack of diamonds, "+D+", ten of hearts in descending order.");for(let _ of x(".pr-fan-n"))_.textContent=v;$(c(".pr-deal-controls .options-grid"),!y);for(let _ of x("input[name=deal_cards]"))_.disabled=y;$(c(".no-kitty-lock"),y),c("#pr-teams-fig").setAttribute("aria-label",j==="3v3"?"Six chairs in two alternating teams of three: Pat, Jo, and Sam against Ed, May, and Lou.":"Six chairs in three opposite pairs: Pat with Ed, May with Sam, and Jo with Lou."),c("#pr-deal-fig").setAttribute("aria-label",y?"Six cards dealt to each of the six chairs, with sixteen cards left face down in the center.":v==="8"?"Eight cards dealt to each chair and a six-card face-down kitty in the center for the bidder and partner(s).":"Nine cards dealt to each of the six chairs with an empty kitty in the center."),N();let Y=Number(f),ie=["Pass"];for(let _=E;_<=Math.min(Y,E+4);_++)ie.push(String(_));Y>E+4&&ie.push("\u2026",String(Y)),y||ie.push("Moon");let re=c("#pr-bid-chips");re&&(re.innerHTML=ie.map(_=>`<span class="${_==="Pass"?"bid-chip is-pass":_===String(E)?"bid-chip is-open":_==="\u2026"?"bid-chip is-dots":"bid-chip"}">${_}</span>`).join("")),u("#pr-minbid-head","Opening bids start at "+E+"."),u("#pr-minbid-copy",y?"With four points in the hand, opening at "+E+" keeps the auction brisk across six seats.":j==="2v2v2"?"With three pairs splitting the trump suit, opening at "+E+" lets a pair bid realistic hands.":"With three teammates pooling trump, opening at "+E+" discourages cheap bids and rewards honest hands."),c("#pr-minbid-fig").setAttribute("aria-label","Opening auction options starting at bid "+E+" up to "+Y+(y?".":" or Shoot the Moon.")),u("#pr-stick-pill","Dealer \xB7 Bid "+E),u("#pr-stick-head","Dealer takes "+E+"."),c("#pr-pass-fig").setAttribute("aria-label",P==="stick"?"Five chairs pass, sticking the dealer with the minimum bid of "+E+".":"All six chairs pass and the deal moves clockwise to the next dealer.");let ce=y?"deal-6":v==="8"?"deal-8-"+j:"deal-9",de=[y?"low-"+m:m,y?"none":b,M,"teams-"+j,ce,"pass-"+P];for(let _ of x(".pane[data-when]"))$(_,de.includes(_.dataset.when));F(l)}function Q(){let l=Z(h.value),f=C(l);h.classList.toggle("long",h.value.length>3),h.style.setProperty("--digits",Math.max(1,Math.min(4,h.value.length))),u(".target span",l==="1"?"point":"points"),u("#pr-message",f?"":"Enter 1 to 999."),h.setAttribute("aria-invalid",String(!f)),h.setCustomValidity(f?"":"Enter 1 to 999."),se(S()),d(o)}function te(){for(let l of t.querySelectorAll("input[type=radio]"))l.checked=l.value===String(l.name==="seats"?o:r[l.name])}function k(){Object.assign(r,w),i&&(o=U),B=w.target_score!==J[w.points_mode].target,R=o===6&&w.min_bid!==ae(w.points_mode,w.six_player_teams),L=o===6&&w.stick_dealer===!1,h.value=String(w.target_score),N(),te(),Q()}if(t.prepend(g),k(),n){for(let l of x("input[type=radio]"))l.parentElement.hidden=!l.checked,l.remove();g.classList.add("read-only"),h.replaceWith(p("strong","",String(r.target_score)));for(let l of x(".options-grid"))l.removeAttribute("role");c(".play h2").textContent="Play to"}else h.onfocus=()=>h.select(),h.oninput=()=>{let l=Z(h.value);C(l)&&(r.target_score=Number(l),B=!0),Q()},h.onblur=()=>{h.value=Z(h.value)||String(r.target_score),Q()},h.onkeydown=l=>{l.key==="Enter"&&!l.isComposing&&(l.preventDefault(),s.click())},g.onchange=l=>{let{type:f,name:b,value:m}=l.target;f==="radio"&&(b==="points_mode"?(!R&&o===6&&(r.min_bid=ae(m,r.six_player_teams)),xe(r,m,o),!B&&C(h.value)&&(r.target_score=J[m].target,h.value=String(r.target_score)),N(),te()):b==="six_player_teams"?(r.six_player_teams=m==="2v2v2"?"2v2v2":"3v3",!R&&o===6&&(r.min_bid=ae(r.points_mode,r.six_player_teams),N())):b==="deal_cards"?r.deal_cards=Number(m)===8?8:9:b==="min_bid"?(r.min_bid=Number(m),R=!0):b==="stick_dealer"?(r.stick_dealer=m==="true",L=!0):r[b]=m==="true",Q())},i&&t.prepend(oe("seats","Players",[[4,"4-handed"],[5,"5-handed"],[6,"6-handed"]],o,(l,f)=>{let b=o===6;o=f,r.call_partner=f===5,f===6&&!b&&(L||(r.stick_dealer=!0),R||(r.min_bid=ae(r.points_mode,r.six_player_teams))),xe(r,r.points_mode,o),N(),te(),Q()}));let A=t.closest("dialog");function q(l){if(l.key!=="Escape"||l.isComposing||l.defaultPrevented||!A.open||!A.contains(l.target)&&l.target!==document.body)return;let f=c("details");l.repeat||s.disabled?l.preventDefault():a.hidden?f.open&&(l.preventDefault(),f.open=!1,c("summary").focus()):(l.preventDefault(),k())}return document.addEventListener("keydown",q),A.addEventListener("close",()=>document.removeEventListener("keydown",q),{once:!0}),l=>{let f=o===6;o=l,!n&&l===6&&!f&&(L||(r.stick_dealer=!0),R||(r.min_bid=ae(r.points_mode,r.six_player_teams)),xe(r,r.points_mode,o),N(),te()),se(S())}}function dt({kind:t,name:e,rules:s,seatCount:a,solo:r=!1,readOnly:n=!1,saveLabel:i,onSave:o}){let{dialog:d,head:g,heading:c,done:x,body:w}=le("rules-dialog","House Rules"),U=p("small","muted");c.append(U);let B=p("button","plain","Cancel");B.onclick=()=>d.close();let R=p("div","sheet-actions");R.append(B,x),g.append(R);let L=p("p","status-note");L.setAttribute("role","alert");let h=ge(t,s,a);t==="pitch"&&!n&&!r&&(h.call_partner=!0);let S={...h},H=a,C=p("div"),Z=p("details","variations"),ee=p("summary","","House variations"),u=p("div");Z.append(ee,u),w.append(C,Z,L),w.addEventListener("input",N);let $=JSON.stringify(h);function N(){U.textContent=[t==="pitch"?me(S)+" "+e:e,H>1?H+"\xA0players":null].filter(Boolean).join(" \xB7 ");let k=!n&&($!==JSON.stringify(S)||r&&H!==a||w.querySelector("input:invalid"));B.hidden=!k,x.className=k?"btn primary":"plain",x.textContent=k?i||(r?t==="tiles"?"Start again":"Deal again":"Save"):"Done"}x.onclick=async()=>{let k=w.querySelector("input:invalid");if(k)return k.reportValidity();if(B.hidden)return d.close();x.disabled=!0,L.textContent="";try{await o({...S},H)!==!1&&d.close()}catch(A){L.textContent=A.message,L.scrollIntoView({block:"nearest"})}finally{x.disabled=!1}};function F(k,A){if(S[k]=A,["auto_challenge_all_words","scoring_mode","extra_high_value_tiles","manual_count_aloud"].includes(k)){let q=w.scrollTop;Q(),(w.querySelector(`[name="${k}"][value="${A}"]`)||w.querySelector(`[name="${k}"]`))?.focus({preventScroll:!0}),w.scrollTop=q}N()}function se(k,A,q,l,f,b){let m=S[A],M=p("div","rule");if(n){let j=p("div","sheet-row"),v=l?.find?.(([E])=>E===m)?.[1]??(typeof m=="boolean"?m?"Yes":"No":m);j.append(p("span","",q),p("strong","",v)),M.append(j)}else Array.isArray(l)?M.append(oe(A,q,l,m,F)):l?M.append(Ut(A,q,m,l.min,l.max,F)):M.append(ue(A,q,m,F));b&&M.append(b),f&&M.append(p("p","rule-note",f)),k.append(M)}function Q(){C.replaceChildren(),u.replaceChildren();let k=(...q)=>se(C,...q),A=(...q)=>se(u,...q);switch(t){case"tiles":k("auto_challenge_all_words","Look up words",[[!0,"Every play"],[!1,"On challenge"]]),S.auto_challenge_all_words||k("free_challenges","Failed challenge",[[!0,"No penalty"],[!1,"Lose a turn"]]),A("extra_high_value_tiles","Extra Q, Z & X tiles in the bag",[[0,"None"],[1,"1 of each"],[2,"2 of each"],...S.extra_high_value_tiles>2?[[S.extra_high_value_tiles,S.extra_high_value_tiles+" of each"]]:[]],S.extra_high_value_tiles>0?null:"Standard 100-tile bag (one Q, one Z and one X).",S.extra_high_value_tiles>0?qt(S.extra_high_value_tiles):null),A("manual_count_aloud","Score sheet",[[!1,"Automatic"],[!0,"Write by hand"]],S.manual_count_aloud?"Count the tiles out loud and write or correct any running total on the shared sheet. Leftover tiles are tallied at the end.":"The table totals each play and writes the running score on the sheet.",S.manual_count_aloud?zt():null);break;case"cribbage":k("target_score","Board",[[121,"121 holes"],[61,"61 holes"]]),k("scoring_mode","Show",[["verified_auto","Automatic"],["count_aloud","Count aloud"]],S.scoring_mode==="count_aloud"?"Muggins applies. Miss two points in your count and an opponent can claim those two.":null),A("enable_skunk_tracking","Track skunks and double skunks");break;case"bridge":k("scoring_mode","Scoring",[["chicago","Chicago"],["rubber","Rubber"]]),r||A("allow_undo_agreement","Table-agreed takebacks",null,"All four players must agree to take back the last bid or card.");break;case"rolling_green":k("deck_count","Decks in the circle",{min:4,max:8}),k("hand_size","Cards per hand",{min:1,max:13}),A("include_jokers","Include jokers in each deck");break;case"nerts":k("target_score","Play to",{min:1,max:999}),k("nerts_pile_size","Nerts pile",{min:1,max:47}),A("flip_count","Turn over",{min:1,max:3});break}Z.hidden=!u.childElementCount,N()}let te;return t==="pitch"?(d.classList.add("pitch-rules"),C.remove(),Z.remove(),te=Vt({body:w,head:g,done:x,cancel:B,rules:S,readOnly:n,solo:r,seats:H,onChange(k){H=k,N()}})):Q(),d.updateSeatCount=k=>{k===H||r||(H=k,te?.(k),N())},d.showModal(),d}var we={pitch:{name:"Pitch",seats:["You","Grandpa","May","Frank","Jo"],sixthSeat:"Sam"},rolling_green:{name:"Rolling Green Shuffle",seats:["You","Grandpa","May","Frank"]},nerts:{name:"Nerts",seats:["You","May","Frank","Jo"]},cribbage:{name:"Cribbage",seats:["You","Grandpa"]},bridge:{name:"Bridge",seats:["North","East","You","West"]},tiles:{name:"Tiles",seats:["You","Grandpa"]}};var pt=t=>"fch_solo_setup_v1_"+t;function Re(t,e={}){let s=t==="pitch"&&[4,5,6].includes(e?.seatCount)?e.seatCount:we[t].seats.length,a={};for(let[r,n]of Object.entries(ge(t))){let i=e?.rules?.[r];typeof i==typeof n&&(a[r]=i)}return t==="bridge"&&(a.allow_undo_agreement=!1),{rules:ge(t,a,s),seatCount:s}}function _e(t){try{return Re(t,JSON.parse(localStorage.getItem(pt(t))))}catch{return Re(t)}}function ht(t,{rules:e,seatCount:s}){let a=`${s} players`;switch(t){case"pitch":return s===6?`${a} \xB7 ${e.six_player_teams==="2v2v2"?"2 vs 2 vs 2":"3 vs 3"} \xB7 ${me(e)} to ${e.target_score}`:`${a} \xB7 ${me(e)} to ${e.target_score}`;case"rolling_green":return`${a} \xB7 ${e.deck_count} decks`;case"nerts":return`${a} \xB7 ${e.nerts_pile_size}-card pile`;case"cribbage":return`${a} \xB7 ${e.target_score} holes`;case"bridge":return`${a} \xB7 ${e.scoring_mode==="rubber"?"Rubber":"Chicago"}`;case"tiles":return e.extra_high_value_tiles?`${a} \xB7 +${e.extra_high_value_tiles} each of Q, Z & X`:a}}function ft(t,e){try{localStorage.setItem(pt(t),JSON.stringify(Re(t,e)))}catch{}}var Le=document.getElementById("solo-style"),ut=document.getElementById("my-deck"),gt=document.getElementById("house-rules"),Wt=[...document.querySelectorAll('#solo a[href*="?game="]')],Ke=document.getElementById("join-table");if(Ke){let t=document.getElementById("invite-link"),e=document.getElementById("invite-error");Ke.hidden=!1,t.oninput=()=>{e.textContent=""},Ke.onsubmit=s=>{s.preventDefault();try{let{destinationURL:a}=He(t.value);t.value="",location.assign(a)}catch{e.textContent="Paste the whole link your host sent you.",t.focus()}}}function mt(){for(let t of Wt){let e=new URL(t.href).searchParams.get("game"),[s,a]=ht(e,_e(e)).split(" \xB7 "),r=t.querySelector("small");r.textContent=s,a&&r.append(" \xB7 ",p("span","variation",a))}}function Ft(){let{dialog:t,body:e}=le("solo-rules","House Rules");for(let[s,a]of Object.entries(we)){let r=p("button","sheet-link"),n=p("span","",a.name),i=p("span","muted"),o=()=>{let{rules:d,seatCount:g}=_e(s),c=s==="pitch"?`${g}-handed \xB7 `:"";i.textContent=c+lt(s,d,g)};o(),n.append(i),r.append(n),r.onclick=()=>dt({kind:s,name:a.name,..._e(s),solo:!0,saveLabel:"Save",onSave(d,g){ft(s,{rules:d,seatCount:g}),o(),mt()}}),e.append(r)}t.showModal()}async function Oe(t){if(Le&&(Le.disabled=location.hash!=="#solo",Le.disabled)){for(let s of document.querySelectorAll("dialog.sheet[open]"))s.close();return}let e=await window.fchNativeReady;t?.persisted&&await e?.getPersonalPrefs(),Be(Pe()),mt(),ut.disabled=gt.disabled=!1}ut.onclick=()=>ot({solo:!!Le});gt.onclick=Ft;window.addEventListener("pageshow",Oe);window.addEventListener("hashchange",Oe);Oe();export{it as confirmChoice};
