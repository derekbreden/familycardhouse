import {renderPitch} from '../../../../web/games/pitch.js'
import {portrait} from '../portraits.mjs'

const root = document.querySelector('#game-root')
const html = document.documentElement
const system = matchMedia('(prefers-color-scheme:dark)')
function theme() { html.dataset.theme = system.matches ? 'dark' : 'light' }
system.addEventListener('change', theme)
theme()
const frame = window.frameElement
const find = selector => root.querySelector(selector)
let view, applying = false

// The table decides how many rows fit after layout, including on rotation.
function spread() {
  const hand = find('.pc-hand')
  if (!hand) return
  if (html.dataset.style === 'now') {
    const widths = [...hand.querySelectorAll('.pc-held')].map(b => Math.abs(2 * b.offsetLeft + b.offsetWidth - hand.clientWidth) + b.offsetWidth)
    hand.style.setProperty('--span', Math.max(0, ...widths) + 'px')
  }
  for (const upper of [true, false]) {
    const row = [...hand.querySelectorAll('.pc-held')].filter(el => el.classList.contains('pc-upper') === upper)
    row.forEach((button,i) => {
      const side = html.dataset.handedness === 'left' ? -1 : 1
      button.style.setProperty('--offset', side * (i - (row.length - 1) / 2))
      button.style.setProperty('--count', row.length)
    })
  }
}
new MutationObserver(spread).observe(root,{attributes:true,subtree:true,attributeFilter:['class']})

function emit(type, detail) {
  if (!applying) frame.dispatchEvent(new CustomEvent(type, {detail}))
}

function paint(newGame = false) {
  const state = view
  const seats = view.state.seats.map(id => ({id, name:id === 'You' && state.seat !== id ? 'Sam' : id}))
  renderPitch(root, view, {
    newGame, seats, onlineSeatIds:view.state.seats, mySeatId:view.seat,
    nextHandLabel:'Restart this example',
    prefs:{handedness:html.dataset.handedness},
    rerender:() => paint(),
    sendAction:action => { if (view === state) emit('act', action) },
  })
  root.querySelectorAll('.pc-chair').forEach(chair => {
    const id = chair.querySelector('.pc-name').textContent
    const inner = chair.querySelector('.fch-seat-video-inner')
    inner.insertAdjacentHTML('beforeend', portrait(id === 'Sam' ? 'Grandpa' : id))
    inner.lastElementChild.setAttribute('preserveAspectRatio','xMidYMid slice')
  })
  spread()
}

// renderPitch replaces the hand on a new engine version. Carry the look of
// the same physical card across that redraw, only when a peer hands us play.
function handoff() {
  if (matchMedia('(prefers-reduced-motion:reduce)').matches ||
      !['reach','shade','lift','rim','fan'].includes(html.dataset.style)) return
  const old = new Map([...root.querySelectorAll('.pc-held')].map(card => {
    const paper = card.querySelector('.pc-paper')
    return [card.dataset.card, {filter:getComputedStyle(paper).filter, transform:getComputedStyle(card).transform}]
  }))
  return () => {
    for (const card of root.querySelectorAll('.pc-hand:not([inert]) .pc-held:enabled')) {
      const start = old.get(card.dataset.card)
      if (!start) continue
      const paper = card.querySelector('.pc-paper')
      const end = {filter:getComputedStyle(paper).filter, transform:'none'}
      const fade = paper.animate([start,end], {duration:440,easing:'cubic-bezier(.28,.07,.15,1)'})
      card.addEventListener('pointerdown', () => fade.cancel(), {once:true})
      card.addEventListener('keydown', () => fade.cancel(), {once:true})
    }
  }
}

// Reflect a private choice on the comparison table without submitting a play.
// Both frames use the web table's normal handlers for taps, swipes and keys.
function mirror(fn) {
  applying = true
  try { fn() } finally { applying = false }
}
function pick(id) {
  const current = find('.pc-held.chosen')?.dataset.card
  if (id === current) return
  if (id) find('.pc-held[data-card="' + id + '"]:enabled')?.click()
  else find('.pitch-surface')?.click()
}
function prepare(suit, rank) {
  find('.pc-suits button:nth-child(' + (suit === 'hearts' ? 3 : 2) + ')').click()
  find('.pc-commit').click()
  if (rank) find('.pc-rank[value="' + rank + '"]').click()
  document.activeElement.blur()
}
root.addEventListener('click', e => {
  if (applying) return
  const control = e.target.closest('button')
  if (control?.matches('.pc-suit,.pc-change,.pc-rank,.pc-alone,.pc-commit,.pitch-suit-dot')) {
    // The target might already have been removed by a redraw.
    if (control.matches('.pc-commit') && !find('.pc-options')) return
    const index = [...control.parentElement.children].indexOf(control)
    emit('match', '.' + [...control.classList].find(cls => cls.startsWith('pc-') || cls === 'pitch-suit-dot') + ':nth-child(' + (index+1) + ')')
  } else if (control?.matches('.pc-held') || !control) {
    emit('pick', find('.pc-held.chosen')?.dataset.card)
  }
})
root.addEventListener('keydown', e => {
  // The hand clears its own choice and stops Escape at the hand.
  if (e.key === 'Escape' && e.target.closest('.pc-hand')) emit('pick',null)
},true)

function options({style, left, faces, blind, mono}) {
  html.dataset.style = style
  spread()
  html.classList.toggle('faces', faces)
  html.classList.toggle('blind', blind)
  html.classList.toggle('mono', mono)
  const side = left ? 'left' : 'right'
  if (html.dataset.handedness !== side) {
    html.dataset.handedness = side
    if (view) paint()
  }
}

window.board = {
  options,
  show(state, reset, initial) {
    if (reset) document.querySelector('dialog[open]')?.close()
    const enter = !reset && view?.phase === 'play' && !view.active_seats.includes(view.seat)
      && state.active_seats.includes(state.seat) && handoff()
    view = state
    paint(reset)
    if (enter) enter()
    if (initial) mirror(() => prepare(initial.suit,initial.rank))
  },
  pick:id => mirror(() => pick(id)),
  match:selector => mirror(() => find(selector)?.click()),
  get busy() {return !!find('.pc-hand[inert],.pc-holding,.pc-landing')},
}
frame?.dispatchEvent(new Event('ready'))
