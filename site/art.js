var pe={clubs:"\u2663",diamonds:"\u2666",hearts:"\u2665",spades:"\u2660"},Ve={clubs:"Clubs",diamonds:"Diamonds",hearts:"Hearts",spades:"Spades"},ne={two:"2",three:"3",four:"4",five:"5",six:"6",seven:"7",eight:"8",nine:"9",ten:"10",jack:"J",queen:"Q",king:"K",ace:"A"};var ke={hearts:!0,diamonds:!0,spades:!1,clubs:!1},Ge='<svg class="jester-hat-svg is-high" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/></svg>',Ue='<svg class="jester-hat-svg is-low" viewBox="0 0 24 24" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linejoin="round" stroke-linecap="round" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" d="M6.3 19.6Q12.0 18.0 17.7 19.6"/><circle cx="3.1" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="12.0" cy="3.5" r="1.55" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="20.9" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/></svg>',Fe='<svg class="joker-star-svg is-high" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" stroke="none" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/></svg>',Ye='<svg class="joker-star-svg is-low" viewBox="0 0 24 24" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/></svg>';function re(e){return e?Ge:Ue}function Xe(e){return e?Fe:Ye}function et(e){let t=e?.face||e;if(!t)return{label:"?",suit:"",suitKey:"",rankKey:"",red:!1,isJoker:!1,isHighJoker:!1};if(t.kind==="joker"||t.joker){let d=String(t.joker||t.tier||"").toLowerCase()==="high";return{label:d?"High":"Low",suit:d?"\u2605":"\u2606",suitKey:d?"joker-hi":"joker-lo",rankKey:d?"high_joker":"low_joker",red:!1,isJoker:!0,isHighJoker:d}}let s=String(t.suit||"").toLowerCase(),a=String(t.rank||"").toLowerCase(),r=pe[s]||t.suit||"";return{label:ne[a]||String(t.rank||""),suit:r,suitKey:s,rankKey:a,red:s==="hearts"||s==="diamonds",isJoker:!1,isHighJoker:!1}}function ye(e,{displayMode:t="fanSide",pitchRole:s=null,trumpSuitForAccent:a=null,isMandatoryKeeper:r=!1,isMarkedDiscard:n=!1,playable:o=!1,selected:d=!1,winner:p=!1,dimmed:f=!1,compact:u=!1,back:_=!1,deckBack:M="burgundy",equalJokers:V=!1,onClick:E=null}={}){let k=o||E?"button":"div",x=document.createElement(k);if(k==="button"&&(x.type="button"),_)return x.className=`fch-card back back-${M}`+(u?" compact":"")+(o?" playable":""),x.innerHTML='<span class="back-emblem">\u2660</span>',E&&(x.onclick=E),x;let m=et(e),w=!!s?.isTrump,C=V||m.isHighJoker,$="fch-card";if($+=t==="cascadeTop"?" cascade-top":" fan-side",m.red&&($+=" red"),m.suitKey&&($+=" "+(m.isJoker&&V?"joker-equal":m.suitKey)),w){$+=" is-trump";let B=s?.effectiveTrump||a;B&&($+=` trump-${B}`)}u&&($+=" compact"),o&&($+=" playable"),d&&($+=" selected"),p&&($+=" winner"),f&&($+=" dimmed"),n&&($+=" marked-discard"),x.className=$,x.setAttribute("aria-label",m.isJoker?V?"Joker":m.isHighJoker?"High Joker":"Low Joker":`${m.label} of ${Ve[m.suitKey]||m.suit}`);let b=m.label==="10",N=m.isJoker?`<span class="rk joker-rk">${re(C)}</span>`:`<span class="rk${b?" is-ten":""}">${X(m.label)}</span>`,z=m.isJoker?`<span class="sp joker-sp">${Xe(C)}</span>`:`<span class="sp">${X(m.suit)}</span>`;if(t==="cascadeTop"){let B=m.isJoker?`<span class="center-pip joker-emblem" aria-hidden="true">${re(C)}</span>`:`<span class="center-pip" aria-hidden="true">${X(m.suit)}</span>`;x.innerHTML=`
      <span class="cascade-strip">${N}${z}</span>
      ${B}
    `}else{let B="";if(s?.kind==="off_jack"&&s.effectiveTrump){let R=pe[s.effectiveTrump]||"";B=`<span class="micro-trump${ke[s.effectiveTrump]?" red":""}" title="Off-Jack trump">${R}</span>`}else if(s?.kind==="off_three"&&s.effectiveTrump){let R=pe[s.effectiveTrump]||"";B=`<span class="micro-trump${ke[s.effectiveTrump]?" red":""}" title="Off-Three trump">${R}</span>`}let K=m.rankKey==="king"||m.rankKey==="queen"||m.rankKey==="jack",Z;m.isJoker?Z=u?`<span class="center-joker" aria-hidden="true">${re(C)}</span>`:`<span class="center-pip joker-emblem" aria-hidden="true">${re(C)}</span>`:K?Z=`<span class="center-court" aria-hidden="true"><b>${m.rankKey==="king"?"\u2654":m.rankKey==="queen"?"\u2655":"\u2657"}</b><i>${X(m.suit)}</i></span>`:Z=`<span class="center-pip" aria-hidden="true">${X(m.suit)}</span>`;let G=n?'<span class="discard-x" aria-hidden="true">\xD7</span>':"";x.innerHTML=`
      <span class="jumbo-strip">${N}${z}${B}</span>
      ${Z}
      ${G}
    `}return E&&(x.onclick=E),x}function X(e){return String(e).replace(/[&<>"']/g,t=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"})[t])}var tt={hearts:"M20 38C18 33 1 23 1 12A10 10 0 0 1 20 7A10 10 0 0 1 39 12C39 23 22 33 20 38Z",diamonds:"M20 0Q27 11 37 20Q27 29 20 40Q13 29 3 20Q13 11 20 0Z",spades:"M20 0C17 5 1 16 1 24C1 34 13 37 18.5 29Q18 35 12 39H28Q22 35 21.5 29C27 37 39 34 39 24C39 16 23 5 20 0Z",clubs:"M17 19A10 10 0 1 1 23 19C31 13 40 18 40 26C40 36 26 39 22 30Q22 36 28 39H12Q18 36 18 30C14 39 0 36 0 26C0 18 9 13 17 19Z"};function te(e,t,s,a,r=!1){return`<path d="${tt[e]}" fill="currentColor" transform="translate(${t} ${s}) rotate(${r?180:0}) scale(${a/40}) translate(-20 -20)"/>`}var at='<path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/>',st='<path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linejoin="round" stroke-linecap="round" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" d="M6.3 19.6Q12.0 18.0 17.7 19.6"/><circle cx="3.1" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="12.0" cy="3.5" r="1.55" fill="none" stroke="currentColor" stroke-width="1.65"/><circle cx="20.9" cy="14.1" r="1.5" fill="none" stroke="currentColor" stroke-width="1.65"/>',rt='<path fill="currentColor" stroke="none" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>',nt='<path fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" d="M12 2.4L14.85 8.55L21.6 9.35L16.6 14.0L17.95 20.65L12 17.35L6.05 20.65L7.4 14.0L2.4 9.35L9.15 8.55Z"/>';var ee="#182b44",oe="#bb302d",ot="#5a2d82",O="#e5a636",ue="#fff7e1";function it(e){let t=e?ee:"#272727",s=e?O:"#ababab",a=e?ot:"#686868",r=e?O:t;return`<g transform="translate(58 36) scale(.85)">
  <g stroke="${s}" fill="none">
   <circle cx="66" cy="104" r="62" stroke-width="2"/><circle cx="66" cy="104" r="57"/>
   ${Array.from({length:30},(n,o)=>`<path d="M66 48v5" transform="rotate(${o*12} 66 104)"/>`).join("")}
  </g>
  <g stroke="${t}" stroke-linejoin="round" stroke-width="2.6">
    <path fill="${a}" d="M35 75Q23 37 1 53Q4 19 50 26Q77 1 107 12Q91 12 91 53Q131 29 129 85Q109 60 87 84L66 102Z"/>
    <path fill="${r}" d="M53 69Q78 66 93 72C92 14 118 25 121 40C109 3 60 6 53 69ZM35 76Q31 27 5 46Q34 22 49 69Z"/>
    <path fill="${a}" d="M47 106L8 122L29 133L16 159L51 149L65 184L80 150L107 161L100 127L119 108L77 109Z"/>
    <path fill="${r}" d="M47 104L29 133L48 127L65 184L80 129L96 138L84 92Z"/>
    <path fill="${s}" d="M37 79Q11 91 31 99Q16 113 35 112Q28 127 53 114L69 103L69 81Z"/>
    <path fill="${e?ue:"#fafafa"}" d="M43 78L88 68Q96 76 93 87L102 96L93 98Q93 117 74 122Q52 121 47 99Q30 91 43 78Z"/>
    <path fill="${s}" d="M32 75Q61 50 98 63L99 73Q62 63 35 84Z"/>
    <path fill="${t}" d="M74 85Q79 78 87 83L84 86Q79 83 74 85ZM69 101Q76 111 87 99Q79 116 69 101Z"/>
    <path d="M81 89h1m-29-12 1 14m18-23-2-9M43 79q12 0 10 12" fill="none"/>
    ${[[4,53],[105,12],[129,85],[8,122],[16,159],[65,184],[107,161],[119,108]].map(([n,o])=>`<circle cx="${n}" cy="${o}" r="5.2" fill="${s}"/>`).join("")}
  </g>
  <path fill="${s}" d="M67 129l7 11-7 11-7-11zM30 2l3 9 9 3-9 3-3 9-3-9-9-3 9-3z"/>
 </g>`}function lt(e,t){let s=t==="spades"||t==="clubs"?ee:oe,a=t==="hearts"||t==="spades",n=e==="jack"?`<path fill="${a?oe:"#27577c"}" d="M18 35Q-4 16 26 14Q43-2 71 19L68 35Z"/>
   <path fill="${O}" d="M31 28Q34 9 9 3Q10 15 31 28Z"/>`:`<path fill="${O}" d="M18 32L9 7L30 21L41 3L53 20L72 8L66 32Z"/><path fill="${oe}" d="M41 11l5 9-5 6-5-6Z"/>`,o=`<g stroke="${ee}" stroke-width="2.2" stroke-linejoin="round">
   <path fill="${s}" d="M1 101V82L33 60L80 78L94 106Z"/>
   <path fill="${O}" d="M26 35Q3 56 18 62Q6 78 21 78Q6 93 29 91L47 69L47 39Z"/>
   <path fill="${ue}" d="M34 37L63 32L66 46L72 52L65 54Q66 75 49 72L32 62L32 55Q22 51 27 45Z"/>
   <path d="M50 46q6-6 12-2m-7 3h3m-3 13l8-1M24 49l-5 11m10-1-8 14m4 1-3 9" stroke-linecap="round" fill="none"/>
   ${e==="king"?`<path fill="${O}" d="M33 54Q42 67 51 55L63 56L68 62L55 61L64 69L57 85L35 72Z"/>`:""}
   ${n}<path fill="${O}" d="M17 30L68 26V35L17 40Z"/>
   <path stroke-width="4" d="M23 35l39-4" stroke-dasharray="4 3"/>
   <path fill="${O}" d="M20 97l58-29 4 7-50 28Z"/>
   <path fill="${ee}" d="M4 95l10-9 3 10Z"/>
   <path d="M82 26l4 70M79 51h12" stroke-width="4"/>
   ${e==="queen"?`<circle fill="${oe}" cx="82" cy="31" r="10"/><circle fill="${O}" cx="82" cy="31" r="4"/>`:`<path fill="${O}" d="M82 12L76 32L82 47L88 32Z"/>`}
 </g>`,d=`<g transform="${a?"translate(97 0) scale(-1 1)":"translate(0 0)"}">
    ${o}<path fill="${ue}" d="M61 2H96V41L79 48L61 36Z"/>
    ${te(t,79,21,t==="diamonds"?38:33)}</g>`;return`<g transform="translate(55 20)"><rect x=".5" y=".5" width="96" height="210" fill="none" stroke="${ee}"/>${d}<g transform="rotate(180 48.5 105)">${d}</g></g>`}function ct({rank:e,suit:t,joker:s}){if(s)return it(s==="high");if(["king","queen","jack"].includes(e))return lt(e,t);if(e==="ace")return te(t,90,126,68);let a=Number(ne[e]),n=(a>=9?[43,98,154,209]:a>=6?[43,126,209]:[48,204]).flatMap(o=>a<4?[[98,o]]:[[79,o],[131,o]]);return[3,5,9].includes(a)&&n.push([a===3?98:105,126]),[7,8,10].includes(a)&&n.push([105,a===10?70.5:84]),[8,10].includes(a)&&n.push([105,a===10?181.5:168]),n.map(([o,d])=>te(t,o,d,30,d>126)).join("")}function we({face:e}){let{rank:t,suit:s,joker:a}=e,r=ne[t],n=a==="high",o=a?`<g transform="translate(6 11) scale(1.92)">${n?at:st}</g>
    <g transform="translate(10 61) scale(1.58)">${n?rt:nt}</g>
    <text transform="translate(20 151) rotate(-90)" font-size="17.5" letter-spacing="1.5">JOKER</text>`:`<text x="29" y="55" font-size="61" ${t==="ten"?'textLength="49" lengthAdjust="spacingAndGlyphs"':""}>${r}</text>${te(s,29,84,42)}`;return`<svg class="paper ${s||(n?"joker joker-hi":"joker joker-lo")}" viewBox="0 0 180 252" aria-hidden="true">
   <g class="pc-art">${ct(e)}</g>
   <g fill="currentColor" text-anchor="middle" font-family="Helvetica Neue,Arial,sans-serif" font-weight="700">
    <g transform="translate(0 2)">${o}</g>
    <g transform="rotate(180 90 126) scale(.51)">${o}</g>
   </g></svg>`}var _e=`<svg width="0" height="0" aria-hidden="true" style="position:absolute">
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
     <circle r="16" fill="#fff2d9"/><g color="#9f3434">${te("spades",0,0,20)}</g>
    </g>
   </symbol>
  </defs></svg>`,xe='<svg class="back" aria-hidden="true" viewBox="0 0 112 156"><use href="#back"/></svg>';var U=(e,t)=>we({face:{rank:e,suit:t}}),$e=U("jack","diamonds"),dt=U("queen","hearts"),pt=U("ace","spades"),Le=U("three","hearts"),ut=U("king","clubs"),Me=U("ace","hearts");function fe(e,t){return e.map((s,a)=>`<span style="--tilt:${(a-(e.length-1)/2)*t}deg">${s}</span>`).join("")}function ft(){let e="";for(let s of[17,31,48,62])for(let a=0;a<15;a++)e+=`<circle cx="${16+a*12+Math.floor(a/5)*10}" cy="${s}" r="3.2" fill="#60301c"/>`;let t=(s,a,r)=>`<g transform="translate(${s} ${a})">
    <ellipse rx="12" ry="3" cx="7" fill="#552509" opacity=".4"/>
    <path d="M-3 0l-3-33h12L3 0Z" fill="${r}" stroke="#562314" stroke-opacity=".4"/>
    <ellipse cy="-33" rx="6.2" ry="3.3" fill="${r}"/>
    <path d="M-3-29l2 23" stroke="#fff" opacity=".5" stroke-width="2"/>
  </g>`;return`<svg viewBox="-4 -42 228 132" aria-hidden="true" class="board">
    <rect width="220" height="86" rx="9" fill="#924526"/>
    <rect width="220" height="79" rx="9" fill="#edb971"/>
    <path d="M7 39h206M75 8v63M145 8v63" stroke="#ae6932"/>
    ${e}${t(99,17,"#2f5378")}${t(123,17,"#2f5378")}
    ${t(159,48,"#c63327")}${t(183,48,"#c63327")}
  </svg>`}var ht={pitch:fe([Le,$e,Me],18),wash:Array.from({length:11},(e,t)=>`<span style="--tilt:${t*360/11}deg">${xe}</span>`).join(""),nerts:fe([Me,U("two","hearts"),Le],12),bridge:fe([pt,ut,dt,$e],16),crib:ft(),tiles:[..."CAT"].map((e,t)=>`<span><i>${e}</i><sub>${t?1:3}</sub></span>`).join("")};document.body.insertAdjacentHTML("afterbegin",_e);for(let e of document.querySelectorAll("[data-art]"))e.setAttribute("aria-hidden","true"),e.innerHTML=ht[e.dataset.art];var je="fch_personal_prefs_v1",he={display_name:"",index_size:"large",handedness:"right",high_contrast:!1,appearance:"system",video_layout:"around_table",auto_join_audio:!0,auto_join_camera:!0,prefer_low_bandwidth:!1},Se=[["standard","Standard"],["large","Large"],["extra_large","Extra Large"]],Ee=[["right","Right"],["left","Left"]],Te=[["system","Match device"],["dark","Dark parlor"],["light","Light card room"]],Ae=[["around_table","Around the table"],["top_strip","Across the top"],["side_dock","Along the side"],["floating_tiles","Floating"],["audio_only","Audio only"],["external_call","On another call"]];function He(e){let t={...he};for(let[s,a]of Object.entries(he))typeof a=="boolean"&&typeof e?.[s]=="boolean"&&(t[s]=e[s]);for(let[s,a]of Object.entries({index_size:Se,handedness:Ee,appearance:Te,video_layout:Ae}))a.some(([r])=>r===e?.[s])&&(t[s]=e[s]);return typeof e?.display_name=="string"&&(t.display_name=e.display_name.trim().slice(0,32)),t}function ge(){let e;try{e=JSON.parse(localStorage.getItem(je))}catch{}return He({...e,...window.__FCH_NATIVE_PREFS__})}var Ne=globalThis.matchMedia?.("(prefers-color-scheme: dark)");function Be(e){let t=e==="system"?Ne?.matches?"dark":"light":e;document.documentElement.dataset.theme=t,document.querySelector("meta[name=theme-color]")?.setAttribute("content",t==="dark"?"#0b251e":"#f1ede4")}Ne?.addEventListener("change",()=>{document.documentElement.dataset.appearance==="system"&&Be("system")});function me(e){let t=document.documentElement.dataset;t.handedness=e.handedness,t.indexSize=e.index_size,t.contrast=String(e.high_contrast),t.appearance=e.appearance,Be(e.appearance)}function gt(e){let t=He(e);try{localStorage.setItem(je,JSON.stringify(t))}catch{}return window.__FCH_NATIVE_PREFS__&&(window.__FCH_NATIVE_PREFS__=t),window.fchNative?.savePersonalPrefs?.(t),me(t),t}function c(e,t,s){let a=document.createElement(e);return t&&(a.className=t),s!=null&&(a.textContent=s),a}function Y(e,t,s="Done"){let a=c("dialog","sheet");a.id=e,a.setAttribute("aria-labelledby",e+"-title");let r=c("div","sheet-head"),n=c("h2","",t);n.id=e+"-title";let o=c("button","plain",s);n.tabIndex=-1,n.autofocus=!0,o.onclick=()=>a.close();let d=c("div","sheet-body");return r.append(n,o),a.append(r,d),document.body.append(a),a.addEventListener("close",()=>a.remove(),{once:!0}),{dialog:a,head:r,heading:n,done:o,body:d}}function Ke({title:e,message:t,action:s,danger:a=!1}){return new Promise(r=>{let{dialog:n,done:o,body:d}=Y("confirm-choice",e,"Cancel"),p=c("button","btn primary"+(a?" destructive":""),s);p.onclick=()=>n.close("yes"),d.append(c("p","",t),p),n.addEventListener("close",()=>r(n.returnValue==="yes"),{once:!0}),n.showModal(),o.focus()})}function F(e,t,s,a,r){let n=c("div","sheet-row choice-row"),o=c("div","choices");o.setAttribute("role","radiogroup"),o.setAttribute("aria-label",t);for(let[d,p]of s){let f=c("label"),u=c("input");u.type="radio",u.name=e,u.value=d,u.checked=a===d,u.onchange=()=>r(e,d),f.append(u,c("span","",p)),o.append(f)}return n.append(c("span","",t),o),n}function ae(e,t,s,a){let r=c("label","sheet-row"),n=c("input","switch");return n.type="checkbox",n.name=e,n.checked=s,n.onchange=()=>a(e,n.checked),r.append(c("span","",t),n),r}function Ce(e,t,s,a,r){let n=c("label","sheet-row"),o=c("select");o.name=e;for(let[d,p]of s)o.add(new Option(p,d,!1,a===d));return o.onchange=()=>r(e,o.value),n.append(c("span","",t),o),n}function mt(e){let t=e==="tiles",s=c("div",t?"deck-preview tile-preview":"deck-preview");if(s.setAttribute("aria-hidden","true"),t)for(let[a,r]of[["Q",10],["U",1],["I",1],["Z",10]]){let n=c("span","tile-piece",a);n.append(c("span","pts",r)),s.append(n)}else for(let[a,r]of[["ace","spades"],["king","hearts"],["queen","clubs"],["jack","diamonds"],["ten","spades"]])s.append(ye({rank:a,suit:r}));return s}function Pe({prefs:e=ge(),kind:t,onChange:s,solo:a=!1}={}){let{dialog:r,body:n}=Y("prefs-dialog","Settings");function o(p,f){e=gt(p?{...e,[p]:f}:he),s?.(e)}function d(){let p=c("label","sheet-row"),f=c("input");f.type="text",f.name="display_name",f.maxLength=32,f.value=e.display_name,f.autocomplete="given-name",f.onchange=()=>{o("display_name",f.value),f.value=e.display_name},p.append(c("span","","Your name"),f);let u=c("button","plain danger","Reset settings");u.onclick=async()=>{await Ke({title:"Reset settings?",action:"Reset settings",danger:!0,message:"Clear your saved name and restore card, appearance, and video settings on this device?"})&&(o(),d(),n.scrollTop=0,r.querySelector(".sheet-head button").focus())},n.replaceChildren(mt(t),F("index_size","Card & tile size",Se,e.index_size,o),F("high_contrast","Suit colors",[[!1,"Classic"],[!0,"4-Color"]],e.high_contrast,o),F("handedness","Playing hand",Ee,e.handedness,o),Ce("appearance","Appearance",Te,e.appearance,o)),a?n.append(p):n.append(c("h3","","Your seat & video"),p,Ce("video_layout","Video layout",Ae,e.video_layout,o),ae("auto_join_audio","Join with microphone",e.auto_join_audio,o),ae("auto_join_camera","Join with camera",e.auto_join_camera,o),ae("prefer_low_bandwidth","Use less data for video",e.prefer_low_bandwidth,o)),n.append(u)}return d(),r.showModal(),r}var J={thirteen:{total:"13",target:52,title:"Both threes score 3.",math:[7,3,3],bid:8},ten:{total:"10",target:52,title:"Only the trump three scores 3.",math:[7,3],bid:6},three:{total:"4",target:11,title:"Four ways to score 1.",math:[1,1,1,1],bid:2}};function Ze(e,t){let s=t==="three";Object.assign(e,{points_mode:t,award_game_point:s,trump_only:!s,deal_cards:s?6:9,keep_cards:6,min_bid:s?2:5,max_bid:Number(J[t].total),allow_moon:!s,allow_call_joker:!1,enable_cut_ritual:!1})}var vt={pitch:{points_mode:"thirteen",target_score:52,call_partner:!0,trump_only:!0,first_joker_high:!0,allow_call_joker:!1,low_to_captor:!1,must_bid_to_win:!0,auto_discard:!0,enable_cut_ritual:!1},tiles:{auto_challenge_all_words:!0,free_challenges:!0,extra_high_value_tiles:0,manual_count_aloud:!1},cribbage:{target_score:121,scoring_mode:"verified_auto",enable_skunk_tracking:!0},bridge:{scoring_mode:"chicago",allow_undo_agreement:!1},rolling_green:{deck_count:4,hand_size:7,include_jokers:!0},nerts:{nerts_pile_size:13,target_score:100,flip_count:3}};function se(e,t,s){let a={...vt[e]};for(let[r,n]of Object.entries(t||{}))n!=null&&(a[r]=n);if(e==="pitch"){s!=null&&(a.call_partner=s===5);let r=Object.hasOwn(J,a.points_mode)?a.points_mode:"thirteen";(!Number.isInteger(t?.target_score)||t.target_score<1||t.target_score>999)&&(a.target_score=J[r].target),Ze(a,r)}return a}function ie(e){return J[e.points_mode].total+"-point"}function Je(e,t,s){let a=se(e,t),r=(...n)=>n.filter(Boolean).join(" \xB7 ");switch(e){case"pitch":return r(ie(a)+" to "+a.target_score,a.low_to_captor?"Trick winner takes low":a.points_mode==="three"?"Low takes itself":"Two takes itself",a.points_mode!=="three"&&(a.first_joker_high?"Equal jokers":"High & low jokers"),a.must_bid_to_win?"Bid to win":"First to "+a.target_score);case"tiles":{let n=["q","z","x"].map(o=>[o,a.extra_high_value_tiles+(a["extra_"+o]||0)]);return r(a.auto_challenge_all_words?"Check every word":a.free_challenges?"Free challenges":"Miss a challenge, lose a turn",n.filter(([,o])=>o).map(([o,d])=>"+"+d+" "+o.toUpperCase()).join(", "),a.manual_count_aloud?"Count aloud":"Automatic scoring")}case"cribbage":return r(a.target_score+" holes",a.scoring_mode==="count_aloud"?"Count aloud with Muggins":"Automatic count",a.enable_skunk_tracking&&"Skunks");case"bridge":return r(a.scoring_mode==="rubber"?"Rubber":"Chicago",a.deals_per_match&&a.deals_per_match+" deals",a.allow_undo_agreement?"Table-agreed takebacks":"No takebacks");case"rolling_green":return r(a.deck_count+" decks "+(a.include_jokers?"with jokers":"without jokers"),a.hand_size+" cards each");case"nerts":return r(a.nerts_pile_size+"-card pile","Flip "+a.flip_count,"Play to "+a.target_score);default:return""}}function Re(e,t,s){let a=c("div","vignette");return a.setAttribute("role","img"),a.setAttribute("aria-label",e),a.innerHTML=`<svg viewBox="0 0 340 ${t}" aria-hidden="true" fill="none" stroke-linejoin="round" stroke-linecap="round">${s}</svg>`,a}function T(e,t,s,a,r=0){return`<g transform="translate(${s} ${a}) rotate(${r})">
    <rect x="-21" y="-19" rx="5" width="42" height="42" fill="#9e6336"/>
    <rect x="-21" y="-22" rx="5" width="42" height="42" fill="#f3d29d" stroke="#c58c54"/>
    <path fill="none" d="M-19 8v-24q0-4 4-4h30" stroke="#fff2cd" stroke-width="1.6"/>
    <text x="-14" y="6" fill="#342417" font-size="27" font-weight="600">${e}</text>
    <text x="18" y="16" text-anchor="end" fill="#342417" font-size="13" font-weight="650">${t}</text>
  </g>`}function bt(e){return Re(e?e+" extra sets of Q, Z and X joining the bag":"Q, Z and X resting outside the bag",135,`
    <g class="raised-art">
      <path d="M228 53c-11-10-17-28-9-30q17 5 32 1t34 1q17-3 24 2l-15 28q53 74-31 71-88 7-35-73Z" fill="#35836e" stroke="#195442" stroke-width="1.4"/>
      <path d="M233 57q-24 55 9 66-44-7-9-66m49-1q3 47-13 68 59 1 13-68" fill="#1e6553"/>
      <path d="M220 25q39-15 87 2-45 13-87-2" fill="#103d32"/>
      <path d="M230 49q29 10 65 1m-61 5q30 9 61 0q26 0 25 24m-30-25q16 1 18 33" stroke="#e0c596" stroke-width="3"/>
      ${e>1?`
        <g transform="translate(15 4) scale(.94)">
          ${T("Q",10,40,50,-8)}${T("Z",10,96,39,4)}${T("X",8,151,30,11)}
          ${T("Q",10,58,108,6)}${T("Z",10,114,96,-6)}${T("X",8,169,86,10)}
        </g>`:e?`
        ${T("Q",10,82,72,-12)}${T("Z",10,140,52,6)}${T("X",8,202,36,14)}`:`
        ${T("Q",10,46,86,-6)}${T("Z",10,100,84,5)}${T("X",8,154,86,-4)}`}
    </g>`)}function kt(){return Re("Z, I and P on a triple word score beside a shared paper sheet where 76 is crossed out and 118 is written beneath it.",132,`
    <g class="raised-art">
      <rect x="53" y="15" width="48" height="70" rx="4" fill="#973944"/>
      <text x="77" y="32" text-anchor="middle" fill="white" font-size="14" font-weight="700">3W</text>
      ${T("Z",10,29,60)}${T("I",1,77,60)}${T("P",3,125,60)}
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
    </g>`)}function yt(e,t,s,a,r,n){let o=c("div","sheet-row"),d=c("div","stepper"),p=c("input");p.type="number",p.inputMode="numeric",p.min=a,p.max=r,p.value=s,p.required=!0,p.name=e,p.setAttribute("aria-label",t);let f=c("button","","\u2212"),u=c("button","","+");function _(){f.disabled=p.valueAsNumber<=a,u.disabled=p.valueAsNumber>=r,p.validity.valid&&n(e,p.valueAsNumber)}return f.setAttribute("aria-label","Decrease "+t.toLowerCase()),u.setAttribute("aria-label","Increase "+t.toLowerCase()),f.onclick=()=>{p.stepDown(),_()},u.onclick=()=>{p.stepUp(),_()},p.oninput=_,f.disabled=s<=a,u.disabled=s>=r,d.append(f,p,u),o.append(c("span","",t),d),o}function wt({body:e,head:t,done:s,cancel:a,rules:r,readOnly:n,solo:o,seats:d,onChange:p}){t.insertAdjacentHTML("afterbegin",`<svg class="fan" viewBox="0 0 134 126" aria-hidden="true">
          <use href="#pr-back" transform="translate(2 31) rotate(-24 35 40) scale(.64)"/>
          <use href="#pr-face-JD" transform="translate(32 8) rotate(-6 32 43) scale(.66)"/>
          <use href="#pr-face-AS" transform="translate(57 15) rotate(15 36 45) scale(.69)"/>
        </svg>`);let f=c("div","pitch-settings"),u=l=>f.querySelector(l),_=l=>[...f.querySelectorAll(l)],M={...r},V=d,E=M.target_score!==J[M.points_mode].target;f.innerHTML=String.raw`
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
    </details>`;let k=u("#pr-points"),x=()=>({mode:J[r.points_mode].total,score:r.target_score,two:r.low_to_captor?"trick":"self",rank:r.first_joker_high?"equal":"high",win:r.must_bid_to_win?"bid":"first"});function m(){let l={H:"heart",D:"diamond",S:"spade",C:"club"},i={A:[[50,70,55]],2:[[50,31,42],[50,109,42]],3:[[50,28,36],[50,70,36],[50,112,36]],10:[...[21,54,86,119].flatMap(v=>[[36.8,v,20],[63.2,v,20]]),[50,37,21],[50,103,21]]},h='<rect x=".8" y=".8" width="98.4" height="138.4" rx="7.4" fill="var(--paper-stock,#fffdf6)" stroke="var(--edge-stock,#cec9b8)" stroke-width="1.6"/>',g=v=>'<g transform="rotate(180 50 70)">'+v+"</g>";function A(v){if(v==="joker"||v==="low")return'<use href="#pr-motley"'+(v==="low"?' filter="url(#pr-mono)"':"")+"/>";let j=v.startsWith("pip-"),L=v.slice(j?4:0,-1),P=v.at(-1),Q="HD".includes(P)?"var(--pr-card-ink,#c12e3e)":"#172e28";function H(W,q,I){return'<use fill="'+Q+'" x="'+(W-I/2)+'" y="'+(q-I/2)+'" width="'+I+'" height="'+I+'" href="#pr-'+l[P]+'"/>'}function D(W,q,I,Ie){return'<text x="'+W+'" y="'+q+'" font-size="'+I+'" fill="'+Q+'" font-family="Arial,sans-serif" font-weight="bold" text-anchor="middle" textLength="'+Ie+'" lengthAdjust="spacingAndGlyphs">'+L+"</text>"}if(j)return D(50,62,68,L==="10"?78:52)+H(50,102,52);let S=L==="10"?D(15.25,25,28,26)+H(14,37.5,20):D(13.5,26.5,31,19)+H(13.5,39,21);if(L==="J"){let q=(P==="H"?'<use href="#pr-knave-head" transform="translate(90 0) scale(-1 1)"/>':'<use href="#pr-knave-head" style="--cap:#285678"/>')+H(78,26,P==="H"?30:34)+'<use href="#pr-doublet"/>';return S+g(S)+'<use href="#pr-court-frame"/>'+q+g(q)+'<use href="#pr-clasp"/>'}return S+g(S)+i[L].map(([W,q,I])=>q>70?g(H(100-W,140-q,I)):H(W,q,I)).join("")}let y=new Set(_("[data-card]").map(v=>v.dataset.card).concat(["low"]));u("#pr-faces").innerHTML=[...y].map(v=>'<g id="pr-face-'+v+'">'+h+A(v)+"</g>").join("")}m();for(let{total:l,math:i}of Object.values(J)){let h=document.createElement("div");h.dataset.deal=l,h.className="pane",h.innerHTML=i.join("<i>+</i>")+"<i>=</i><b>"+l+" points</b>",u(".equation").append(h)}let w=l=>/^[1-9][0-9]{0,2}$/.test(l),C=l=>l.trim().replace(/^0+(?=[0-9])/,"");function $(l){return l==="4"?{title:"Low trump",self:"Low takes itself",trick:"Trick winner takes low"}:{title:"Two of trump",self:"Two takes itself",trick:"Trick winner takes 2"}}function b(l,i){let h=u(l);h.textContent!==String(i)&&(h.textContent=i)}function N(l,i){l.inert=!i}function z({mode:l,score:i,win:h}){let g=d===4||d===6,[A,y]=g?["We","They"]:["Pat","May"],v=J[r.points_mode].bid,j=i<=v,L=Math.max(0,i-v-2),P=j?"Set":L+v,Q=Number(l)-(j?0:v),H=Math.max(0,i-Math.ceil(Q/2)),D=H+Q,S=y+(g?" win":" wins")+"!";b(".winning .choice:nth-child(2) span","First to "+i),b("#pr-bidder",A),b("#pr-defender",y),b("#pr-bid-label","Bid "+v),b("#pr-bs",L),b("#pr-be",P),b("#pr-ds",H),b("#pr-de",D),b("#pr-play-on","past "+i+" \xB7 play on \u2193"),b("#pr-won","\u2713 "+S),b("#pr-bid-story",y+(g?" pass ":" passes ")+i+" on defense. To win, "+(g?"they still have to make their":"she still has to make her")+" own bid and finish with at least "+i+"."),b("#pr-first-title","First to "+i+" wins."),b("#pr-first-story",y+(g?" reach ":" reaches ")+D+" on defense. That\u2019s enough to win, even though "+(g?"we":"Pat")+" won the bid.");let W=j?g?" and are set":" and is set":", "+L+" to "+P;u(".scorebook").setAttribute("aria-label",A+(g?" bid ":" bids ")+v+W+". "+y+" on defense, "+H+" to "+D+". "+(h==="bid"?"Play on.":S))}function B(l){let{mode:i,rank:h,two:g,win:A}=l,y=i==="4",v=h==="high",j=i==="13",L=J[r.points_mode];Object.assign(f.dataset,{mode:i,rank:h,two:g,win:A}),b("#pr-counter",L.title),b("#pr-size",y?"52 cards":"54 cards"),b("#pr-suits",y?"All four suits":"Trump only");for(let S of _("[data-deal]"))N(S,i===S.dataset.deal);b(".off3 .val",j?"+3":"0"),N(u(".classic"),y),N(u(".lineup"),!y);let P=v?"high joker, low joker":"two equal jokers";u(".lineup").setAttribute("aria-label",(j?"Nine":"Eight")+" scoring cards. Ace of hearts, jack of hearts, off-jack of diamonds, "+P+", ten of hearts, one point each. Three of hearts, three points. Three of diamonds, "+(j?"three points.":"not trump, zero.")+" Two of hearts, one point.");for(let S of _(".second"))S.querySelector("use").setAttribute("href",v?"#pr-face-low":"#pr-face-joker");let Q=$(i);b("#pr-two-title",Q.title),b(".low .choice:first-child span",Q.self);let H=y?"the two of hearts, the lowest trump dealt":"the two of hearts";u(".trick").setAttribute("aria-label","May plays "+H+". Pat wins with the ace. "+(g==="self"?"May keeps":"Pat takes")+" the low point."),N(u(".joker-controls .options-grid"),!y);for(let S of _("input[name=first_joker_high]"))S.disabled=y;N(u(".no-jokers"),y),N(u(".jack-row"),!y),N(u(".pack"),y),u(".jack-row").setAttribute("aria-label","Off-jack of diamonds, "+P+", ten of hearts in descending order.");let D=[y?"low-"+g:g,y?"none":h,A];for(let S of _("[data-when]"))N(S,D.includes(S.dataset.when));z(l)}function K(){let l=C(k.value),i=w(l);k.classList.toggle("long",k.value.length>3),k.style.setProperty("--digits",Math.max(1,Math.min(4,k.value.length))),b(".target span",l==="1"?"point":"points"),b("#pr-message",i?"":"Enter 1 to 999."),k.setAttribute("aria-invalid",String(!i)),k.setCustomValidity(i?"":"Enter 1 to 999."),B(x()),p(d)}function Z(){Object.assign(r,M),o&&(d=V),E=M.target_score!==J[M.points_mode].target,k.value=String(M.target_score);for(let l of e.querySelectorAll("input[type=radio]"))l.checked=l.value===String(l.name==="seats"?d:r[l.name]);K()}if(e.prepend(f),Z(),n){for(let l of _("input[type=radio]"))l.parentElement.hidden=!l.checked,l.remove();f.classList.add("read-only"),k.replaceWith(c("strong","",String(r.target_score)));for(let l of _(".options-grid"))l.removeAttribute("role");u(".play h2").textContent="Play to"}else k.onfocus=()=>k.select(),k.oninput=()=>{let l=C(k.value);w(l)&&(r.target_score=Number(l),E=!0),K()},k.onblur=()=>{k.value=C(k.value)||String(r.target_score),K()},k.onkeydown=l=>{l.key==="Enter"&&!l.isComposing&&(l.preventDefault(),s.click())},f.onchange=l=>{let{type:i,name:h,value:g}=l.target;i==="radio"&&(h==="points_mode"?(Ze(r,g),!E&&w(k.value)&&(r.target_score=J[g].target,k.value=String(r.target_score))):r[h]=g==="true",K())},o&&e.prepend(F("seats","Players",[[4,"4-handed"],[5,"5-handed"]],d,(l,i)=>{d=i,r.call_partner=i===5,K()}));let G=e.closest("dialog");function R(l){if(l.key!=="Escape"||l.isComposing||l.defaultPrevented||!G.open||!G.contains(l.target)&&l.target!==document.body)return;let i=u("details");l.repeat||s.disabled?l.preventDefault():a.hidden?i.open&&(l.preventDefault(),i.open=!1,u("summary").focus()):(l.preventDefault(),Z())}return document.addEventListener("keydown",R),G.addEventListener("close",()=>document.removeEventListener("keydown",R),{once:!0}),l=>{d=l,B(x())}}function Qe({kind:e,name:t,rules:s,seatCount:a,solo:r=!1,readOnly:n=!1,saveLabel:o,onSave:d}){let{dialog:p,head:f,heading:u,done:_,body:M}=Y("rules-dialog","House Rules"),V=c("small","muted");u.append(V);let E=c("button","plain","Cancel");E.onclick=()=>p.close();let k=c("div","sheet-actions");k.append(E,_),f.append(k);let x=c("p","status-note");x.setAttribute("role","alert");let m=se(e,s);e==="pitch"&&!n&&!r&&(m.call_partner=!0);let w={...m},C=a,$=c("div"),b=c("details","variations"),N=c("summary","","House variations"),z=c("div");b.append(N,z),M.append($,b,x),M.addEventListener("input",K);let B=JSON.stringify(m);function K(){V.textContent=[e==="pitch"?ie(w)+" "+t:t,C>1?C+"\xA0players":null].filter(Boolean).join(" \xB7 ");let i=!n&&(B!==JSON.stringify(w)||r&&C!==a||M.querySelector("input:invalid"));E.hidden=!i,_.className=i?"btn primary":"plain",_.textContent=i?o||(r?e==="tiles"?"Start again":"Deal again":"Save"):"Done"}_.onclick=async()=>{let i=M.querySelector("input:invalid");if(i)return i.reportValidity();if(E.hidden)return p.close();_.disabled=!0,x.textContent="";try{await d({...w},C)!==!1&&p.close()}catch(h){x.textContent=h.message,x.scrollIntoView({block:"nearest"})}finally{_.disabled=!1}};function Z(i,h){if(w[i]=h,["auto_challenge_all_words","scoring_mode","extra_high_value_tiles","manual_count_aloud"].includes(i)){let g=M.scrollTop;R(),(M.querySelector(`[name="${i}"][value="${h}"]`)||M.querySelector(`[name="${i}"]`))?.focus({preventScroll:!0}),M.scrollTop=g}K()}function G(i,h,g,A,y,v){let j=w[h],L=c("div","rule");if(n){let P=c("div","sheet-row"),Q=A?.find?.(([H])=>H===j)?.[1]??(typeof j=="boolean"?j?"Yes":"No":j);P.append(c("span","",g),c("strong","",Q)),L.append(P)}else Array.isArray(A)?L.append(F(h,g,A,j,Z)):A?L.append(yt(h,g,j,A.min,A.max,Z)):L.append(ae(h,g,j,Z));v&&L.append(v),y&&L.append(c("p","rule-note",y)),i.append(L)}function R(){$.replaceChildren(),z.replaceChildren();let i=(...g)=>G($,...g),h=(...g)=>G(z,...g);switch(e){case"tiles":i("auto_challenge_all_words","Look up words",[[!0,"Every play"],[!1,"On challenge"]]),w.auto_challenge_all_words||i("free_challenges","Failed challenge",[[!0,"No penalty"],[!1,"Lose a turn"]]),h("extra_high_value_tiles","Extra Q, Z & X tiles in the bag",[[0,"None"],[1,"1 of each"],[2,"2 of each"],...w.extra_high_value_tiles>2?[[w.extra_high_value_tiles,w.extra_high_value_tiles+" of each"]]:[]],w.extra_high_value_tiles>0?null:"Standard 100-tile bag (one Q, one Z and one X).",w.extra_high_value_tiles>0?bt(w.extra_high_value_tiles):null),h("manual_count_aloud","Score sheet",[[!1,"Automatic"],[!0,"Write by hand"]],w.manual_count_aloud?"Count the tiles out loud and write or correct any running total on the shared sheet. Leftover tiles are tallied at the end.":"The table totals each play and writes the running score on the sheet.",w.manual_count_aloud?kt():null);break;case"cribbage":i("target_score","Board",[[121,"121 holes"],[61,"61 holes"]]),i("scoring_mode","Show",[["verified_auto","Automatic"],["count_aloud","Count aloud"]],w.scoring_mode==="count_aloud"?"Muggins applies. Miss two points in your count and an opponent can claim those two.":null),h("enable_skunk_tracking","Track skunks and double skunks");break;case"bridge":i("scoring_mode","Scoring",[["chicago","Chicago"],["rubber","Rubber"]]),r||h("allow_undo_agreement","Table-agreed takebacks",null,"All four players must agree to take back the last bid or card.");break;case"rolling_green":i("deck_count","Decks in the circle",{min:4,max:8}),i("hand_size","Cards per hand",{min:1,max:13}),h("include_jokers","Include jokers in each deck");break;case"nerts":i("target_score","Play to",{min:1,max:999}),i("nerts_pile_size","Nerts pile",{min:1,max:47}),h("flip_count","Turn over",{min:1,max:3});break}b.hidden=!z.childElementCount,K()}let l;return e==="pitch"?(p.classList.add("pitch-rules"),$.remove(),b.remove(),l=wt({body:M,head:f,done:_,cancel:E,rules:w,readOnly:n,solo:r,seats:C,onChange(i){C=i,K()}})):R(),p.updateSeatCount=i=>{i===C||r||(C=i,l?.(i),K())},p.showModal(),p}var le={pitch:{name:"Pitch",seats:["You","Grandpa","May","Frank","Jo"]},rolling_green:{name:"Rolling Green Shuffle",seats:["You","Grandpa","May","Frank"]},nerts:{name:"Nerts",seats:["You","May","Frank","Jo"]},cribbage:{name:"Cribbage",seats:["You","Grandpa"]},bridge:{name:"Bridge",seats:["North","East","You","West"]},tiles:{name:"Tiles",seats:["You","Grandpa"]}};var qe=e=>"fch_solo_setup_v1_"+e;function ve(e,t={}){let s=e==="pitch"&&t?.seatCount===4?4:le[e].seats.length,a={};for(let[r,n]of Object.entries(se(e))){let o=t?.rules?.[r];typeof o==typeof n&&(a[r]=o)}return e==="bridge"&&(a.allow_undo_agreement=!1),{rules:se(e,a,s),seatCount:s}}function ce(e){try{return ve(e,JSON.parse(localStorage.getItem(qe(e))))}catch{return ve(e)}}function Oe(e,t){try{localStorage.setItem(qe(e),JSON.stringify(ve(e,t)))}catch{}}var de=document.getElementById("solo-style"),ze=document.getElementById("my-deck"),De=document.getElementById("house-rules"),_t=[...document.querySelectorAll('#solo a[href*="?game="]')];function xt(e,{rules:t,seatCount:s}){switch(e){case"pitch":return`${s} players \xB7 ${ie(t)} to ${t.target_score}`;case"nerts":return`${t.nerts_pile_size}-card pile \xB7 To ${t.target_score}`;case"rolling_green":return`${t.deck_count} decks \xB7 ${t.hand_size} cards each`;case"cribbage":return`${t.target_score} holes \xB7 ${t.scoring_mode==="count_aloud"?"Count aloud":"Automatic"}`;case"tiles":return t.extra_high_value_tiles?`+${t.extra_high_value_tiles} each of Q, Z & X`:"Two-player crossword";case"bridge":return t.scoring_mode==="rubber"?"Rubber \xB7 4 players":"Chicago \xB7 4 players"}}function We(){for(let e of _t){let t=new URL(e.href).searchParams.get("game");e.querySelector("small").textContent=xt(t,ce(t))}}function $t(){let{dialog:e,body:t}=Y("solo-rules","House Rules");for(let[s,a]of Object.entries(le)){let r=c("button","sheet-link"),n=c("span","",a.name),o=c("span","muted"),d=()=>{let{rules:p,seatCount:f}=ce(s),u=s==="pitch"?`${f}-handed \xB7 `:"";o.textContent=u+Je(s,p,f)};d(),n.append(o),r.append(n),r.onclick=()=>Qe({kind:s,name:a.name,...ce(s),solo:!0,saveLabel:"Save",onSave(p,f){Oe(s,{rules:p,seatCount:f}),d(),We()}}),t.append(r)}e.showModal()}async function be(e){if(de&&(de.disabled=location.hash!=="#solo",de.disabled)){for(let s of document.querySelectorAll("dialog.sheet[open]"))s.close();return}let t=await window.fchNativeReady;e?.persisted&&await t?.getPersonalPrefs(),me(ge()),We(),ze.disabled=De.disabled=!1}ze.onclick=()=>Pe({solo:!!de});De.onclick=$t;window.addEventListener("pageshow",be);window.addEventListener("hashchange",be);be();export{Ke as confirmChoice};
