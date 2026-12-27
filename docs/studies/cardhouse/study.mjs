import {crest, lettering, porch, room} from './art.mjs'
import {attachPlayerNameInput, sanitizePlayerName} from '../../../web/player-name.js'

const $ = s => document.querySelector(s)
const all = s => Array.from(document.querySelectorAll(s))
const settings = new URLSearchParams(location.search)
const walking = settings.has('walk')
const script = settings.has('script')
let light = settings.has('day') || (!settings.has('night') && matchMedia('(prefers-color-scheme: light)').matches)
let spaced = settings.has('space')
let hosting = true
let joining = ''
const assets = {}
await Promise.all(['mark','king','queen'].map(async key => {
  const src = key === 'mark' ? 'wordmark' : 'illustrations/'+key
  assets[key] = await (await fetch('../../../site/'+src+'.svg')).text()
}))
const labels = {both:'Family Card House and Family Cardhouse',welcome:'Welcome', laptop:'At home', message:'Grandpa',join:'Sunday Pitch',marks:'Lettering',seat:'At the table'}
const where = () => Object.hasOwn(labels, location.hash.slice(1)) ? location.hash.slice(1) : 'both'
const invite = key => ['message','join'].includes(key)
function query(walk=walking,modern=script,space=spaced) {
  return '?' + [walk && 'walk=1',space && 'space=1',modern && 'script=1',light?'day=1':'night=1'].filter(Boolean).join('&')
}
function paint() {
  const view=where()
  const section=invite(view)?'invitation':view
  document.title = labels[view] + (view === 'welcome' && !walking ? (spaced ? ' · Family Card House' : ' · Family Cardhouse') : '')
  document.body.dataset.view=view
  document.body.dataset.light = light
  document.body.classList.toggle('walk',walking)
  $('#lighting').innerHTML = light
    ? '<svg viewBox="0 0 24 24"><path d="M20 15A9 9 0 0 1 9 4a9 9 0 1 0 11 11Z"/></svg>'
    : '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="5"/><path d="M12 1v3m0 16v3M1 12h3m16 0h3M4 4l2 2m12 12 2 2M4 20l2-2M18 6l2-2"/></svg>'
  $('#lighting').title=light?'See it at night':'See it by day'
  $('#lighting').setAttribute('aria-label',$('#lighting').title)
  for (const a of all('#bench a')) {
    if (a.hash==='#'+(invite(view)?'message':view)) a.setAttribute('aria-current','page')
    else a.removeAttribute('aria-current')
  }
  for (const b of all('[data-spaced]')) {
    b.disabled = (b.dataset.spaced==='yes')===spaced
    b.setAttribute('aria-pressed',b.disabled)
  }
  for (const page of all('main>section')) page.hidden = page.id!==section
  $('#open').hidden=!hosting
  $('#closed').hidden=hosting
  $('#walk').href=query(true)+'#message'
  if(view==='marks') {
    $('.original').href=query(false,true,true)+'#welcome'
    $('.retained').href=query(false,true,false)+'#welcome'
    $('.new').href=query(false,false)+'#welcome'
  }
  for (const [i,draw] of all('#'+section+' [data-picture]').entries()) {
    const kind=draw.dataset.picture
    const opts={key:'art-'+section+'-'+i,light,spaced}
    if(kind==='sign'||kind==='modern') {
      if (draw.dataset.spelling) opts.spaced = draw.dataset.spelling === 'spaced'
      draw.innerHTML = lettering(assets,{...opts,modern:kind==='modern'||(view==='welcome'&&script),light:!!draw.closest('.new,.calling-card')})
      draw.setAttribute('aria-label',opts.spaced ? 'Family Card House' : 'Family Cardhouse')
      if(draw.tagName!=='H1') draw.setAttribute('role','img')
    } else if(kind==='crest') {
      draw.setAttribute('aria-hidden','true')
      draw.innerHTML=crest(assets,{...opts,light:!!draw.closest('.new') || (light&&view==='laptop')})
    } else if(kind==='dining') {
      draw.innerHTML=room(assets,opts)
    } else {
      if(kind==='host') {
        opts.closed=!hosting
        draw.setAttribute('aria-label',hosting ? 'The lights are on. Two players are at the window.' : 'The windows are dark.')
      }
      if(kind==='preview') opts.view='107 66 830 487'
      if(kind==='street') opts.view='10 33 1020 575'
      draw.innerHTML=porch(assets,opts)
      draw.firstElementChild.setAttribute('preserveAspectRatio','xMidYMid slice')
    }
  }
}
function refresh() {
  history.replaceState(null,'',query()+'#'+where())
  paint()
}
$('#lighting').onclick=()=>{light=!light;refresh()}
all('[data-spaced]').forEach(b=>b.onclick=()=>{spaced=b.dataset.spaced==='yes';refresh()})
$('#open-house').onclick=()=>{hosting=true;paint()}
$('#close-house').onclick=()=>{hosting=false;paint()}

const name=$('#name')
attachPlayerNameInput(name,{onInput:value=>{
  name.setCustomValidity('')
  $('.initial').textContent=Array.from(value.trim())[0]?.toUpperCase() || '?'
}})
$('#guest').onsubmit=e=>{
  e.preventDefault()
  if(!sanitizePlayerName(name.value)){
    name.setCustomValidity('Enter your name.')
    name.reportValidity()
    return
  }
  joining=e.submitter?.name==='call'?'call':'pitch'
  location.hash='seat'
}
function enter() {
  const playing=joining==='pitch'
  $('.call').hidden=playing
  $('#game').hidden=!playing
  const guest=sanitizePlayerName(name.value)
  $('#seated').textContent=(guest ? guest+', you’re' : 'You’re')+' on the call with Grandpa, May, Frank and Jo.'
  $('#sample').textContent=playing?'Practice hand · Choose a card, then tap it again to lead.':'Sample call · Nobody is connected.'
  if(!playing || $('#game iframe'))return
  const table=document.createElement('iframe')
  table.title='A practice hand of Pitch'
  table.src='../pitch/arena/table.html'
  table.addEventListener('study-ready',()=>table.contentWindow.study.reset('eight'))
  table.addEventListener('study-play',()=>{
    $('#sample').textContent='You led the first trick. This is where the invitation preview ends.'
  })
  $('#game').replaceChildren(table)
}
$('#deal').onclick=()=>{joining='pitch';enter()}
function page() {
  paint()
  if(where()==='seat') enter()
  else $('#game').replaceChildren()
  window.scrollTo(0,0)
}
window.addEventListener('hashchange',page)
page()
