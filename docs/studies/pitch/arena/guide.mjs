import {back, face} from '../../../../web/games/pitch-deck.js'
import {cost, faceNamed, label, practice, wasm} from './deals.mjs'

const el = id => document.getElementById(id)
const copy = {
  eight: ['What burns if I let go?', 'You tapped the ace, then lifted the six. Switch previews while the card is in the air.'],
  king: ['Can I lead the king?', 'The only card without a point must burn. Pick any legal lead and watch the king.'],
  points: ['What does the two cost?', 'Try the ace, then the two. Watch which card leaves with it. One of those burns costs the table three points.']
}
let hand = 'eight', trial = false, table
const frame = el('board')
function describe({phase,staged,lead,shown,projected,burned,points,ready}) {
  const done = phase === 'played'
  const acting = phase === 'lift' || phase === 'selected'
  el('rehearsal').hidden = !staged
  el('free').hidden = staged || done
  el('again').hidden = hand !== 'eight'
  el('clear').hidden = !acting
  el('next').hidden = !done
  let title, body
  if (done) {
    title = 'Led ' + lead + '. Burned ' + burned.join(' and ') + '.'
    body = hand === 'points'
      ? (burned.includes('3♥') ? 'Three points are out. Only 10 remain for the table.' : 'Low is out. There are 12 points left for the table.')
      : 'Five cards remain. The other players see your lead and how many you burned. The faces of the burns stay private.'
  } else if (acting) {
    const wrong = shown.join() !== projected.join()
    if (wrong) {
      title = shown.length ? 'The marks stayed on the last choice.' : 'The lift has no preview.'
      if (staged) title = 'The preview still lists the six.'
      body = 'Playing ' + lead + ' burns ' + projected.join(' and ') + '. ' +
        (shown.length ? 'The marks still belong to the tapped card.' : 'That cost is invisible during a direct swipe.')
    } else {
      title = lead + ' would burn ' + projected.join(' and ') + '.'
      body = points ? (13 - points) + ' points would remain for the table. ' +
            (trial ? 'The price appears before you commit.' : 'The card is marked. Its point value is left to you.')
        : phase === 'lift' ? 'The preview follows the card in motion. Put it back and the ace is selected again.'
        : 'Tap the same card again to lead it. Choose another to compare. Nothing has burned yet.'
    }
    if (phase === 'lift' && !staged) body = ready ? 'Release now to lead. Lower the card to back out.' : 'Lift farther to play. Release here to back out.'
  } else {
    title = hand === 'king' ? 'Six legal leads. One burn.' : 'Choose a first lead.'
    body = 'Tap a card once for its preview. Tap it again to play, or swipe up in one motion.'
  }
  if (el('result').textContent !== title) el('result').textContent = title
  if (el('explain').textContent !== body) el('explain').textContent = body
  if (hand === 'eight') el('setup').textContent = staged ? copy.eight[1] :
    'You started with five trumps and drew three. The lead decides which two must go.'
}
function mode(value) {
  trial = value
  el('current').setAttribute('aria-pressed', !value)
  el('trial').setAttribute('aria-pressed', value)
  table?.mode(value)
}
function deal(key, freeze = false) {
  hand = key
  el('case').value = key
  el('question').textContent = copy[key][0]
  el('setup').textContent = copy[key][1]
  table?.reset(key,freeze)
}
function showHand(key,prime) {
  mode(true)
  deal(key,key === 'eight')
  if (prime) table?.select(prime)
  el('lead').scrollIntoView()
}
function follow() {
  const key = location.hash.slice(1)
  if (Object.hasOwn(copy,key)) showHand(key,key === 'points' ? 'A♥' : null)
}
function connect() {
  const child = frame.contentWindow
  if (!child.study || table === child.study) return
  table = child.study
  child.addEventListener('position', e => describe(e.detail))
  mode(trial)
  follow()
}
frame.addEventListener('load',connect)
frame.addEventListener('study-ready',connect)
connect()
window.addEventListener('hashchange',follow)
el('case').onchange = e => deal(e.target.value, e.target.value === 'eight')
el('current').onclick = () => mode(false)
el('trial').onclick = () => mode(true)
el('restart').onclick = () => deal(hand,hand === 'eight')
el('back').onclick = () => table.finish()
el('release').onclick = () => table.finish(true)
el('again').onclick = () => table.liftSix()
el('clear').onclick = () => table.clear()
el('retry').onclick = () => deal(hand)
el('another').onclick = () => showHand({eight:'points', points:'king', king:'eight'}[hand])
const prices = [
  ['Pay 8 life', 'Keep everything. One press settles two separate four-life payments.'],
  ['Pay 4 life', 'One card goes on top. There’s no order to choose.'],
  ['Pay no life', 'Now choose which card will be on top for the next draw.']
]
const counts = [...el('counts').children]
counts.forEach((button,i) => button.onclick = () => {
  counts.forEach(b => b.setAttribute('aria-pressed',b === button))
  el('life').textContent = prices[i][0]
  el('order').textContent = prices[i][1]
})

const bytes = await (await fetch(wasm)).arrayBuffer()
const game = await practice(bytes)
const first = game.start('eight').state.your_exchange
for (const c of first.kitty_cards) {
  const kept = first.drawn_card_ids.includes(c.id)
  const token = document.createElement('span')
  token.className = kept ? 'kept' : ''
  token.setAttribute('aria-label',label(c) + (kept ? ' kept' : ' discarded'))
  token.innerHTML = face(c) + (kept ? 'Kept' : 'Out')
  el('draws').append(token)
}
const allPoints = game.start('points')
for (const name of ['A♥','2♥']) {
  const card = faceNamed(allPoints,name)
  const {cards,points} = cost(allPoints,card.id)
  const route = document.createElement('a')
  route.className = 'route'
  route.href = '#points'
  route.setAttribute('aria-label','Try leading ' + name + ', burning ' + label(cards[0]) + ', leaving ' + (13-points) + ' points')
  route.innerHTML = face(card) + face(cards[0]) + '<span class="points">' + (13-points) + '<span>↗</span></span>'
  route.onclick = e => {
    e.preventDefault()
    showHand('points',name)
  }
  el('routes').append(route)
}
for (const link of document.querySelectorAll('a[href="#points"]:not(.route),a[href="#king"]')) {
  link.onclick = e => {e.preventDefault(); showHand(link.hash.slice(1),link.hash === '#points' ? 'A♥' : null)}
}

function chairs(id,view,seats,receiver,privateFace) {
  const row = el(id)
  const {hand_counts:counts,kitty} = view.state
  row.replaceChildren()
  for (const seat of seats) {
    const chair = document.createElement('div')
    chair.className = 'chair'
    chair.innerHTML = '<b>' + seat + ' · ' + counts[seat] + '</b><div aria-hidden="true" class="fan">' + back.repeat(counts[seat] - Number(seat === receiver)) + '</div>'
    row.append(chair)
  }
  const packet = row.parentNode.querySelector('.packet')
  packet.classList.toggle('waiting',!!kitty.holder)
  packet.classList.toggle('received',!!receiver)
  packet.setAttribute('aria-hidden','true')
  packet.style.setProperty('--seat',(seats.indexOf(kitty.holder || receiver)+.5)*100/seats.length + '%')
  packet.innerHTML = privateFace ? face(privateFace) : back
}
game.start('return')
const before = game.move({action:'kitty_pass',to:'May'})
const after = game.move({action:'kitty_pass',to:'You'})
function pass(view) {
  chairs('pair',view,['You','May'])
  const may = view.state.kitty.holder === 'May'
  el('held').textContent = may ? 'May has the last card face down. She can look or pass.' : 'It’s back with you. Nothing turned over. Nobody drew.'
  el('passback').textContent = may ? 'Watch May pass it back' : 'Return to May’s choice'
  el('passback').onclick = () => pass(may ? after : before)
}
pass(before)
function allow(text,fn,primary=false) {
  const button = document.createElement('button')
  button.textContent = text
  if (primary) button.className = 'primary'
  button.onclick = fn
  el('destinations').append(button)
}
function last() {
  const view = game.start('last')
  const seats = ['You','May','Jo']
  chairs('three',view,seats)
  el('destinations').replaceChildren()
  el('after').textContent = 'One left. You can look again or pass it to either teammate.'
  function choose(to) {
    const v = game.move(to === 'You' ? {action:'kitty_draw'} : {action:'kitty_pass',to})
    const card = to === 'You' ? v.state.your_exchange.kitty_cards.at(-1) : null
    chairs('three',v,seats,to,card)
    el('after').textContent = card ? 'You drew ' + label(card) + '. You hold seven. Lead the ace and ' +
      cost(v,faceNamed(v,'A♥').id).cards.map(label).join(' and ') + ' burns.' :
      to === 'May' ? 'May drew her first trump. She’s in this hand. You can see one back, never its face.' :
      'Jo drew a third trump. May sits this hand out. The face stays with Jo.'
    el('destinations').replaceChildren()
    allow('Try another choice',last)
  }
  for (const action of view.legal_actions.allowed) {
    if (action.action === 'kitty_draw') allow('Look again',() => choose('You'),true)
    if (action.action === 'kitty_pass') for (const {seat} of action.targets) allow('Pass to '+seat,() => choose(seat))
  }
}
last()
