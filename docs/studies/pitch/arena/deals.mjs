import {engine, seatRoster} from '../../../../web/solo/engine.mjs'
import {tableSetup} from '../../../../web/solo/setup.mjs'
import {cardName, pitchPointValue} from '../../../../web/games/common.js'

export const wasm = new URL('../../../../site/solo/solo.wasm', import.meta.url)
const examples = {
  eight: {seats: 5, seed: 4282918995, bid: 10, suit: 'diamonds', call: 'jack'},
  king: {seats: 5, seed: 501, call: 'alone'},
  points: {seats: 5, seed: 5538, call: 'alone'},
  three: {seats: 5, seed: 242500, call: 'alone'},
  return: {seats: 4, seed: 2},
  last: {seats: 6, seed: 157}
}
export const label = card => cardName(card, true)

export function setAside({state}) {
  return state.your_exchange.set_aside_card_ids.map(id => state.your_hand.find(c => c.id === id))
}

export function pointsLost({state}, cards) {
  return cards.reduce((n,c) => n + pitchPointValue(c, state.trump, state.rules.points_mode), 0)
}

export async function practice(bytes) {
  const ask = await engine(bytes)
  let current
  function move(action) {
    current = ask({seat: current.active_seats[0], version: current.version, action})
    return current
  }
  function start(key) {
    const {seats, seed, bid = 7, suit = 'hearts', call} = examples[key]
    const setup = tableSetup('pitch', {seatCount: seats, rules: seats === 6 ? {six_player_teams: '3v3', deal_cards: 8} : {}})
    current = ask({kind: 'pitch', seats: seatRoster('pitch', seats),
      rules: {...setup.rules, seed, allow_rewind: false}})
    for (let i = 1; i < seats; i++) move({action: 'pass'})
    move({action: 'bid', amount: bid})
    move({action: 'choose_trump', suit, call_partner_rank: call})
    if (key === 'last') move({action: 'kitty_draw'})
    return current
  }
  return {start, move, get view() { return current }, see: viewer => ask({viewer})}
}
