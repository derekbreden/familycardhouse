import {renderPitch} from '../../../../web/games/pitch.js'
import {pointsLost, practice, wasm} from './deals.mjs'

const root = document.querySelector('#game-root')
const table = await practice(await (await fetch(wasm)).arrayBuffer())

function draw(view, newGame) {
  const seats = view.state.seats
  renderPitch(root, view, {
    newGame, seats:seats.map(id => ({id, name:id})), onlineSeatIds:seats, mySeatId:'You', prefs:{},
    sendAction(action) {
      if (table.view !== view || action.action !== 'play_card') return
      const next = table.move(action)
      draw(next, false)
      const {card, burned_cards} = next.state.current_trick[0]
      window.frameElement?.dispatchEvent(new CustomEvent('study-play', {
        detail:{card, burns:burned_cards, lost:pointsLost(next, burned_cards)}
      }))
    }
  })
}

function reset(key) {
  document.querySelector('dialog[open]')?.close()
  draw(table.start(key), true)
}

window.study = {reset}
if (window.frameElement) window.frameElement.dispatchEvent(new Event('study-ready'))
else reset('eight')
