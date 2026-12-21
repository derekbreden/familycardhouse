import {renderPitch} from '../../../../web/games/pitch.js'
import {cost, faceNamed, label, practice, wasm} from './deals.mjs'

const root = document.querySelector('#game-root')
const table = await practice(await (await fetch(wasm)).arrayBuffer())
let example = 'eight', proposed = false, pose, painted
const find = id => root.querySelector('.pc-held[data-card="' + id + '"]')
const card = name => find(faceNamed(table.view,name).id)
const status = detail => window.dispatchEvent(new CustomEvent('position', {detail}))

// Only the moving finger overrides the tapped choice. Restore the renderer’s
// own nodes and spoken labels before its next event.
function restore() {
  painted?.()
  painted = null
}

function project() {
  restore()
  const view = table.view
  const hand = root.querySelector('.pc-hand')
  const lift = hand.querySelector('.pulling')
  const held = hand.querySelector('.chosen')
  const focus = lift || held
  const preview = hand.querySelector('.pc-burn-preview')
  if (view.state.current_trick.length) {
    const played = view.state.current_trick[0].card
    status({phase:'played', lead:label(played), burned:view.state.your_exchange.burned_cards.map(label)})
    return
  }
  if (!focus) {
    status({phase:'ready'})
    return
  }
  const choice = Number(focus.dataset.card)
  const burns = cost(view,choice)
  if (!burns) return
  if (proposed && (lift || burns.points)) {
    const prior = [...preview.childNodes]
    const announce = hand.querySelector('.pc-announce')
    const previous = announce.textContent
    const buttons = [...hand.querySelectorAll('.pc-held')].map(b => [b, b.classList.contains('chosen'),
      b.classList.contains('pc-burning'), b.getAttribute('aria-label')])
    painted = () => {
      delete hand.dataset.lift
      announce.textContent = previous
      preview.replaceChildren(...prior)
      for (const [b,chosen,burn,spoken] of buttons) {
        b.classList.toggle('chosen',chosen)
        b.classList.toggle('pc-burning',burn)
        b.setAttribute('aria-label',spoken)
      }
    }
    if (lift) {
      hand.dataset.lift = choice
      for (const [b,,,spoken] of buttons) {
        const leaving = burns.cards.some(c => c.id === Number(b.dataset.card))
        b.classList.toggle('chosen',b === lift)
        b.classList.toggle('pc-burning',leaving)
        const name = spoken.replace(/^(Play|Select) /,'').replace(', will burn','')
        b.setAttribute('aria-label', (b === lift ? 'Lifting ' : b.disabled ? '' : 'Select ') + name + (leaving ? ', will burn' : ''))
      }
      announce.textContent = 'Lifting ' + label(view.state.your_hand.find(c=>c.id===choice)) + '. Burns ' + burns.cards.map(label).join(' and ') + '.'
      preview.replaceChildren('Burns ')
      for (const c of burns.cards) {
        const mark = document.createElement('b')
        mark.className = 'red'
        mark.textContent = label(c)
        preview.append(mark)
      }
    }
    if (burns.points) {
      const loss = document.createElement('span')
      loss.className = 'loss'
      loss.textContent = burns.points + (burns.points === 1 ? ' point' : ' points') + ' out'
      preview.append(loss)
      announce.textContent += ' ' + loss.textContent + '.'
    }
  }
  const lead = label(view.state.your_hand.find(c=>c.id===choice))
  const shown = [...preview.querySelectorAll('b')].map(b=>b.textContent)
  status({phase:lift ? 'lift' : 'selected', lead, shown, points:burns.points,
    projected:burns.cards.map(label), staged:!!pose, ready:lift?.classList.contains('ready')})
}

function draw() {
  const view = table.view
  const seats = view.state.seats
  const ctx = {
    seats:seats.map(id=>({id,name:id})), onlineSeatIds:seats, mySeatId:'You', prefs:{}, video:null,
    sendAction(action) {
      if (table.view !== view || action.action !== 'play_card') return
      restore()
      pose = null
      table.move(action)
      draw()
    }
  }
  // Start at a settled hand. Prime the renderer’s prior snapshot before
  // layout so a fresh frame does not try to replay every historical draw.
  if (!view.state.current_trick.length)
    renderPitch(root,{...view,version:view.version - 1},{...ctx,newGame:true})
  renderPitch(root,view,ctx)
  project()
}

// The staged gesture has no OS pointer. Only that rehearsal stubs capture.
// Free play uses the real browser's pointer capture and game handlers.
function liftSix() {
  if (pose || table.view.state.current_trick.length || example !== 'eight') return
  restore()
  const ace = card('A♥')
  if (!ace.classList.contains('chosen')) ace.click()
  const six = card('6♥')
  const start = {pointerId:77, isPrimary:true, button:0, clientX:0, clientY:100}
  six.setPointerCapture = () => {}
  try { six.onpointerdown(start) } finally { delete six.setPointerCapture }
  pose = {six, held:{...start, clientY:45}}
  six.onpointermove(pose.held)
  project()
}
function finish(commit = false) {
  if (!pose) return
  restore()
  const {six,held} = pose
  pose = null
  if (commit) six.onpointerup(held)
  else six.onpointercancel(held)
  project()
}
function reset(key = example, staged = false) {
  finish()
  restore()
  example = key
  table.start(key)
  draw()
  if (staged) liftSix()
}

// Observe pointer changes on the actual web hand. Keep the trial's paint
// independent of the engine, the captured pointer and the click handler.
for (const type of ['pointerdown','pointermove','pointerup','pointercancel','lostpointercapture','click','keydown']) {
  root.addEventListener(type, event => {
    if (pose && type !== 'pointerdown' && type !== 'keydown') return
    if (type === 'pointerdown' || type === 'keydown') finish()
    if (type !== 'pointermove' || event.buttons) restore()
  }, true)
  root.addEventListener(type, event => {
    if (!pose && (type !== 'pointermove' || event.buttons)) project()
  })
}
window.study = {
  reset, liftSix, finish,
  select(name) { finish(); card(name).click() },
  mode(trial) {proposed = trial; project()},
  clear() {finish(); root.querySelector('.pc-field').click()}
}
reset('eight', true)
window.frameElement?.dispatchEvent(new Event('study-ready'))
