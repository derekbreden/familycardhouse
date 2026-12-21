import {engine, seatRoster} from '../../../../web/solo/engine.mjs'
import {tableSetup} from '../../../../web/solo/setup.mjs'
import {cardName, pitchPointValue} from '../../../../web/games/common.js'

export const wasm = new URL('../../../../site/solo/solo.wasm', import.meta.url)
export const examples = {
  eight: {seats: 5, seed: 28, call: 'jack'},
  king: {seats: 5, seed: 501, call: 'alone'},
  points: {seats: 5, seed: 5538, call: 'alone'},
  return: {seats: 4, seed: 2},
  last: {seats: 6, seed: 157}
}
export const label = card => cardName(card, true)
export const faceNamed = (view, name) => view.state.your_hand.find(c => label(c) === name)
export const plays = view => view.legal_actions.allowed.find(a => a.action === 'play_card')

export function cost(view, id) {
  const action = plays(view)
  if (!action?.playable_card_ids.includes(id)) return null
  const cards = (action.burns_by_play[id] || []).map(i => view.state.your_hand.find(c => c.id === i))
  const points = cards.reduce((n,c) => n + pitchPointValue(c, view.state.trump, view.state.rules.points_mode), 0)
  return {cards, points}
}

export async function practice(bytes) {
  const ask = await engine(bytes)
  let current
  function move(action) {
    current = ask({seat: current.active_seats[0], version: current.version, action})
    return current
  }
  function start(key) {
    const {seats, seed, call} = examples[key]
    const setup = tableSetup('pitch', {seatCount: seats, rules: seats === 6 ? {six_player_teams: '3v3', deal_cards: 8} : {}})
    current = ask({kind: 'pitch', seats: seatRoster('pitch', seats),
      rules: {...setup.rules, seed, allow_rewind: false}})
    for (let i = 1; i < seats; i++) move({action: 'pass'})
    move({action: 'bid', amount: 7})
    move({action: 'choose_trump', suit: 'hearts', call_partner_rank: call})
    if (key === 'last') move({action: 'kitty_draw'})
    return current
  }
  return { start, move, get view() { return current }, see: viewer => ask({viewer}) }
}
