// The same parlor is visible from the road, the doorstep and the guest's chair.
// Every illustration has local IDs so a postcard and its thumbnail can coexist.
const cream = '#fff2cf', ink = '#092f35', gold = '#ffc457', red = '#e84431'
const repeat = (n, draw) => Array.from({length:n}, (_,i) => draw(i)).join('')
const use = (id, transform='', attr='') => `<use xlink:href="#${id}" transform="${transform}" ${attr}/>`
const at = (x,y,s=1) => `translate(${x} ${y}) scale(${s})`
const path = (d, fill, props='') => `<path d="${d}" fill="${fill}" ${props}/>`
const line = (d,c,w) => path(d,'none',`stroke="${c}" stroke-width="${w}"`)
const dot = (x,y,r,f) => `<circle cx="${x}" cy="${y}" r="${r}" fill="${f}"/>`
const box = (x,y,w,h,f,r=0) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${f}"/>`
const oval = (x,y,w,h,f) => `<ellipse cx="${x}" cy="${y}" rx="${w}" ry="${h}" fill="${f}"/>`
const group = (t,s,attr='') => `<g transform="${t}" ${attr}>${s}</g>`
function rng(seed) {
  return () => (seed = Math.imul(1664525, seed) + 1013904223 >>> 0) / 4294967296
}
function scoped(picture, key) {
  return picture.replace(/(id="|href="#|url\(#)([A-Za-z][\w-]*)/g, '$1'+key+'-$2')
}
function frame(key,vb,inside) {
  return scoped(`<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="${vb}" stroke-linecap="round" stroke-linejoin="round">${inside}</svg>`,key)
}
const suit = {
  heart: 'M0 13C-3 8-14 2-14-5C-14-14-4-16 0-8C4-16 14-14 14-5C14 2 3 8 0 13Z',
  spade: 'M0-15C-5-8-14-4-14 3C-14 11-5 12-1 6Q-1 11-6 15H6Q1 11 1 6C5 12 14 11 14 3C14-4 5-8 0-15Z',
  club: 'M-4-3C-14-18 14-18 4-3C18-9 16 15 3 8L1 6Q1 12 6 15H-6Q-1 12-1 6L-3 8C-16 15-18-9-4-3Z',
  diamond: 'M0-16L11 0 0 16-11 0Z'
}
const pip = (s,x,y,size,color) => group(at(x,y,size),path(suit[s],color))
const star = (x,y,s,c) => group(at(x,y,s),path('M0-11Q1-1 8 0Q1 1 0 11Q-1 1-8 0Q-1-1 0-11',c))

// Cut the second line as sign painter's wood type. Side bearings stay fixed when
// adding a word space. The brush lettering above it is the house's own.
const type = {
  C:[56,'M54 33H41C40 20 37 14 31 14C23 14 21 23 21 42S23 70 31 70Q41 70 42 51H56C56 72 47 85 29 85C8 85 0 70 0 43S8-1 28-1Q38-1 43 5L45 0H54Z'],
  A:[65,'M0 84V72L6 71L22 0H45L60 71L65 72V84H34V72L40 71L38 59H22L20 71L27 72V84ZM24 47H36L30 16Z'],
  R:[63,'M1 84V72L7 71V13L1 12V0H32C50 0 58 6 58 22Q58 37 45 41Q56 43 56 56V68Q56 73 63 72V84H50Q37 84 37 69V56Q37 47 29 48H26V71L32 72V84ZM26 13V35H30Q39 35 39 23T30 13Z'],
  D:[61,'M0 0H29Q60 0 60 42T29 84H0V72L7 71V13L0 12ZM26 14V70H30Q40 70 40 42T30 14Z'],
  H:[64,'M0 0H29V12L25 13V34H39V13L35 12V0H64V12L58 13V71L64 72V84H35V72L39 71V48H25V71L29 72V84H0V72L6 71V13L0 12Z'],
  O:[60,'M30-1C51-1 60 14 60 42S51 85 30 85 0 70 0 42 9-1 30-1ZM30 13Q21 13 21 42T30 71 39 42 30 13Z'],
  U:[63,'M0 0H32V12L26 13V59Q26 70 34 70T42 59V13L36 12V0H63V12L57 13V57Q57 85 32 85T6 57V13L0 12Z'],
  S:[52,'M50 31H38Q35 13 26 13C18 13 16 23 24 29L39 39Q53 48 52 63Q51 86 29 85Q18 85 13 79L11 84H1V52H14Q17 71 26 71C34 71 38 60 28 54L13 44Q0 36 0 22C0 0 23-8 38 5L40 0H50Z'],
  E:[56,'M0 0H54V29H41L39 14H25V34H30L31 27H39V55H31L30 47H25V70H40L42 54H55V84H0V72L6 71V13L0 12Z']
}
function sign(spaced) {
  let x=0
  const letters=Array.from('CARDHOUSE',c=>{
    if (c==='H' && spaced) x+=24
    const [w,d]=type[c], glyph=group(at(x,0),path(d,'inherit'))
    x+=w+5
    return glyph
  }).join('')
  return group(`translate(14 131) scale(${572/(x-5)} 1)`,letters,'fill-rule="evenodd"')
}
function script(mark) {return mark.slice(mark.indexOf('<g '),mark.indexOf('</g>')+4)}
export function lettering(assets, {key='shop', spaced=false, modern=false, light=false}={}) {
  const front=light?'#0c4945':cream, trim=light?'#bc3524':gold
  if(modern){
    let body = assets.mark.slice(assets.mark.indexOf('<g '),assets.mark.indexOf('</svg>'))
    if(!spaced) body = body.replace('translate(61 210)','translate(72 210)')
      .replace(/translate\((233|287|345|399|447)\)/g,(_,x)=>'translate('+(x-23)+')')
    return frame(key,'0 -5 591 270',group('',body,`fill="${front}"`))
  }
  const flash = path('M7 79L104 75L125 79L104 83ZM39 60L98 63L107 68L51 66ZM39 98L98 95L107 90L51 92Z',trim)
  return frame(key,'0 -6 600 259',`
    ${group(at(132,2,.57),script(assets.mark),`fill="${front}"`)}
    ${flash}${group('translate(600 0) scale(-1 1)',flash)}
    ${group('translate(0 5)',sign(spaced),`fill="${light?'#efba6d':'#071e26'}"`)}
    ${group('',sign(spaced),`fill="${front}"`)}
    ${path('M16 245L270 234L279 237L270 240Z M584 245L330 234L321 237L330 240Z',trim)}
    ${pip('heart',300,239,.93,light?red:'#ff7652')}`)
}

function player(raw,key) {
  const defs = raw.split('<defs>')[1].split('</defs>')[0]
  const body = raw.slice(raw.indexOf('<g clip-path'),raw.indexOf('</svg>')).replace('clip-path="url(#portrait)"','')
  const hand = body.slice(body.lastIndexOf('    <g transform="translate('),body.lastIndexOf('</g>'))
  const forearm = path('M90 374Q105 370 125 394L190 467Q178 502 117 502Q31 502 36 437Q48 388 90 374Z',key==='k'?'url(#plaid)':'url(#petals)')
  return scoped(`<g id="person"><defs>${defs}<g id="reach" stroke="#092f35" stroke-width="5.5">${key==='k'?forearm:group('translate(360 0) scale(-1 1)',forearm)}${hand}</g></defs>${body}</g>`,key)
}

function lamp() {
  return `<g id="lamp">
    ${line('M0-350V-60',ink,9)}${line('M-1-350V-60','#f0ab56',2)}
    ${box(-13,-74,26,29,ink,4)}${box(-17,-63,34,6,gold,2)}
    ${path('M-117 3Q-96-47-30-54H30Q96-47 117 3V13H-117Z','#092f35')}
    ${path('M-110 3Q-88-50-5-50C43-50 78-31 86 2Z','#177269')}
    ${path('M-94-4Q-76-37-19-44Q-63-33-68-4Z','#6fc0a5')}
    ${box(-121,0,242,10,'#faa446',5)}${oval(0,11,115,10,'#ffda6f')}
    ${oval(-4,10,94,6,'#fffee1')}${path('M-17 10Q0 48 17 10Z','#fffee1')}
    ${line('M57 15V66',ink,2.9)}${pip('heart',57,68,.58,red)}
  </g>`
}
function parlor(assets) {
  return `<defs>
    ${player(assets.king,'k')}${player(assets.queen,'q')}${lamp()}
    <clipPath id="people"><rect width="960" height="444"/></clipPath>
    <pattern id="paper" patternUnits="userSpaceOnUse" width="56" height="64">
      ${path('M28 14Q28 25 40 32Q28 39 28 50Q28 39 16 32Q28 25 28 14Z','#d77942')}
      ${dot(0,0,4,'#d77942')}${dot(56,0,4,'#d77942')}${dot(0,64,4,'#d77942')}${dot(56,64,4,'#d77942')}
    </pattern>
    <radialGradient id="pool" cx=".5" cy=".2" r=".8"><stop stop-color="#50a885"/><stop offset="1" stop-color="#084441"/></radialGradient>
    <linearGradient id="light" x2="0" y2="1"><stop stop-color="#fff7b9" stop-opacity=".97"/><stop offset="1" stop-color="#ffee98" stop-opacity=".06"/></linearGradient>
    <linearGradient id="wall" x2="0" y2="1"><stop stop-color="#b85134"/><stop offset=".5" stop-color="#ffaa5b"/><stop offset="1" stop-color="#f9bf60"/></linearGradient>
  </defs>`
}
function card(x,y,a,suit,rank) {
  const c = suit==='heart'||suit==='diamond'?red:ink
  const index = path(rank==='A'?'M0 15V12H2L6 0H10L15 12H17V15H9V12H11L10 10H6L5 12H7V15ZM7 8H9L8 4Z':'M0 5L4 0H13V3L9 6C16 6 16 15 7 15Q1 15 0 11L3 10C7 16 15 9 5 9L4 7L8 3H5L3 5Z',c,'fill-rule="evenodd"')+pip(suit,8,22,.37,c)
  return group(`translate(${x} ${y}) scale(1 .63) rotate(${a})`,
    box(-41,-54,82,115,'#063632',6)+box(-41,-60,82,115,cream,6)+
    group(at(-36,-54,.9),index)+group('rotate(180) translate(-36 -49) scale(.9)',index)+
    (rank==='A'?pip(suit,0,-2,1.6,c):[-32,-2,28].map(d=>pip(suit,0,d,.82,c)).join('')))
}
function coffee() {
  return `<g id="cup">
    ${oval(2,8,61,15,'#053132')}${oval(0,3,52,12,'#ee9d58')}${oval(0,0,52,11,cream)}
    ${line('M-24-41C-65-58-52-12-25-17',ink,16)}${line('M-24-41C-65-58-52-12-25-17',cream,9)}
    ${path('M-35-49Q-34 3-13 3H13Q34 3 35-49Z',cream,`stroke="${ink}" stroke-width="4"`)}
    ${path('M-32-49Q-31-8-12 1H7Q-16-4-13-48Z','#d7985c')}
    ${oval(0,-49,36,9,ink)}${oval(0,-49,31,6,cream)}${oval(0,-47,26,4,'#542822')}
    ${pip('heart',10,-23,.62,red)}
    ${line('M-7-70C-31-91 11-93-6-116M9-66Q-1-76 13-91',cream,4)}
  </g>`
}
function sash(light) {
  return box(0,0,330,358,ink)+box(11,11,308,336,light?'#a9dfd5':'#185463')+
    box(11,136,308,184,light?'#ffdd8c':'#508788')+
    dot(237,128,41,cream)+
    path('M11 163Q70 142 166 180Q262 212 319 173V331H11Z',light?'#ee8754':'#286875')+
    path('M11 255L42 175L62 249L100 195L122 233L160 200L204 239L243 212L276 238L301 190L319 241V337H11Z','#114647')+
    line('M165 8V339M7 96H321M8 240H325',ink,9)+
    box(-10,342,350,15,'#6f3926')
}

function inside(light) {
  const chair = `
    ${path('M-160 162L-167-1Q-169-25-127-36Q0-68 127-36Q169-25 167-1L160 162Z','#642e25',`stroke="${ink}" stroke-width="8"`)}
    ${path('M-158 5Q-167-21-119-31Q0-61 119-31Q164-21 158 5Q0-38-158 5Z','#ef9852')}
    ${path('M-131 170V24Q0-15 131 24V170Z','#0b4241')}${repeat(7,i=>line(`M${30*i-90} 4v141`,'#b95632',10))}`
  return `
    ${box(0,0,960,640,'url(#wall)')}${box(0,0,960,640,'url(#paper)')}
    ${box(0,287,960,270,'#783827')}
    ${repeat(21,i=>box(48*i,306,44,125,'#89432c'))}
    ${box(0,284,960,21,ink)}${box(0,284,960,6,'#773429')}
    ${group(at(315,16),sash(light))}
    ${[0,960].map(x=>group(`translate(${x} 0) scale(${x?-1:1} 1)`,`
      ${box(10,20,123,162,'#863928',3)}${box(18,28,107,146,'#e09044')}${box(22,32,99,138,'#074043')}
      ${pip(x?'heart':'club',72,92,2.2,x?'#f76543':'#ffc058')}
      ${path('M275 6H408Q385 116 338 179L381 337H266L288 178Z','#bc4731',`stroke="${ink}" stroke-width="5"`)}
      ${path('M309 9L343 10L315 170ZM368 11H387L345 114Z','#ff8252')}
      ${box(276,169,68,16,gold,4)}
      ${group(at(169,244,.91),chair)}
    `)).join('')}
    ${line('M254 5H706',ink,13)}
    ${path('M367 98L57 496H903L593 98Z','url(#light)')}
    ${use('lamp',at(480,88,.95))}
    ${box(0,408,960,232,ink)}
    ${group('','<use xlink:href="#k-person" transform="translate(19 7) scale(.925)"/><use xlink:href="#q-person" transform="translate(617 4) scale(.935)"/>','clip-path="url(#people)"')}
    ${oval(480,519,599,119,'#813b28')}
    ${oval(480,507,599,123,ink)}
    ${oval(480,503,596,120,'#f4a44d')}
    ${oval(480,491,590,115,'#502a25')}
    ${oval(480,491,568,109,'url(#pool)')}
    ${oval(145,453,86,14,ink)}${oval(817,464,83,13,ink)}
    ${use('k-reach',at(19,7,.925))}${use('q-reach',at(617,4,.935))}
    ${group(at(78,509,.82),coffee())}
    ${use('cup','translate(886 509) scale(-.77 .77)')}
    ${card(449,440,-18,'diamond','A')}${card(512,459,20,'heart','3')}
    ${group('translate(708 518) scale(1 .58) rotate(18)',`
      ${box(-40,-62,80,116,'#0b393b',6)}
      ${repeat(6,i=>box(-38,-61-3*i,76,110,i%2?cream:'#e3b578',5))}
      ${box(-33,-71,66,100,'#cb3927',3)}
      ${line('M-27-64H27V21H-27ZM0-61L23-22L0 18L-23-22Z',cream,2)}
      ${pip('heart',0,-20,.95,cream)}`)}
    ${group('translate(273 540) rotate(-10) skewX(18)',box(-49,-32,111,72,cream,2)+
    line('M-43-5Q-29-7 54-5M-26-26L-27 33M-4-26L-5 34M17-26L18 31M38-25L39 31','#b67539',1.3)+
    // Grandpa, May, Frank and Jo. The last column awaits whoever comes in.
    line('M-33-22C-43-29-47-5-34-11L-33-17L-38-16M-20-11L-18-24L-15-16L-10-24L-10-11M2-11L3-24L12-24M3-18L9-19M24-24L33-25M30-24Q31-4 23-13',ink,2.4)+
    group('rotate(12 74 9)',box(64,-45,7,94,gold)+path('M64 49L67 64L71 49Z',cream)+box(63,-49,9,9,'#f58062')))}
    ${group(at(480,612,1.14),chair)}
  `
}

export function room(assets,{key='room',light=false}={}) {
  return frame(key,'0 0 960 640',parlor(assets)+inside(light))
}

// Outside. A clapboard bungalow with a wide picture window, a heart in the gable,
// a view into the parlor and a path leading to the steps.
function outdoors(light) {
  const night = !light
  const sky = light ? ['#72c1bf','#ffe39c','#ffab62'] : ['#06263c','#27647b','#f69463']
  const pale = light ? '#ffefc1' : '#f5a178'
  const far = light ? '#d48842' : '#34576b'
  const hill = light ? '#6f9d67' : '#1d4a59'
  const leaf = light ? '#1c6355' : '#092f39'
  const dark = light ? '#083e3c' : '#041f2c'
  const rand = rng(117)
  const cloud = (x,y,k,c) => group(at(x,y,k),path('M-14 6Q-11 0 21-1Q40-18 67-12Q76-30 101-25C128-63 185-52 213-18Q252-22 262-4Q295-5 321 8L216 6L267 15H104L171 9Z',c))
  const sparkle = repeat(52,()=>star(Math.floor(rand()*1010),Math.floor(rand()*230),.13+rand()**3*.53,rand()>.6?cream:gold))
  const evergreen = path('M0-134L-16-88L-8-92L-30-52L-13-58L-38-17L-5-23L-4 0H4L5-23L38-17L15-60L28-53L10-92L15-89Z',leaf)
  function oak(x,y,s) {
    const canopy=repeat(25,i=>{
      const a=i/25*6.28
      return dot(Math.round(Math.sin(a)*77),Math.round(Math.cos(a)*74-184),Math.round(26+rand()*27),leaf)
    })+dot(0,-195,92,leaf)
    return group(at(x,y,s),canopy+path('M-21 2L-9-16L-6-90L-75-164L-9-114L-14-145L-61-215L-17-169L-28-235L-4-177L9-267L6-128L28-145L53-214L45-158L100-184L7-105L10-40L17-9L38 0Z',dark))
  }
  const fence = repeat(27,i=>group(at(i*42-25,480-i*.6),path('M0 50V-27L10-36L21-27V50Z',leaf)+line('M2-26L10-33L19-26',hill,3)))
  return `<defs>
      <linearGradient id="air" x2="0" y2="1">${sky.map((c,i)=>`<stop offset="${[0,.54,1][i]}" stop-color="${c}"/>`).join('')}</linearGradient>
    </defs>
    ${box(-1,-1,1042,445,'url(#air)')}
    ${night?sparkle:''}
    ${dot(830,132,69,'#fff0bc')}
    ${night?'':repeat(23,i=>group(`rotate(${i*360/23} 830 132)`,path('M824 53H836L830-63Z','#ffebaf')))}
    ${cloud(-92,185,1.06,pale)}${cloud(202,119,.52,pale)}${cloud(704,215,1.2,pale)}
    ${cloud(779,178,.54,night?'#e27b65':'#ffe2a3')}${cloud(-89,250,1.4,night?'#df7960':'#fff8d5')}
    ${line('M26 218H159M226 220H285M160 228H324M806 245H1035M898 237H987',pale,3)}
    ${box(0,302,1040,146,night?'#eb7b54':'#ef9153')}
    ${path('M0 340Q179 276 372 333T790 343Q880 303 1040 303V494H0Z',far)}
    ${path('M0 371Q98 399 257 352T555 351T1040 354V498H0Z',hill)}
    ${path('M0 386Q238 324 559 422T1040 337V541H0Z',light?'#40947a':'#146060')}
    ${oak(28,450,1.08)}${oak(998,456,.92)}
    ${[99,160,209,287,816,863,901,942].map((x,i)=>group(at(x,459,.88+(i*5%7)/8),evergreen)).join('')}
    ${line('M-15 452L1060 436M-15 493L1060 477',leaf,12)}${fence}
    ${path('M0 475L525 450L1040 470V770H0Z',light?'#428567':'#145457')}
    ${path('M0 512Q237 486 671 524L1010 495L618 556L129 583L258 557L0 566Z',leaf)}
    ${path('M0 614Q114 557 297 583L52 641L0 635ZM508 572Q819 519 1040 563V672L661 602L786 597Z',light?'#32715c':'#093840')}
    ${path('M256 612Q386 578 641 589L451 608L661 629L253 666L338 616Z',light?'#9fad5f':'#407565')}
  `
}

function home(light,closed) {
  const panel=light?'#ffe2a6':'#599788',  shade=light?'#dc8a57':'#31716e'
  const trim=light?'#fff6d7':'#b3c6a0', deep=light?'#113e3e':'#092939'
  const plank='#893f29'
  const roundFrame = ring=>dot(517,217,ring,deep)
  const post= `
    ${path('M-12 0H12L21 141H-20Z',trim)}
    ${path('M5 0H12L21 141H6Z',shade)}
    ${box(-22,-4,44,13,deep)}${box(-17,8,34,9,panel)}
    ${box(-29,134,58,9,trim)}${box(-25,143,50,64,plank)}
    ${repeat(5,i=>line(`M-25 ${152+11*i}h50m-22 0v10`,deep,2))}
  `
  const pot = (x,y,k) => group(at(x,y,k),`
    ${path('M-32 0L-22 49L23 49L32 0Z','#b94328')}
    ${path('M0 1L-41-41L-13-30L-6-68L3-35Q34-66 36-48L24-19L47-26L22 7Z',deep)}
    ${[[-26,-30],[-9,-43],[18,-27],[30,-33],[0,-19]].map(([a,b],i)=>dot(a,b,i%2?12:9,i%2?red:'#ff8156')+dot(a-2,b-1,3,cream)).join('')}
    ${box(-36,0,72,10,'#ee8853',3)}
    ${pip('heart',0,25,.63,'#ffb452')}`)
  return `
    ${path('M148 490V300L254 181H802L891 296V497Z',deep)}
    ${box(276,102,56,127,plank)}${box(270,93,68,17,deep)}${box(268,89,72,6,trim)}
    ${repeat(6,i=>line(`M276 ${111+i*11}h56m-21 0v9`,deep,2.5))}
    ${path('M118 303L231 157H809L923 303Z',deep)}
    ${repeat(8,i=>line(`M${236-12*i} ${165+i*16}H${805+i*12}`,light?'#22645c':'#1c4550',4))}
    ${line('M120 302H918',trim,6)}
    ${box(167,314,708,188,shade)}
    ${repeat(11,i=>box(166,317+i*16,709,14,panel))}
    ${path('M167 315H875V333L167 377Z',shade)}
    ${box(170,491,715,22,deep)}${box(156,499,732,10,trim)}
    ${box(162,509,719,29,deep)}
    ${path('M216 292L517 95L829 292Z',panel)}
    ${repeat(11,i=>line(`M${500-i*25} ${113+i*16}H${534+i*26}`,shade,2.5))}
    ${path('M176 310L517 65L864 310H813L517 119L225 310Z',deep)}
    ${line('M178 299L517 68L860 297',trim,12)}
    ${line('M195 301L517 89L840 300',light?'#db5639':'#ef753d',6)}
    ${roundFrame(55)}${dot(517,217,49,trim)}${dot(517,217,43,deep)}${pip('heart',517,219,2.16,'#ff7046')}
    ${path('M421 219H450L462 216L450 213H421L376 216Z M614 219H584L572 216L584 213H614L658 216Z',deep)}
    ${box(138,289,765,36,deep,3)}${box(139,294,764,6,trim)}
    ${box(291,326,164,171,deep)}${box(298,331,150,166,trim)}
    ${box(306,337,134,160,deep)}${box(311,342,123,155,'#eb5b38')}
    ${box(324,354,98,86,deep)}
    ${box(330,360,86,74,closed?shade:'#ffda86')}${box(330,395,86,39,closed?deep:'#ffe9ac')}
    ${line('M358 359V437M388 359V437M326 394H418',plank,4)}
    ${box(324,450,45,37,'#b6402c')}${box(377,450,45,37,'#b6402c')}
    ${dot(428,443,6,deep)}${dot(428,441,4,gold)}
    ${[262,476].map(x=>group(at(x,383),box(-12,-17,24,31,deep,3)+box(-8,-12,16,22,closed?panel:'#ffe7a1',2)+path('M-18-16H18L0-33Z',deep)+dot(0,15,5,gold))).join('')}
    ${path('M305 499H440L474 550H247Z','#fcac51')}
    ${repeat(4,i=>group(at(0,497+17*i),box(267-14*i,0,208+28*i,17,deep)+box(264-14*i,0,214+28*i,5,trim)+path(`M${300-i*9} 1h${146+i*11}v4H${300-i*9}Z`,gold)))}
    ${box(493,317,294,169,deep)}
    ${box(499,324,282,158,trim)}
    ${box(506,330,268,148,deep)}
    <svg x="513" y="334" width="254" height="137" viewBox="0 0 960 518" overflow="hidden">
      ${closed?box(0,0,960,520,deep)+line("M320 0V520M640 0V520M0 155H960",panel,14):inside(light)}
    </svg>
    ${box(487,477,307,10,deep)}${box(491,475,298,6,trim)}
    ${[218,824].map(x=>group(at(x,306),post)).join('')}
    ${pot(517,462,.76)}${pot(232,467,.64)}${pot(766,472,.54)}
  `
}

function yard(light) {
  const deep=light?'#083e39':'#041f2c'
  const shrub=light?'#165a4b':'#0a3d43', green=light?'#3d8165':'#1e6054'
  const rand=rng(318)
  function flowers(x,y,s) {
    return group(at(x,y,s),repeat(34,i=>{
      const u=Math.round(rand()*280), v=Math.round(rand()*65+Math.sin(u/45)*28)
      return group(`translate(${u} ${v}) rotate(${Math.floor(rand()*60)-30})`,
        path('M0 83Q1 58-46 30Q-4 34 0 71Q3 34 30 22Q25 42 3 60V84Z',i%4>0?shrub:green)+
        (i%3?'':line('M0 0V100',green,2)+repeat(7,k=>group(`rotate(${k*51})`,oval(0,-7,3.8,6,i%2?gold:'#ee6945')))+dot(0,0,5,'#70331c')))
    }))
  }
  return `
    ${path('M239 557H503C604 622 262 623 530 665Q701 693 808 747H308C266 697 169 683 233 646C276 621 476 584 239 557Z',light?'#ffc779':'#eda458')}
    ${path('M258 561Q312 565 336 574L523 573L497 561ZM230 648Q276 671 534 678L631 702L210 667Z',light?'#ec914e':'#be6235')}
    ${[[-15,554,1.7],[130,568,1],[875,550,1.3],[999,562,1.36]].map(([x,y,k])=>group(at(x,y,k),path('M-108 0C-118-64-74-73-64-65C-57-121 25-108 23-70C43-85 80-81 78-40C112-42 132-13 113 4Z',shrub)+path('M-90 6Q-114-62-52-45Q-33-113 19-54Q97-60 103 6Z',deep))).join('')}
    ${path('M0 538Q120 592 272 610Q150 662 353 740H0ZM1040 519Q888 555 697 577L856 580Q607 607 490 616Q667 689 735 740H1040Z',deep)}
    ${flowers(-10,610,1.1)}${flowers(796,560,1.28)}
    ${group('translate(128 534) rotate(-6)',`
      ${box(-14,-5,27,163,deep)}${box(-10,-1,7,127,green)}
      ${box(-89,-9,174,18,'#442625',3)}
      ${path('M-77-9V-61Q-77-94-45-94H45Q80-94 80-58V-9Z','#b3442c',`stroke="${deep}" stroke-width="7"`)}
      ${path('M-50-91H49Q78-91 77-58H-50Z','#ee6441')}
      ${path('M-77-9V-60Q-77-92-47-92T-18-60V-9Z','#ffb05a',`stroke="${deep}" stroke-width="5"`)}
      ${pip('heart',-46,-48,1.25,'#b02f24')}
      ${box(10,-126,9,92,deep)}${box(10,-128,48,28,deep,2)}${box(14,-124,40,19,'#ffdc7d')}
      ${dot(14,-39,9,deep)}${dot(14,-39,5,gold)}`)}
    ${light?'':repeat(24,()=>star(Math.floor(rand()*1010),Math.floor(522+rand()*180),.24+rand()*.5,'#ffd670'))}`
}
export function porch(assets,{key='porch',light=false,closed=false,view='0 0 1040 740'}={}) {
  return frame(key,view,(closed?'':parlor(assets))+outdoors(light)+home(light,closed)+yard(light)+(closed?box(0,0,1040,740,'#051930','0').replace('<rect','<rect opacity=".4"'):''))
}

export function crest(assets,{key='crest',light=false}={}) {
  const paper=light?cream:'#0a4141', color=light?'#093e3e':cream
  return frame(key,'0 0 200 174',`
    ${box(141,26,21,42,color)}${box(138,23,27,8,color)}
    ${path('M21 82L100 16L179 82V161H21Z',color)}
    ${line('M8 85L100 10L192 85',color,13)}
    ${line('M18 91L100 24L182 91',paper,5)}
    ${path('M39 147V90L100 40L160 90V147Z',paper)}
    ${group('translate(99 121) rotate(-21)',box(-37,-42,49,63,'#ef4835',6)+pip('heart',-24,-28,.56,cream))}
    ${group('translate(98 120) rotate(15)',box(-17,-49,55,72,paper,7)+box(-12,-44,45,63,color,4)+pip('spade',10,-13,.96,paper))}
    ${box(12,147,176,16,color,2)}
    ${box(8,160,184,5,paper)}
    ${box(22,166,156,5,color)}`)
}
