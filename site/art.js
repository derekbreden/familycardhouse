var fe={clubs:"\u2663",diamonds:"\u2666",hearts:"\u2665",spades:"\u2660"},ot={clubs:"Clubs",diamonds:"Diamonds",hearts:"Hearts",spades:"Spades"},oe={two:"2",three:"3",four:"4",five:"5",six:"6",seven:"7",eight:"8",nine:"9",ten:"10",jack:"J",queen:"Q",king:"K",ace:"A"};var Se={hearts:!0,diamonds:!0,spades:!1,clubs:!1},it='<svg class="jester-hat-svg is-high" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/></svg>',lt='<svg class="jester-hat-svg is-low" viewBox="0 0 24 24" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linejoin="round" stroke-linecap="round" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" d="M6.3 19.6Q12.0 18.0 17.7 19.6"/><circle cx="3.1" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="12.0" cy="3.5" r="1.55" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="20.9" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/></svg>',ct='<svg class="joker-star-svg is-high" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" stroke="none" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/></svg>',dt='<svg class="joker-star-svg is-low" viewBox="0 0 24 24" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/></svg>';function re(e){return e?it:lt}function pt(e){return e?ct:dt}function ut(e){let t=e?.face||e;if(!t)return{label:"?",suit:"",suitKey:"",rankKey:"",red:!1,isJoker:!1,isHighJoker:!1};if(t.kind==="joker"||t.joker){let c=String(t.joker||t.tier||"").toLowerCase()==="high";return{label:c?"High":"Low",suit:c?"\u2605":"\u2606",suitKey:c?"joker-hi":"joker-lo",rankKey:c?"high_joker":"low_joker",red:!1,isJoker:!0,isHighJoker:c}}let s=String(t.suit||"").toLowerCase(),a=String(t.rank||"").toLowerCase(),n=fe[s]||t.suit||"";return{label:oe[a]||String(t.rank||""),suit:n,suitKey:s,rankKey:a,red:s==="hearts"||s==="diamonds",isJoker:!1,isHighJoker:!1}}function je(e,{displayMode:t="fanSide",pitchRole:s=null,trumpSuitForAccent:a=null,isMandatoryKeeper:n=!1,isMarkedDiscard:r=!1,playable:o=!1,selected:c=!1,winner:p=!1,dimmed:f=!1,compact:u=!1,back:w=!1,deckBack:L="burgundy",equalJokers:I=!1,onClick:E=null}={}){let k=o||E?"button":"div",_=document.createElement(k);if(k==="button"&&(_.type="button"),w)return _.className=`fch-card back back-${L}`+(u?" compact":"")+(o?" playable":""),_.innerHTML='<span class="back-emblem">\u2660</span>',E&&(_.onclick=E),_;let g=ut(e),y=!!s?.isTrump,$=I||g.isHighJoker,C="fch-card";if(C+=t==="cascadeTop"?" cascade-top":" fan-side",g.red&&(C+=" red"),g.suitKey&&(C+=" "+(g.isJoker&&I?"joker-equal":g.suitKey)),y){C+=" is-trump";let H=s?.effectiveTrump||a;H&&(C+=` trump-${H}`)}u&&(C+=" compact"),o&&(C+=" playable"),c&&(C+=" selected"),p&&(C+=" winner"),f&&(C+=" dimmed"),r&&(C+=" marked-discard"),_.className=C,_.setAttribute("aria-label",g.isJoker?I?"Joker":g.isHighJoker?"High Joker":"Low Joker":`${g.label} of ${ot[g.suitKey]||g.suit}`);let v=g.label==="10",N=g.isJoker?`<span class="rk joker-rk">${re($)}</span>`:`<span class="rk${v?" is-ten":""}">${ee(g.label)}</span>`,O=g.isJoker?`<span class="sp joker-sp">${pt($)}</span>`:`<span class="sp">${ee(g.suit)}</span>`;if(t==="cascadeTop"){let H=g.isJoker?`<span class="center-pip joker-emblem" aria-hidden="true">${re($)}</span>`:`<span class="center-pip" aria-hidden="true">${ee(g.suit)}</span>`;_.innerHTML=`
      <span class="cascade-strip">${N}${O}</span>
      ${H}
    `}else{let H="";if(s?.kind==="off_jack"&&s.effectiveTrump){let D=fe[s.effectiveTrump]||"";H=`<span class="micro-trump${Se[s.effectiveTrump]?" red":""}" title="Off-Jack trump">${D}</span>`}else if(s?.kind==="off_three"&&s.effectiveTrump){let D=fe[s.effectiveTrump]||"";H=`<span class="micro-trump${Se[s.effectiveTrump]?" red":""}" title="Off-Three trump">${D}</span>`}let A=g.rankKey==="king"||g.rankKey==="queen"||g.rankKey==="jack",Z;g.isJoker?Z=u?`<span class="center-joker" aria-hidden="true">${re($)}</span>`:`<span class="center-pip joker-emblem" aria-hidden="true">${re($)}</span>`:A?Z=`<span class="center-court" aria-hidden="true"><b>${g.rankKey==="king"?"\u2654":g.rankKey==="queen"?"\u2655":"\u2657"}</b><i>${ee(g.suit)}</i></span>`:Z=`<span class="center-pip" aria-hidden="true">${ee(g.suit)}</span>`;let F=r?'<span class="discard-x" aria-hidden="true">\xD7</span>':"";_.innerHTML=`
      <span class="jumbo-strip">${N}${O}${H}</span>
      ${Z}
      ${F}
    `}return E&&(_.onclick=E),_}function ee(e){return String(e).replace(/[&<>"']/g,t=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"})[t])}var ft={hearts:"M20 38C18 33 1 23 1 12A10 10 0 0 1 20 7A10 10 0 0 1 39 12C39 23 22 33 20 38Z",diamonds:"M20 0Q27 11 37 20Q27 29 20 40Q13 29 3 20Q13 11 20 0Z",spades:"M20 0C17 5 1 16 1 24C1 34 13 37 18.5 29Q18 35 12 39H28Q22 35 21.5 29C27 37 39 34 39 24C39 16 23 5 20 0Z",clubs:"M17 19A10 10 0 1 1 23 19C31 13 40 18 40 26C40 36 26 39 22 30Q22 36 28 39H12Q18 36 18 30C14 39 0 36 0 26C0 18 9 13 17 19Z"};function se(e,t,s,a,n=!1){return`<path d="${ft[e]}" fill="currentColor" transform="translate(${t} ${s}) rotate(${n?180:0}) scale(${a/40}) translate(-20 -20)"/>`}var ht='<path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/>',gt='<path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linejoin="round" stroke-linecap="round" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" d="M6.3 19.6Q12.0 18.0 17.7 19.6"/><circle cx="3.1" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="12.0" cy="3.5" r="1.55" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="20.9" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/>',mt='<path fill="currentColor" stroke="none" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>',vt='<path fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>';var te="#182b44",ie="#bb302d",kt="#5a2d82",U="#e5a636",he="#fff7e1";function bt(e){let t=e?te:"#272727",s=e?U:"#ababab",a=e?kt:"#686868",n=e?U:t;return`<g transform="translate(58 36) scale(.85)">
  <g stroke="${s}" fill="none">
   <circle cx="66" cy="104" r="62" stroke-width="2"/><circle cx="66" cy="104" r="57"/>
   ${Array.from({length:30},(r,o)=>`<path d="M66 48v5" transform="rotate(${o*12} 66 104)"/>`).join("")}
  </g>
  <g stroke="${t}" stroke-linejoin="round" stroke-width="2.6">
    <path fill="${a}" d="M35 75Q23 37 1 53Q4 19 50 26Q77 1 107 12Q91 12 91 53Q131 29 129 85Q109 60 87 84L66 102Z"/>
    <path fill="${n}" d="M53 69Q78 66 93 72C92 14 118 25 121 40C109 3 60 6 53 69ZM35 76Q31 27 5 46Q34 22 49 69Z"/>
    <path fill="${a}" d="M47 106L8 122L29 133L16 159L51 149L65 184L80 150L107 161L100 127L119 108L77 109Z"/>
    <path fill="${n}" d="M47 104L29 133L48 127L65 184L80 129L96 138L84 92Z"/>
    <path fill="${s}" d="M37 79Q11 91 31 99Q16 113 35 112Q28 127 53 114L69 103L69 81Z"/>
    <path fill="${e?he:"#fafafa"}" d="M43 78L88 68Q96 76 93 87L102 96L93 98Q93 117 74 122Q52 121 47 99Q30 91 43 78Z"/>
    <path fill="${s}" d="M32 75Q61 50 98 63L99 73Q62 63 35 84Z"/>
    <path fill="${t}" d="M74 85Q79 78 87 83L84 86Q79 83 74 85ZM69 101Q76 111 87 99Q79 116 69 101Z"/>
    <path d="M81 89h1m-29-12 1 14m18-23-2-9M43 79q12 0 10 12" fill="none"/>
    ${[[4,53],[105,12],[129,85],[8,122],[16,159],[65,184],[107,161],[119,108]].map(([r,o])=>`<circle cx="${r}" cy="${o}" r="5.2" fill="${s}"/>`).join("")}
  </g>
  <path fill="${s}" d="M67 129l7 11-7 11-7-11zM30 2l3 9 9 3-9 3-3 9-3-9-9-3 9-3z"/>
 </g>`}function wt(e,t){let s=t==="spades"||t==="clubs"?te:ie,a=t==="hearts"||t==="spades",r=e==="jack"?`<path fill="${a?ie:"#27577c"}" d="M18 35Q-4 16 26 14Q43-2 71 19L68 35Z"/>
   <path fill="${U}" d="M31 28Q34 9 9 3Q10 15 31 28Z"/>`:`<path fill="${U}" d="M18 32L9 7L30 21L41 3L53 20L72 8L66 32Z"/><path fill="${ie}" d="M41 11l5 9-5 6-5-6Z"/>`,o=`<g stroke="${te}" stroke-width="2.2" stroke-linejoin="round">
   <path fill="${s}" d="M1 101V82L33 60L80 78L94 106Z"/>
   <path fill="${U}" d="M26 35Q3 56 18 62Q6 78 21 78Q6 93 29 91L47 69L47 39Z"/>
   <path fill="${he}" d="M34 37L63 32L66 46L72 52L65 54Q66 75 49 72L32 62L32 55Q22 51 27 45Z"/>
   <path d="M50 46q6-6 12-2m-7 3h3m-3 13l8-1M24 49l-5 11m10-1-8 14m4 1-3 9" stroke-linecap="round" fill="none"/>
   ${e==="king"?`<path fill="${U}" d="M33 54Q42 67 51 55L63 56L68 62L55 61L64 69L57 85L35 72Z"/>`:""}
   ${r}<path fill="${U}" d="M17 30L68 26V35L17 40Z"/>
   <path stroke-width="4" d="M23 35l39-4" stroke-dasharray="4 3"/>
   <path fill="${U}" d="M20 97l58-29 4 7-50 28Z"/>
   <path fill="${te}" d="M4 95l10-9 3 10Z"/>
   <path d="M82 26l4 70M79 51h12" stroke-width="4"/>
   ${e==="queen"?`<circle fill="${ie}" cx="82" cy="31" r="10"/><circle fill="${U}" cx="82" cy="31" r="4"/>`:`<path fill="${U}" d="M82 12L76 32L82 47L88 32Z"/>`}
 </g>`,c=`<g transform="${a?"translate(97 0) scale(-1 1)":"translate(0 0)"}">
    ${o}<path fill="${he}" d="M61 2H96V41L79 48L61 36Z"/>
    ${se(t,79,21,t==="diamonds"?38:33)}</g>`;return`<g transform="translate(55 20)"><rect x=".5" y=".5" width="96" height="210" fill="none" stroke="${te}"/>${c}<g transform="rotate(180 48.5 105)">${c}</g></g>`}function yt({rank:e,suit:t,joker:s}){if(s)return bt(s==="high");if(["king","queen","jack"].includes(e))return wt(e,t);if(e==="ace")return se(t,90,126,68);let a=Number(oe[e]),r=(a>=9?[43,98,154,209]:a>=6?[43,126,209]:[48,204]).flatMap(o=>a<4?[[98,o]]:[[79,o],[131,o]]);return[3,5,9].includes(a)&&r.push([a===3?98:105,126]),[7,8,10].includes(a)&&r.push([105,a===10?70.5:84]),[8,10].includes(a)&&r.push([105,a===10?181.5:168]),r.map(([o,c])=>se(t,o,c,30,c>126)).join("")}function ge({face:e}){let{rank:t,suit:s,joker:a}=e,n=oe[t],r=a==="high",o=a?`<g transform="translate(6 11) scale(1.92)">${r?ht:gt}</g>
    <g transform="translate(10 61) scale(1.58)">${r?mt:vt}</g>
    <text transform="translate(20 151) rotate(-90)" font-size="17.5" letter-spacing="1.5">JOKER</text>`:`<text x="29" y="55" font-size="61" ${t==="ten"?'textLength="49" lengthAdjust="spacingAndGlyphs"':""}>${n}</text>${se(s,29,84,42)}`;return`<svg class="paper ${s||(r?"joker joker-hi":"joker joker-lo")}" viewBox="0 0 180 252" aria-hidden="true">
   <g class="pc-art">${yt(e)}</g>
   <g fill="currentColor" text-anchor="middle" font-family="Helvetica Neue,Arial,sans-serif" font-weight="700">
    <g transform="translate(0 2)">${o}</g>
    <g transform="rotate(180 90 126) scale(.51)">${o}</g>
   </g></svg>`}var Ee=`<svg width="0" height="0" aria-hidden="true" style="position:absolute">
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
     ${Array.from({length:12},(e,t)=>`<ellipse ry="22" rx="7" fill="none" stroke="#fff2d9" transform="rotate(${t*30}) translate(0 -9)"/>`).join("")}
     <circle r="16" fill="#fff2d9"/><g color="#9f3434">${se("spades",0,0,20)}</g>
    </g>
   </symbol>
  </defs></svg>`,He='<svg class="back" aria-hidden="true" viewBox="0 0 112 156"><use href="#back"/></svg>';var G=(e,t)=>ge({face:{rank:e,suit:t}}),Ae=G("jack","diamonds"),_t=G("queen","hearts"),xt=G("ace","spades"),Te=G("three","hearts"),Lt=G("king","clubs"),Ne=G("ace","hearts");function me(e,t){return e.map((s,a)=>`<span style="--tilt:${(a-(e.length-1)/2)*t}deg">${s}</span>`).join("")}function $t(){let e="";for(let s of[17,31,48,62])for(let a=0;a<15;a++)e+=`<circle cx="${16+a*12+Math.floor(a/5)*10}" cy="${s}" r="3.2" fill="#60301c"/>`;let t=(s,a,n)=>`<g transform="translate(${s} ${a})">
    <ellipse rx="12" ry="3" cx="7" fill="#552509" opacity=".4"/>
    <path d="M-3 0l-3-33h12L3 0Z" fill="${n}" stroke="#562314" stroke-opacity=".4"/>
    <ellipse cy="-33" rx="6.2" ry="3.3" fill="${n}"/>
    <path d="M-3-29l2 23" stroke="#fff" opacity=".5" stroke-width="2"/>
  </g>`;return`<svg viewBox="-4 -42 228 132" aria-hidden="true" class="board">
    <rect width="220" height="86" rx="9" fill="#924526"/>
    <rect width="220" height="79" rx="9" fill="#edb971"/>
    <path d="M7 39h206M75 8v63M145 8v63" stroke="#ae6932"/>
    ${e}${t(99,17,"#2f5378")}${t(123,17,"#2f5378")}
    ${t(159,48,"#c63327")}${t(183,48,"#c63327")}
  </svg>`}var Ct={pitch:me([Te,Ae,Ne],18),wash:Array.from({length:11},(e,t)=>`<span style="--tilt:${t*360/11}deg">${He}</span>`).join(""),nerts:me([Ne,G("two","hearts"),Te],12),bridge:me([xt,Lt,_t,Ae],16),crib:$t(),tiles:[..."CAT"].map((e,t)=>`<span><i>${e}</i><sub>${t?1:3}</sub></span>`).join("")};document.body.insertAdjacentHTML("afterbegin",Ee);for(let e of document.querySelectorAll("[data-art]"))e.setAttribute("aria-hidden","true"),e.innerHTML=Ct[e.dataset.art];var M=class extends Error{code;constructor(t,s){super(s),this.name="InviteLinkError",this.code=t}},ve="familycardhouse.com",Mt="familycardhouse";function we(e){let t=e.trim().toLowerCase();return t.startsWith("[")&&t.endsWith("]")?t.slice(1,-1):t}function St(e){let t=e.split(".");if(t.length!==4)return null;let s=[];for(let a of t){if(!/^\d{1,3}$/.test(a))return null;let n=Number(a);if(!Number.isInteger(n)||n<0||n>255)return null;s.push(n)}return s}function Be(e){let t=we(e);return t==="localhost"||t==="127.0.0.1"||t==="10.0.2.2"||t==="::1"||t==="0:0:0:0:0:0:0:1"}function jt(e){let t=we(e);if(!t||Be(t))return!1;let s=St(t);if(s)return s[0]===0&&s[1]===0&&s[2]===0&&s[3]===0||s[0]===255&&s[1]===255&&s[2]===255&&s[3]===255?!1:s[0]===10||s[0]===172&&s[1]>=16&&s[1]<=31||s[0]===192&&s[1]===168||s[0]===169&&s[1]===254||s[0]===100&&s[1]>=64&&s[1]<=127;if(t.includes(":")){let n=t.split(":",1)[0],r=Number.parseInt(n,16);return!Number.isNaN(r)&&((r&65024)===64512||(r&65472)===65152)}let a=t.endsWith(".")?t.slice(0,-1):t;for(let n of[".local",".lan",".home.arpa"])if(a.endsWith(n)){let r=a.slice(0,-n.length);if(r.length>0&&!r.startsWith(".")&&!r.endsWith(".")&&!r.includes(".."))return!0}return!1}function Re(e,t,s){let a=we(t);if(!a)throw new M("MISSING_HOST","The invite link is missing a host address.");let n=e==="https"?443:80,r=s?Number(s):n;if(!Number.isInteger(r)||r<1||r>65535)throw new M("INVALID_PORT","Port must be between 1 and 65535.");let o=Be(a),c=jt(a);if(e==="http"&&!o&&!c)throw new M("INSECURE_PUBLIC_HTTP",`Plain HTTP is only allowed for home Wi-Fi or loopback hosts. Use https:// for '${a}'.`);let p=a.includes(":")?`[${a}]`:a,f=r===n?`${e}://${p}`:`${e}://${p}:${r}`;return{scheme:e,host:a,port:r,displayString:f,isLoopback:o,isLocalNetwork:c}}function Et(e){let t=e.trim();if(!t||/[\s\x00-\x1f\x7f]/.test(t))throw new M("INVALID_URL","Enter a valid house origin URL.");let s;try{s=new URL(t)}catch{throw new M("INVALID_URL","Enter a valid https:// or local Wi-Fi http:// origin.")}let a=s.protocol.replace(/:$/,"").toLowerCase();if(a!=="https"&&a!=="http")throw new M("UNTRUSTED_SCHEME",`Unsupported link scheme '${a}'.`);if(s.username||s.password)throw new M("EMBEDDED_CREDENTIALS","Invite links must not include embedded usernames or passwords.");return Re(a,s.hostname,s.port)}function ke(e){let t=e.trim();if(!t)throw new M("MISSING_INVITE_CODE","The invite link does not include a join code.");if(!/^[A-Za-z0-9_-]{4,128}$/.test(t))throw new M("INVALID_INVITE_CODE","The invite join code contains unsupported characters.");return t}function Pe(e){let t=e.trim().replace(/\/{2,}/g,"/");for(;t.length>1&&t.endsWith("/");)t=t.slice(0,-1);if(!t||t==="/")return"";t.startsWith("/")||(t=`/${t}`);let s=t.split("/").filter(Boolean);for(let a of s)if(a==="."||a===".."||!/^[A-Za-z0-9_-]+$/.test(a))throw new M("INVALID_HOUSE_PATH","The invite link contains an invalid house path.");return`/${s.join("/")}`}function be(e){let s=(e.startsWith("#")?e.slice(1):e).trim();return!s||s.length>512||/[\x00-\x1f\x7f]/.test(s)?null:s}function le(e,t,s,a){let n=a?`#${a}`:"",r=s?`/join/${s}`:"/";return`${e.displayString}${t}${r}${n}`}function ye(e){let t=e.trim();if(!t)throw new M("EMPTY","Paste a Family Card House invite link.");if(/[\s\x00-\x1f\x7f]/.test(t))throw new M("INVALID_URL","Invite links cannot contain spaces or control characters.");let s;try{s=new URL(t)}catch{throw new M("INVALID_URL","That does not look like a valid invite link.")}let a=s.protocol.replace(/:$/,"").toLowerCase();if(s.username||s.password)throw new M("EMBEDDED_CREDENTIALS","Invite links must not include embedded usernames or passwords.");if(a===Mt){let k=s.searchParams.get("url");if(k){let H=ye(k),A=be(s.hash)??H.seatFragment;return{...H,seatFragment:A,destinationURL:H.destinationURL.split("#")[0]+(A?"#"+A:""),sourceKind:"custom_scheme"}}let _=s.hostname.toLowerCase(),g=s.pathname.split("/").filter(Boolean);if(_!=="join"&&g[0]?.toLowerCase()!=="join")throw new M("INVALID_URL","Custom scheme links must use familycardhouse://join.");let y=_==="join"?g[0]:g[1],$=ke(s.searchParams.get("code")??y??""),C=s.searchParams.get("host")??s.searchParams.get("origin")??`https://${ve}`,v=Et(C),N=Pe(s.searchParams.get("house")??""),O=be(s.hash);return{origin:v,housePath:N,inviteCode:$,seatFragment:O,destinationURL:le(v,N,$,O),sourceKind:"custom_scheme"}}if(a!=="https"&&a!=="http")throw new M("UNTRUSTED_SCHEME",`Unsupported link scheme '${a}'.`);let n=Re(a,s.hostname,s.port),r;a==="https"?r=n.host===ve||n.host.endsWith(`.${ve}`)?"app_link":"direct_https":n.isLoopback?r="loopback_http":r="local_network_http";let o=s.pathname.split("/").filter(Boolean),c=be(s.hash);if(!o.length&&/^seat=[a-fA-F0-9]{32}$/.test(c??""))return{origin:n,housePath:"",inviteCode:"",seatFragment:c,destinationURL:le(n,"","",c),sourceKind:r};let p=o.findIndex(k=>k.toLowerCase()==="join");if(p===-1)throw new M("MISSING_INVITE_CODE","The invite link does not include a /join path.");let f=o.slice(0,p),u=Pe(f.length>0?`/${f.join("/")}`:""),w=o.slice(p+1);if(w.length>1)throw new M("INVALID_INVITE_CODE","Unexpected path segments after /join/.");let L=s.searchParams.get("invite"),I=ke(L??w[0]??s.searchParams.get("code")??""),E=L&&w[0]?le(n,u,ke(w[0]),null)+"?invite="+I+(c?"#"+c:""):le(n,u,I,c);return{origin:n,housePath:u,inviteCode:I,seatFragment:c,destinationURL:E,sourceKind:r}}var Ie="fch_personal_prefs_v1",_e={display_name:"",index_size:"large",handedness:"right",high_contrast:!1,appearance:"system",video_layout:"around_table",auto_join_audio:!0,auto_join_camera:!0,prefer_low_bandwidth:!1},Oe=[["standard","Standard"],["large","Large"],["extra_large","Extra Large"]],Ze=[["right","Right"],["left","Left"]],Je=[["system","Match device"],["dark","Dark parlor"],["light","Light card room"]],De=[["around_table","Around the table"],["top_strip","Across the top"],["side_dock","Along the side"],["floating_tiles","Floating"],["audio_only","Audio only"],["external_call","On another call"]];function Qe(e){let t={..._e};for(let[s,a]of Object.entries(_e))typeof a=="boolean"&&typeof e?.[s]=="boolean"&&(t[s]=e[s]);for(let[s,a]of Object.entries({index_size:Oe,handedness:Ze,appearance:Je,video_layout:De}))a.some(([n])=>n===e?.[s])&&(t[s]=e[s]);return typeof e?.display_name=="string"&&(t.display_name=e.display_name.trim().slice(0,32)),t}function xe(){let e;try{e=JSON.parse(localStorage.getItem(Ie))}catch{}return Qe({...e,...window.__FCH_NATIVE_PREFS__})}var qe=globalThis.matchMedia?.("(prefers-color-scheme: dark)");function Ue(e){let t=e==="system"?qe?.matches?"dark":"light":e;document.documentElement.dataset.theme=t,document.querySelector("meta[name=theme-color]")?.setAttribute("content",t==="dark"?"#0b251e":"#f1ede4")}qe?.addEventListener("change",()=>{document.documentElement.dataset.appearance==="system"&&Ue("system")});function Le(e){let t=document.documentElement.dataset;t.handedness=e.handedness,t.indexSize=e.index_size,t.contrast=String(e.high_contrast),t.appearance=e.appearance,Ue(e.appearance)}function Ht(e){let t=Qe(e);try{localStorage.setItem(Ie,JSON.stringify(t))}catch{}return window.__FCH_NATIVE_PREFS__&&(window.__FCH_NATIVE_PREFS__=t),window.fchNative?.savePersonalPrefs?.(t),Le(t),t}function d(e,t,s){let a=document.createElement(e);return t&&(a.className=t),s!=null&&(a.textContent=s),a}function X(e,t,s="Done"){let a=d("dialog","sheet");a.id=e,a.setAttribute("aria-labelledby",e+"-title");let n=d("div","sheet-head"),r=d("h2","",t);r.id=e+"-title";let o=d("button","plain",s);r.tabIndex=-1,r.autofocus=!0,o.onclick=()=>a.close();let c=d("div","sheet-body");return n.append(r,o),a.append(n,c),document.body.append(a),a.addEventListener("close",()=>a.remove(),{once:!0}),{dialog:a,head:n,heading:r,done:o,body:c}}function Ve({title:e,message:t,action:s,danger:a=!1}){return new Promise(n=>{let{dialog:r,done:o,body:c}=X("confirm-choice",e,"Cancel"),p=d("button","btn primary"+(a?" destructive":""),s);p.onclick=()=>r.close("yes"),c.append(d("p","",t),p),r.addEventListener("close",()=>n(r.returnValue==="yes"),{once:!0}),r.showModal(),o.focus()})}function Y(e,t,s,a,n){let r=d("div","sheet-row choice-row"),o=d("div","choices");o.setAttribute("role","radiogroup"),o.setAttribute("aria-label",t);for(let[c,p]of s){let f=d("label"),u=d("input");u.type="radio",u.name=e,u.value=c,u.checked=a===c,u.onchange=()=>n(e,c),f.append(u,d("span","",p)),o.append(f)}return r.append(d("span","",t),o),r}function ae(e,t,s,a){let n=d("label","sheet-row"),r=d("input","switch");return r.type="checkbox",r.name=e,r.checked=s,r.onchange=()=>a(e,r.checked),n.append(d("span","",t),r),n}function Ke(e,t,s,a,n){let r=d("label","sheet-row"),o=d("select");o.name=e;for(let[c,p]of s)o.add(new Option(p,c,!1,a===c));return o.onchange=()=>n(e,o.value),r.append(d("span","",t),o),r}function At(e){let t=e==="tiles",s=d("div",t?"deck-preview tile-preview":"deck-preview");if(s.setAttribute("aria-hidden","true"),t)for(let[a,n]of[["Q",10],["U",1],["I",1],["Z",10]]){let r=d("span","tile-piece",a);r.append(d("span","pts",n)),s.append(r)}else for(let[a,n]of[["ace","spades"],["king","hearts"],["queen","clubs"],["jack","diamonds"],["ten","spades"]])s.append(je({rank:a,suit:n}));return s}function ze({prefs:e=xe(),kind:t,onChange:s,solo:a=!1}={}){let{dialog:n,body:r}=X("prefs-dialog","Settings");function o(p,f){e=Ht(p?{...e,[p]:f}:_e),s?.(e)}function c(){let p=d("label","sheet-row"),f=d("input");f.type="text",f.name="display_name",f.maxLength=32,f.value=e.display_name,f.autocomplete="given-name",f.onchange=()=>{o("display_name",f.value),f.value=e.display_name},p.append(d("span","","Your name"),f);let u=d("button","plain danger","Reset settings");u.onclick=async()=>{await Ve({title:"Reset settings?",action:"Reset settings",danger:!0,message:"Clear your saved name and restore card, appearance, and video settings on this device?"})&&(o(),c(),r.scrollTop=0,n.querySelector(".sheet-head button").focus())},r.replaceChildren(At(t),Y("index_size","Card & tile size",Oe,e.index_size,o),Y("high_contrast","Suit colors",[[!1,"Classic"],[!0,"4-Color"]],e.high_contrast,o),Y("handedness","Playing hand",Ze,e.handedness,o),Ke("appearance","Appearance",Je,e.appearance,o)),a?r.append(p):r.append(d("h3","","Your seat & video"),p,Ke("video_layout","Video layout",De,e.video_layout,o),ae("auto_join_audio","Join with microphone",e.auto_join_audio,o),ae("auto_join_camera","Join with camera",e.auto_join_camera,o),ae("prefer_low_bandwidth","Use less data for video",e.prefer_low_bandwidth,o)),r.append(u)}return c(),n.showModal(),n}var J={thirteen:{total:"13",target:52,title:"Both threes score 3.",math:[7,3,3],bid:8},ten:{total:"10",target:52,title:"Only the trump three scores 3.",math:[7,3],bid:6},three:{total:"4",target:11,title:"Four ways to score 1.",math:[1,1,1,1],bid:2}};function We(e,t){let s=t==="three";Object.assign(e,{points_mode:t,award_game_point:s,trump_only:!s,deal_cards:s?6:9,keep_cards:6,min_bid:s?2:5,max_bid:Number(J[t].total),allow_moon:!s,allow_call_joker:!1,enable_cut_ritual:!1})}var Tt={pitch:{points_mode:"thirteen",target_score:52,call_partner:!0,trump_only:!0,first_joker_high:!0,allow_call_joker:!1,low_to_captor:!1,must_bid_to_win:!0,auto_discard:!0,enable_cut_ritual:!1},tiles:{auto_challenge_all_words:!0,free_challenges:!0,extra_high_value_tiles:0,manual_count_aloud:!1},cribbage:{target_score:121,scoring_mode:"verified_auto",enable_skunk_tracking:!0},bridge:{scoring_mode:"chicago",allow_undo_agreement:!1},rolling_green:{deck_count:4,hand_size:7,include_jokers:!0},nerts:{nerts_pile_size:13,target_score:100,flip_count:3}};function ne(e,t,s){let a={...Tt[e]};for(let[n,r]of Object.entries(t||{}))r!=null&&(a[n]=r);if(e==="pitch"){s!=null&&(a.call_partner=s===5);let n=Object.hasOwn(J,a.points_mode)?a.points_mode:"thirteen";(!Number.isInteger(t?.target_score)||t.target_score<1||t.target_score>999)&&(a.target_score=J[n].target),We(a,n)}return a}function ce(e){return J[e.points_mode].total+"-point"}function Fe(e,t,s){let a=ne(e,t),n=(...r)=>r.filter(Boolean).join(" \xB7 ");switch(e){case"pitch":return n(ce(a)+" to "+a.target_score,a.low_to_captor?"Trick winner takes low":a.points_mode==="three"?"Low takes itself":"Two takes itself",a.points_mode!=="three"&&(a.first_joker_high?"Equal jokers":"High & low jokers"),a.must_bid_to_win?"Bid to win":"First to "+a.target_score);case"tiles":{let r=["q","z","x"].map(o=>[o,a.extra_high_value_tiles+(a["extra_"+o]||0)]);return n(a.auto_challenge_all_words?"Check every word":a.free_challenges?"Free challenges":"Miss a challenge, lose a turn",r.filter(([,o])=>o).map(([o,c])=>"+"+c+" "+o.toUpperCase()).join(", "),a.manual_count_aloud?"Count aloud":"Automatic scoring")}case"cribbage":return n(a.target_score+" holes",a.scoring_mode==="count_aloud"?"Count aloud with Muggins":"Automatic count",a.enable_skunk_tracking&&"Skunks");case"bridge":return n(a.scoring_mode==="rubber"?"Rubber":"Chicago",a.deals_per_match&&a.deals_per_match+" deals",a.allow_undo_agreement?"Table-agreed takebacks":"No takebacks");case"rolling_green":return n(a.deck_count+" decks "+(a.include_jokers?"with jokers":"without jokers"),a.hand_size+" cards each");case"nerts":return n(a.nerts_pile_size+"-card pile","Flip "+a.flip_count,"Play to "+a.target_score);default:return""}}function Ge(e,t,s){let a=d("div","vignette");return a.setAttribute("role","img"),a.setAttribute("aria-label",e),a.innerHTML=`<svg viewBox="0 0 340 ${t}" aria-hidden="true" fill="none" stroke-linejoin="round" stroke-linecap="round">${s}</svg>`,a}function P(e,t,s,a,n=0){return`<g transform="translate(${s} ${a}) rotate(${n})">
    <rect x="-21" y="-19" rx="5" width="42" height="42" fill="#9e6336"/>
    <rect x="-21" y="-22" rx="5" width="42" height="42" fill="#f3d29d" stroke="#c58c54"/>
    <path fill="none" d="M-19 8v-24q0-4 4-4h30" stroke="#fff2cd" stroke-width="1.6"/>
    <text x="-14" y="6" fill="#342417" font-size="27" font-weight="600">${e}</text>
    <text x="18" y="16" text-anchor="end" fill="#342417" font-size="13" font-weight="650">${t}</text>
  </g>`}function Nt(e){return Ge(e?e+" extra sets of Q, Z and X joining the bag":"Q, Z and X resting outside the bag",135,`
    <g class="raised-art">
      <path d="M228 53c-11-10-17-28-9-30q17 5 32 1t34 1q17-3 24 2l-15 28q53 74-31 71-88 7-35-73Z" fill="#35836e" stroke="#195442" stroke-width="1.4"/>
      <path d="M233 57q-24 55 9 66-44-7-9-66m49-1q3 47-13 68 59 1 13-68" fill="#1e6553"/>
      <path d="M220 25q39-15 87 2-45 13-87-2" fill="#103d32"/>
      <path d="M230 49q29 10 65 1m-61 5q30 9 61 0q26 0 25 24m-30-25q16 1 18 33" stroke="#e0c596" stroke-width="3"/>
      ${e>1?`
        <g transform="translate(15 4) scale(.94)">
          ${P("Q",10,40,50,-8)}${P("Z",10,96,39,4)}${P("X",8,151,30,11)}
          ${P("Q",10,58,108,6)}${P("Z",10,114,96,-6)}${P("X",8,169,86,10)}
        </g>`:e?`
        ${P("Q",10,82,72,-12)}${P("Z",10,140,52,6)}${P("X",8,202,36,14)}`:`
        ${P("Q",10,46,86,-6)}${P("Z",10,100,84,5)}${P("X",8,154,86,-4)}`}
    </g>`)}function Pt(){return Ge("Z, I and P on a triple word score beside a shared paper sheet where 76 is crossed out and 118 is written beneath it.",132,`
    <g class="raised-art">
      <rect x="53" y="15" width="48" height="70" rx="4" fill="#973944"/>
      <text x="77" y="32" text-anchor="middle" fill="white" font-size="14" font-weight="700">3W</text>
      ${P("Z",10,29,60)}${P("I",1,77,60)}${P("P",3,125,60)}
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
    </g>`)}function Bt(e,t,s,a,n,r){let o=d("div","sheet-row"),c=d("div","stepper"),p=d("input");p.type="number",p.inputMode="numeric",p.min=a,p.max=n,p.value=s,p.required=!0,p.name=e,p.setAttribute("aria-label",t);let f=d("button","","\u2212"),u=d("button","","+");function w(){f.disabled=p.valueAsNumber<=a,u.disabled=p.valueAsNumber>=n,p.validity.valid&&r(e,p.valueAsNumber)}return f.setAttribute("aria-label","Decrease "+t.toLowerCase()),u.setAttribute("aria-label","Increase "+t.toLowerCase()),f.onclick=()=>{p.stepDown(),w()},u.onclick=()=>{p.stepUp(),w()},p.oninput=w,f.disabled=s<=a,u.disabled=s>=n,c.append(f,p,u),o.append(d("span","",t),c),o}function Rt({body:e,head:t,done:s,cancel:a,rules:n,readOnly:r,solo:o,seats:c,onChange:p}){t.insertAdjacentHTML("afterbegin",`<svg class="fan" viewBox="0 0 134 126" aria-hidden="true">
          <use href="#pr-back" transform="translate(2 31) rotate(-24 35 40) scale(.64)"/>
          <use href="#pr-face-JD" transform="translate(32 8) rotate(-6 32 43) scale(.66)"/>
          <use href="#pr-face-AS" transform="translate(57 15) rotate(15 36 45) scale(.69)"/>
        </svg>`);let f=d("div","pitch-settings"),u=l=>f.querySelector(l),w=l=>[...f.querySelectorAll(l)],L={...n},I=c,E=L.target_score!==J[L.points_mode].target;f.innerHTML=String.raw`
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
            <p class="pane" data-deal="13">The off-jack (J♦) and off-three (3♦) are trump.</p>
            <p class="pane" data-deal="10">J♦ stays trump. 3♦ plays as a plain diamond (0).</p>
            <p class="pane" data-deal="4">Highest &amp; lowest trump dealt <span class="break">· </span><span>no jokers, off-jack or scoring threes.</span></p>
          </div>
          <div class="equation stack"></div>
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
                <g fill="currentColor" text-anchor="middle">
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
    </details>`;let k=u("#pr-points"),_=()=>({mode:J[n.points_mode].total,score:n.target_score,two:n.low_to_captor?"trick":"self",rank:n.first_joker_high?"equal":"high",win:n.must_bid_to_win?"bid":"first"});function g(){let l={H:"heart",D:"diamond",S:"spade",C:"club"},i={A:[[50,70,55]],2:[[50,31,42],[50,109,42]],3:[[50,28,36],[50,70,36],[50,112,36]],10:[...[21,54,86,119].flatMap(b=>[[36.8,b,20],[63.2,b,20]]),[50,37,21],[50,103,21]]},h='<rect x=".8" y=".8" width="98.4" height="138.4" rx="7.4" fill="var(--paper-stock,#fffdf6)" stroke="var(--edge-stock,#cec9b8)" stroke-width="1.6"/>',m=b=>'<g transform="rotate(180 50 70)">'+b+"</g>";function B(b){if(b==="joker"||b==="low")return'<use href="#pr-motley"'+(b==="low"?' filter="url(#pr-mono)"':"")+"/>";let j=b.startsWith("pip-"),S=b.slice(j?4:0,-1),K=b.at(-1),Q="HD".includes(K)?"var(--pr-card-ink,#c12e3e)":"#172e28";function R(z,q,W){return'<use fill="'+Q+'" x="'+(z-W/2)+'" y="'+(q-W/2)+'" width="'+W+'" height="'+W+'" href="#pr-'+l[K]+'"/>'}function V(z,q,W,rt){return'<text x="'+z+'" y="'+q+'" font-size="'+W+'" fill="'+Q+'" font-family="Arial,sans-serif" font-weight="bold" text-anchor="middle" textLength="'+rt+'" lengthAdjust="spacingAndGlyphs">'+S+"</text>"}if(j)return V(50,62,68,S==="10"?78:52)+R(50,102,52);let T=S==="10"?V(15.25,25,28,26)+R(14,37.5,20):V(13.5,26.5,31,19)+R(13.5,39,21);if(S==="J"){let q=(K==="H"?'<use href="#pr-knave-head" transform="translate(90 0) scale(-1 1)"/>':'<use href="#pr-knave-head" style="--cap:#285678"/>')+R(78,26,K==="H"?30:34)+'<use href="#pr-doublet"/>';return T+m(T)+'<use href="#pr-court-frame"/>'+q+m(q)+'<use href="#pr-clasp"/>'}return T+m(T)+i[S].map(([z,q,W])=>q>70?m(R(100-z,140-q,W)):R(z,q,W)).join("")}let x=new Set(w("[data-card]").map(b=>b.dataset.card).concat(["low"]));u("#pr-faces").innerHTML=[...x].map(b=>'<g id="pr-face-'+b+'">'+h+B(b)+"</g>").join("")}g();for(let{total:l,math:i}of Object.values(J)){let h=document.createElement("div");h.dataset.deal=l,h.className="pane",h.innerHTML=i.join("<i>+</i>")+"<i>=</i><b>"+l+" points</b>",u(".equation").append(h)}let y=l=>/^[1-9][0-9]{0,2}$/.test(l),$=l=>l.trim().replace(/^0+(?=[0-9])/,"");function C(l){return l==="4"?{title:"Low trump",self:"Low takes itself",trick:"Trick winner takes low"}:{title:"Two of trump",self:"Two takes itself",trick:"Trick winner takes 2"}}function v(l,i){let h=u(l);h.textContent!==String(i)&&(h.textContent=i)}function N(l,i){l.inert=!i}function O({mode:l,score:i,win:h}){let m=c===4||c===6,[B,x]=m?["We","They"]:["Pat","May"],b=J[n.points_mode].bid,j=i<=b,S=Math.max(0,i-b-2),K=j?"Set":S+b,Q=Number(l)-(j?0:b),R=Math.max(0,i-Math.ceil(Q/2)),V=R+Q,T=x+(m?" win":" wins")+"!";v(".winning .choice:nth-child(2) span","First to "+i),v("#pr-bidder",B),v("#pr-defender",x),v("#pr-bid-label","Bid "+b),v("#pr-bs",S),v("#pr-be",K),v("#pr-ds",R),v("#pr-de",V),v("#pr-play-on","past "+i+" \xB7 play on \u2193"),v("#pr-won","\u2713 "+T),v("#pr-bid-story",x+(m?" pass ":" passes ")+i+" on defense. To win, "+(m?"they still have to make their":"she still has to make her")+" own bid and finish with at least "+i+"."),v("#pr-first-title","First to "+i+" wins."),v("#pr-first-story",x+(m?" reach ":" reaches ")+V+" on defense. That\u2019s enough to win, even though "+(m?"we":"Pat")+" won the bid.");let z=j?m?" and are set":" and is set":", "+S+" to "+K;u(".scorebook").setAttribute("aria-label",B+(m?" bid ":" bids ")+b+z+". "+x+" on defense, "+R+" to "+V+". "+(h==="bid"?"Play on.":T))}function H(l){let{mode:i,rank:h,two:m,win:B}=l,x=i==="4",b=h==="high",j=i==="13",S=J[n.points_mode];Object.assign(f.dataset,{mode:i,rank:h,two:m,win:B}),v("#pr-counter",S.title),v("#pr-size",x?"52 cards":"54 cards"),v("#pr-suits",x?"All four suits":"Trump only");for(let T of w("[data-deal]"))N(T,i===T.dataset.deal);v(".off3 .val",j?"+3":"0"),N(u(".classic"),x),N(u(".lineup"),!x);let K=b?"high joker, low joker":"two equal jokers";u(".lineup").setAttribute("aria-label",(j?"Nine":"Eight")+" scoring cards. Ace of hearts, jack of hearts, off-jack of diamonds, "+K+", ten of hearts, one point each. Three of hearts, three points. Three of diamonds, "+(j?"three points.":"not trump, zero.")+" Two of hearts, one point.");for(let T of w(".second"))T.querySelector("use").setAttribute("href",b?"#pr-face-low":"#pr-face-joker");let Q=C(i);v("#pr-two-title",Q.title),v(".low .choice:first-child span",Q.self);let R=x?"the two of hearts, the lowest trump dealt":"the two of hearts";u(".trick").setAttribute("aria-label","May plays "+R+". Pat wins with the ace. "+(m==="self"?"May keeps":"Pat takes")+" the low point."),N(u(".joker-controls .options-grid"),!x);for(let T of w("input[name=first_joker_high]"))T.disabled=x;N(u(".no-jokers"),x),N(u(".jack-row"),!x),N(u(".pack"),x),u(".jack-row").setAttribute("aria-label","Off-jack of diamonds, "+K+", ten of hearts in descending order.");let V=[x?"low-"+m:m,x?"none":h,B];for(let T of w("[data-when]"))N(T,V.includes(T.dataset.when));O(l)}function A(){let l=$(k.value),i=y(l);k.classList.toggle("long",k.value.length>3),k.style.setProperty("--digits",Math.max(1,Math.min(4,k.value.length))),v(".target span",l==="1"?"point":"points"),v("#pr-message",i?"":"Enter 1 to 999."),k.setAttribute("aria-invalid",String(!i)),k.setCustomValidity(i?"":"Enter 1 to 999."),H(_()),p(c)}function Z(){Object.assign(n,L),o&&(c=I),E=L.target_score!==J[L.points_mode].target,k.value=String(L.target_score);for(let l of e.querySelectorAll("input[type=radio]"))l.checked=l.value===String(l.name==="seats"?c:n[l.name]);A()}if(e.prepend(f),Z(),r){for(let l of w("input[type=radio]"))l.parentElement.hidden=!l.checked,l.remove();f.classList.add("read-only"),k.replaceWith(d("strong","",String(n.target_score)));for(let l of w(".options-grid"))l.removeAttribute("role");u(".play h2").textContent="Play to"}else k.onfocus=()=>k.select(),k.oninput=()=>{let l=$(k.value);y(l)&&(n.target_score=Number(l),E=!0),A()},k.onblur=()=>{k.value=$(k.value)||String(n.target_score),A()},k.onkeydown=l=>{l.key==="Enter"&&!l.isComposing&&(l.preventDefault(),s.click())},f.onchange=l=>{let{type:i,name:h,value:m}=l.target;i==="radio"&&(h==="points_mode"?(We(n,m),!E&&y(k.value)&&(n.target_score=J[m].target,k.value=String(n.target_score))):n[h]=m==="true",A())},o&&e.prepend(Y("seats","Players",[[4,"4-handed"],[5,"5-handed"]],c,(l,i)=>{c=i,n.call_partner=i===5,A()}));let F=e.closest("dialog");function D(l){if(l.key!=="Escape"||l.isComposing||l.defaultPrevented||!F.open||!F.contains(l.target)&&l.target!==document.body)return;let i=u("details");l.repeat||s.disabled?l.preventDefault():a.hidden?i.open&&(l.preventDefault(),i.open=!1,u("summary").focus()):(l.preventDefault(),Z())}return document.addEventListener("keydown",D),F.addEventListener("close",()=>document.removeEventListener("keydown",D),{once:!0}),l=>{c=l,H(_())}}function Ye({kind:e,name:t,rules:s,seatCount:a,solo:n=!1,readOnly:r=!1,saveLabel:o,onSave:c}){let{dialog:p,head:f,heading:u,done:w,body:L}=X("rules-dialog","House Rules"),I=d("small","muted");u.append(I);let E=d("button","plain","Cancel");E.onclick=()=>p.close();let k=d("div","sheet-actions");k.append(E,w),f.append(k);let _=d("p","status-note");_.setAttribute("role","alert");let g=ne(e,s);e==="pitch"&&!r&&!n&&(g.call_partner=!0);let y={...g},$=a,C=d("div"),v=d("details","variations"),N=d("summary","","House variations"),O=d("div");v.append(N,O),L.append(C,v,_),L.addEventListener("input",A);let H=JSON.stringify(g);function A(){I.textContent=[e==="pitch"?ce(y)+" "+t:t,$>1?$+"\xA0players":null].filter(Boolean).join(" \xB7 ");let i=!r&&(H!==JSON.stringify(y)||n&&$!==a||L.querySelector("input:invalid"));E.hidden=!i,w.className=i?"btn primary":"plain",w.textContent=i?o||(n?e==="tiles"?"Start again":"Deal again":"Save"):"Done"}w.onclick=async()=>{let i=L.querySelector("input:invalid");if(i)return i.reportValidity();if(E.hidden)return p.close();w.disabled=!0,_.textContent="";try{await c({...y},$)!==!1&&p.close()}catch(h){_.textContent=h.message,_.scrollIntoView({block:"nearest"})}finally{w.disabled=!1}};function Z(i,h){if(y[i]=h,["auto_challenge_all_words","scoring_mode","extra_high_value_tiles","manual_count_aloud"].includes(i)){let m=L.scrollTop;D(),(L.querySelector(`[name="${i}"][value="${h}"]`)||L.querySelector(`[name="${i}"]`))?.focus({preventScroll:!0}),L.scrollTop=m}A()}function F(i,h,m,B,x,b){let j=y[h],S=d("div","rule");if(r){let K=d("div","sheet-row"),Q=B?.find?.(([R])=>R===j)?.[1]??(typeof j=="boolean"?j?"Yes":"No":j);K.append(d("span","",m),d("strong","",Q)),S.append(K)}else Array.isArray(B)?S.append(Y(h,m,B,j,Z)):B?S.append(Bt(h,m,j,B.min,B.max,Z)):S.append(ae(h,m,j,Z));b&&S.append(b),x&&S.append(d("p","rule-note",x)),i.append(S)}function D(){C.replaceChildren(),O.replaceChildren();let i=(...m)=>F(C,...m),h=(...m)=>F(O,...m);switch(e){case"tiles":i("auto_challenge_all_words","Look up words",[[!0,"Every play"],[!1,"On challenge"]]),y.auto_challenge_all_words||i("free_challenges","Failed challenge",[[!0,"No penalty"],[!1,"Lose a turn"]]),h("extra_high_value_tiles","Extra Q, Z & X tiles in the bag",[[0,"None"],[1,"1 of each"],[2,"2 of each"],...y.extra_high_value_tiles>2?[[y.extra_high_value_tiles,y.extra_high_value_tiles+" of each"]]:[]],y.extra_high_value_tiles>0?null:"Standard 100-tile bag (one Q, one Z and one X).",y.extra_high_value_tiles>0?Nt(y.extra_high_value_tiles):null),h("manual_count_aloud","Score sheet",[[!1,"Automatic"],[!0,"Write by hand"]],y.manual_count_aloud?"Count the tiles out loud and write or correct any running total on the shared sheet. Leftover tiles are tallied at the end.":"The table totals each play and writes the running score on the sheet.",y.manual_count_aloud?Pt():null);break;case"cribbage":i("target_score","Board",[[121,"121 holes"],[61,"61 holes"]]),i("scoring_mode","Show",[["verified_auto","Automatic"],["count_aloud","Count aloud"]],y.scoring_mode==="count_aloud"?"Muggins applies. Miss two points in your count and an opponent can claim those two.":null),h("enable_skunk_tracking","Track skunks and double skunks");break;case"bridge":i("scoring_mode","Scoring",[["chicago","Chicago"],["rubber","Rubber"]]),n||h("allow_undo_agreement","Table-agreed takebacks",null,"All four players must agree to take back the last bid or card.");break;case"rolling_green":i("deck_count","Decks in the circle",{min:4,max:8}),i("hand_size","Cards per hand",{min:1,max:13}),h("include_jokers","Include jokers in each deck");break;case"nerts":i("target_score","Play to",{min:1,max:999}),i("nerts_pile_size","Nerts pile",{min:1,max:47}),h("flip_count","Turn over",{min:1,max:3});break}v.hidden=!O.childElementCount,A()}let l;return e==="pitch"?(p.classList.add("pitch-rules"),C.remove(),v.remove(),l=Rt({body:L,head:f,done:w,cancel:E,rules:y,readOnly:r,solo:n,seats:$,onChange(i){$=i,A()}})):D(),p.updateSeatCount=i=>{i===$||n||($=i,l?.(i),A())},p.showModal(),p}var de={pitch:{name:"Pitch",seats:["You","Grandpa","May","Frank","Jo"]},rolling_green:{name:"Rolling Green Shuffle",seats:["You","Grandpa","May","Frank"]},nerts:{name:"Nerts",seats:["You","May","Frank","Jo"]},cribbage:{name:"Cribbage",seats:["You","Grandpa"]},bridge:{name:"Bridge",seats:["North","East","You","West"]},tiles:{name:"Tiles",seats:["You","Grandpa"]}};var Xe=e=>"fch_solo_setup_v1_"+e;function $e(e,t={}){let s=e==="pitch"&&t?.seatCount===4?4:de[e].seats.length,a={};for(let[n,r]of Object.entries(ne(e))){let o=t?.rules?.[n];typeof o==typeof r&&(a[n]=o)}return e==="bridge"&&(a.allow_undo_agreement=!1),{rules:ne(e,a,s),seatCount:s}}function pe(e){try{return $e(e,JSON.parse(localStorage.getItem(Xe(e))))}catch{return $e(e)}}function et(e,{rules:t,seatCount:s}){let a=`${s} players`;switch(e){case"pitch":return`${a} \xB7 ${ce(t)} to ${t.target_score}`;case"rolling_green":return`${a} \xB7 ${t.deck_count} decks`;case"nerts":return`${a} \xB7 ${t.nerts_pile_size}-card pile`;case"cribbage":return`${a} \xB7 ${t.target_score} holes`;case"bridge":return`${a} \xB7 ${t.scoring_mode==="rubber"?"Rubber":"Chicago"}`;case"tiles":return t.extra_high_value_tiles?`${a} \xB7 +${t.extra_high_value_tiles} each of Q, Z & X`:a}}function tt(e,t){try{localStorage.setItem(Xe(e),JSON.stringify($e(e,t)))}catch{}}var ue=document.getElementById("solo-style"),st=document.getElementById("my-deck"),at=document.getElementById("house-rules"),Kt=[...document.querySelectorAll('#solo a[href*="?game="]')],Ce=document.getElementById("join-table");if(Ce){let e=document.getElementById("invite-link"),t=document.getElementById("invite-error");Ce.hidden=!1,e.oninput=()=>{t.textContent=""},Ce.onsubmit=s=>{s.preventDefault();try{let{destinationURL:a}=ye(e.value);e.value="",location.assign(a)}catch{t.textContent="Paste the whole link your host sent you.",e.focus()}}}function nt(){for(let e of Kt){let t=new URL(e.href).searchParams.get("game"),[s,a]=et(t,pe(t)).split(" \xB7 "),n=e.querySelector("small");n.textContent=s,a&&n.append(" \xB7 ",d("span","variation",a))}}function It(){let{dialog:e,body:t}=X("solo-rules","House Rules");for(let[s,a]of Object.entries(de)){let n=d("button","sheet-link"),r=d("span","",a.name),o=d("span","muted"),c=()=>{let{rules:p,seatCount:f}=pe(s),u=s==="pitch"?`${f}-handed \xB7 `:"";o.textContent=u+Fe(s,p,f)};c(),r.append(o),n.append(r),n.onclick=()=>Ye({kind:s,name:a.name,...pe(s),solo:!0,saveLabel:"Save",onSave(p,f){tt(s,{rules:p,seatCount:f}),c(),nt()}}),t.append(n)}e.showModal()}async function Me(e){if(ue&&(ue.disabled=location.hash!=="#solo",ue.disabled)){for(let s of document.querySelectorAll("dialog.sheet[open]"))s.close();return}let t=await window.fchNativeReady;e?.persisted&&await t?.getPersonalPrefs(),Le(xe()),nt(),st.disabled=at.disabled=!1}st.onclick=()=>ze({solo:!!ue});at.onclick=It;window.addEventListener("pageshow",Me);window.addEventListener("hashchange",Me);Me();export{Ve as confirmChoice};
