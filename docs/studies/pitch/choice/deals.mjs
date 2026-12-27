import {engine, seatRoster} from '../../../../web/solo/engine.mjs'
import {tableSetup} from '../../../../web/solo/setup.mjs'
import {choose} from '../../../../web/solo/opponents.mjs'
import {cardName} from '../../../../web/games/common.js'

export const source = new URL('../../../../site/solo/solo.wasm', import.meta.url)
export const scenes = {
  six:    {title: 'Jo leads the ace', seed: 8, handoff: 'A♥'},
  one:    {title: 'One legal reply', seed: 22, classic: true, handoff: '7♥'},
  pair:   {title: 'Two clubs', seed: 1, classic: true, handoff: 'A♣'},
  call:   {title: 'Calling the jack', seed: 28, bid: 7, call: 'jack'},
  eight:  {title: 'Eight trumps', seed: 4282918995, bid: 10, suit: 'diamonds', call: 'jack'},
  pickup: {title: 'After calling J♥', seed: 28, bid: 7, call: 'jack'},
  found:  {title: 'The called jack is in the kitty', seed: 64, bid: 7, call: 'jack'},
  last:   {title: 'The last card', seed: 22, classic: true, handoff: '4♦',
    // The same deal as “One legal reply”, five tricks later. Frank leads the sixth.
    plays: [
      '7♥ A♥ Q♥ 10♥ 8♥', 'J♣ 4♣ Q♣ 6♣ A♣', '5♥ J♦ J♥ 10♦ K♥',
      'A♠ Q♠ 9♠ 2♠ 3♠', '10♣ 5♦ 9♦ 2♦ 7♦', '6♠',
    ].join(' ').split(' ')},
  catch:  {title: 'Across from the ace', seed: 4282918995, bid: 10, suit: 'diamonds', call: 'jack', viewer: 'Grandpa', handoff: 'A♦'},
  twins:  {title: 'Two jokers', seed: 40, handoff: 'A♥'},
  kitty:  {title: 'One left in the kitty', seed: 2, bid: 7, seats: 4},
}
export const legal = view => view.legal_actions.allowed.find(a => a.action === 'play_card')?.playable_card_ids ?? []
export const name = c => cardName(c, true)

// A scene consists of two adjacent engine positions. The initial tap on
// a suit or rank is local to the renderer, so it isn't an engine move.
export async function deal(bytes) {
  const ask = await engine(bytes)
  let viewer, view, next
  const see = seat => ask({viewer:seat})
  function play(action) {
    ask({seat:view.active_seats[0], version:view.version, action})
    view = see(viewer)
    return view
  }
  // Replay the cards in the example through the engine. A different Solo
  // strategy can change later play without changing the decision on this page.
  function recordedPlay(label) {
    const seat = view.active_seats[0]
    const acting = see(seat)
    const card = acting.state.your_hand.find(c => name(c) === label)
    if (!card || !legal(acting).includes(card.id)) throw new Error(`${seat} cannot play ${label}`)
    return {action:'play_card', card_id:card.id}
  }
  function step() {
    const action = next ?? choose(see(view.active_seats[0]), ask)
    next = null
    return play(action)
  }
  function start(key, before = false) {
    const {seed, classic, bid, suit='hearts', call, seats=5, viewer:seat='You'} = scenes[key]
    viewer = seat
    const rules = tableSetup('pitch', {seatCount:seats, rules:classic ? {points_mode:'three'} : {}}).rules
    ask({kind:'pitch', seats:seatRoster('pitch', seats), rules:{...rules, seed}})
    view = see(viewer)
    const pass = {action:'pass'}
    for (let i = 1; i < seats - (bid ? 0 : 1); i++) play(pass)
    play({action:'bid', amount:bid ?? (classic ? 2 : 7)})
    if (!bid) play(pass)
    const trump = {action:'choose_trump', suit}
    if (seats === 5) trump.call_partner_rank = call ?? 'alone'
    next = null
    if (key === 'call') return view
    if (['eight','pickup','found'].includes(key)) next = trump
    else {
      play(trump)
      for (const card of scenes[key].plays ?? []) play(recordedPlay(card))
      if (scenes[key].handoff) next = recordedPlay(scenes[key].handoff)
      if (key === 'kitty') {
        play({action:'kitty_pass', to:'May'})
        next = {action:'kitty_pass', to:'You'}
      }
    }
    return before ? view : step()
  }
  return {
    start, step, see, get view() {return view},
    submit(action) { next = null; return play(action) },
    get mine() {return view.active_seats.includes(viewer)},
  }
}
