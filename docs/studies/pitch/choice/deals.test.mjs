import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {scenes, source, deal, legal, name} from './deals.mjs'

const bytes = readFileSync(source)
const cards = view => view.state.your_hand.map(name)
const byId = (view, ids) => ids.map(id => name(view.state.your_hand.find(card => card.id === id)))
const plays = view => byId(view,legal(view))

test('the bid of seven and the call for J♥ do not invite a play from the nine', async () => {
  const game = await deal(bytes)
  const call = game.start('call')
  assert.equal(call.state.auction.high_bid,7)
  assert.deepEqual(cards(call).sort(),['K♥','Joker','6♥','3♥','2♥','8♠','4♠','8♦','5♦'].sort())
  assert.equal(game.mine,true)
  assert.deepEqual(legal(call),[])
  const lead = game.submit({action:'choose_trump',suit:'hearts',call_partner_rank:'jack'})
  assert.deepEqual(lead,game.start('pickup'))
  assert.equal(lead.state.called_partner_label,'J♥')
  assert.deepEqual(plays(lead).sort(),['A♥','K♥','J♦','Joker','3♥','2♥'].sort())
})

test('the last card in the kitty is the call, so only the jack can lead', async () => {
  const game = await deal(bytes)
  const before = game.start('found',true)
  assert.equal(before.phase,'choose_trump_and_partner')
  const hand = game.step()
  assert.equal(name(hand.state.your_exchange.kitty_cards.at(-1)), 'J♥')
  assert.equal(hand.state.going_alone,true)
  assert.equal(game.see('May').state.going_alone,false)
  assert.deepEqual(plays(hand),['J♥'])
  const ace = hand.state.your_hand.find(card => name(card) === 'A♥')
  assert.throws(() => game.submit({action:'play_card',card_id:ace.id}), /called card/)
  assert.deepEqual(game.see('You'),hand)
  game.submit({action:'play_card',card_id:legal(hand)[0]})
  assert.equal(game.see('May').state.going_alone,true)
})

test('a reply changes what can be touched even when every face stays in place', async () => {
  const game = await deal(bytes)
  for (const [scene, lead, replies] of [
    ['one','7♥',['A♥']], ['pair','A♣',['8♣','3♣']], ['last','4♦',['10♠']],
    ['six','A♥',['J♦','Joker','10♥','9♥','4♥','2♥']], ['twins','A♥',['7♥','9♥','Joker','6♥','Joker']],
  ]) {
    const before = game.start(scene,true)
    assert.deepEqual(before.active_seats,['Jo'])
    assert.deepEqual(legal(before),[])
    const after = game.step()
    assert.equal(game.mine,true)
    assert.equal(name(after.state.current_trick.at(-1).card),lead)
    assert.deepEqual(before.state.your_hand,after.state.your_hand)
    assert.deepEqual(plays(after).sort(),replies.sort())
    assert.equal(new Set(legal(after)).size,replies.length)
    assert.deepEqual(after,game.start(scene))
  }
})

test('the last ten stays in hand as Jo follows Frank, then can be played', async () => {
  const game = await deal(bytes)
  const trick = view => view.state.current_trick.map(({seat,card}) => [seat,name(card)])
  const before = game.start('last',true)
  assert.deepEqual(trick(before),[['Frank','6♠']])
  assert.deepEqual(cards(before),['10♠'])
  assert.deepEqual(legal(before),[])
  const ten = before.state.your_hand[0].id
  const after = game.step()
  assert.deepEqual(trick(after),[['Frank','6♠'],['Jo','4♦']])
  assert.deepEqual(legal(after),[ten])
  const played = game.submit({action:'play_card',card_id:ten})
  assert.deepEqual(trick(played).at(-1),['You','10♠'])
  assert.deepEqual(cards(played),[])
})

test('changing a call replaces the example and each legal reply stays playable', async () => {
  const game = await deal(bytes)
  game.start('pickup',true)
  const lead = game.submit({action:'choose_trump',suit:'hearts',call_partner_rank:'queen'})
  assert.equal(lead.state.called_partner_label,'Q♥')
  assert.equal(game.step().state.current_trick.length,1)
  for (const card_id of legal(game.start('six'))) {
    game.start('six')
    const reply = game.submit({action:'play_card',card_id})
    assert.equal(reply.state.current_trick.at(-1).card.id,card_id)
    assert.deepEqual(reply.active_seats,['Grandpa'])
  }
})

test('four new diamonds by role, two unavailable, and one public stack opposite', async () => {
  const game = await deal(bytes)
  const start = game.start('eight')
  const exchange = start.state.your_exchange
  assert.deepEqual(byId(start,exchange.drawn_card_ids).sort(),['7♦','5♦','4♦','J♥'].sort())
  assert.deepEqual(byId(start,exchange.set_aside_card_ids),['4♦','5♦'])
  assert.deepEqual(plays(start).sort(),['A♦','K♦','Q♦','J♥','7♦','6♦'].sort())
  for (const card_id of legal(start)) {
    game.start('eight')
    const after = game.submit({action:'play_card',card_id})
    assert.deepEqual(after.state.current_trick[0].burned_cards.map(name),['4♦','5♦'])
    assert.equal(cards(after).length,5)
    assert.deepEqual(legal(after),[])
  }
  const waiting = game.start('catch',true)
  assert.deepEqual(legal(waiting),[])
  const response = game.step()
  assert.equal(name(response.state.current_trick[0].card),'A♦')
  assert.deepEqual(response.state.current_trick[0].burned_cards.map(name),['4♦','5♦'])
  assert.deepEqual(plays(response).sort(),['2♦','3♥'])
})

test('receiving the last kitty card gives a choice outside the hand', async () => {
  const game = await deal(bytes)
  const before = game.start('kitty',true)
  const look = game.step()
  assert.equal(before.state.kitty.holder,'May')
  assert.equal(look.state.kitty.holder,'You')
  assert.equal(look.state.kitty.remaining,1)
  assert.deepEqual(legal(look),[])
  assert.ok(look.legal_actions.allowed.some(a => a.action === 'kitty_draw'))
  assert.equal(legal(game.submit({action:'kitty_draw'})).length,6)
})

test('all starting positions continue through scoring with the Solo players', async () => {
  const game = await deal(bytes)
  for (const key of Object.keys(scenes)) {
    let view = game.start(key)
    for (let i = 0; i < 50 && view.phase !== 'hand_summary'; i++) view = game.step()
    assert.equal(view.phase,'hand_summary',key)
    assert.equal(view.state.ledger_history.length,1)
  }
})
