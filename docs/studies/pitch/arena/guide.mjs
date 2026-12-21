import {back, face} from '../../../../web/games/pitch-deck.js'
import {label, pointsLost, practice, setAside, wasm} from './deals.mjs'

const el = id => document.getElementById(id)
const prompts = {
  eight: 'You bid ten in diamonds, called J♦ and drew four trumps from the kitty.',
  king: 'You bid seven in hearts. The king was the only card without a point.',
  points: 'You bid seven in hearts. All seven cards score, including the two.',
  three: 'You bid seven in hearts. Your seven trumps included both threes.'
}
const frame = el('board')
const picker = el('case')
function deal(key) {
  picker.value = key
  el('setup').textContent = prompts[key]
  el('result').textContent = ''
  el('explain').textContent = 'Tap a card twice or swipe it up. The table pauses after your first play.'
  el('next').hidden = true
  frame.contentWindow.study?.reset(key)
}
function showHand(key) {
  deal(key)
  el('lead').scrollIntoView()
}
function follow() {
  const key = location.hash.slice(1)
  if (Object.hasOwn(prompts, key)) showHand(key)
}
frame.addEventListener('study-play', ({detail:{card, burns, lost}}) => {
  el('result').textContent = 'You led ' + label(card) + '.'
  el('explain').textContent = 'Everyone sees ' + burns.map(label).join(' and ') +
    ' under your lead. ' + (lost ? (13 - lost) + ' points remain in play.' : 'You have five cards left.')
  el('next').hidden = false
})
frame.addEventListener('study-ready', () => deal(picker.value))
window.addEventListener('hashchange', follow)
picker.onchange = () => {
  history.replaceState(null, '', '#' + picker.value)
  deal(picker.value)
}
el('restart').onclick = () => deal(picker.value)
el('another').onclick = () => {
  const key = picker.options[(picker.selectedIndex + 1) % picker.length].value
  history.replaceState(null, '', '#' + key)
  showHand(key)
}
if (Object.hasOwn(prompts, location.hash.slice(1))) follow()
else deal('eight')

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
for (const key of ['points', 'three']) {
  const view = game.start(key)
  const cards = setAside(view)
  const lost = pointsLost(view, cards)
  const route = document.createElement('a')
  route.className = 'route'
  route.href = '#' + key
  route.setAttribute('aria-label', 'Play the hand with ' + label(cards[0]) + ' set aside and ' + (13-lost) + ' points left')
  route.innerHTML = face(cards[0]) + '<span class="points">' + lost + '</span>' +
    '<span class="points">' + (13-lost) + '<span>↗</span></span>'
  el('routes').append(route)
}
for (const link of document.querySelectorAll('a[href^="#"]')) {
  const key = link.hash.slice(1)
  if (Object.hasOwn(prompts, key)) link.onclick = e => {
    if (location.hash !== link.hash) return
    e.preventDefault()
    showHand(key)
  }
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
    el('after').textContent = card ? 'You drew ' + label(card) + '. You hold seven. ' +
      setAside(v).map(label).join(' and ') + ' is set aside for your first play.' :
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
