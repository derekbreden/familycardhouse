import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {pitchActivity} from '../../../../web/games/pitch-table.js'
import {cost, faceNamed, label, practice, plays, wasm} from './deals.mjs'

const bytes = readFileSync(wasm)
const burns = (view, name) => cost(view,faceNamed(view,name).id)?.cards.map(label)

test('every legal lead agrees with the eventual private burn, even for matching jokers', async () => {
  const game = await practice(bytes)
  for (const deal of ['eight','king','points']) {
    const ids = plays(game.start(deal)).playable_card_ids
    assert.equal(ids.length,{eight:8,king:6,points:7}[deal])
    for (const id of ids) {
      const v = game.start(deal)
      const predicted = cost(v,id)
      assert.deepEqual(v.state.your_exchange.burned_cards,[])
      assert.doesNotMatch(JSON.stringify(game.see('May').legal_actions),/burns_by_play/)
      const after = game.move({action:'play_card',card_id:id}).state
      assert.equal(after.current_trick[0].card.id,id)
      assert.deepEqual(after.your_exchange.burned_cards,predicted.cards)
      assert.equal(after.your_hand.length,5)
      const peer = game.see('May').state
      assert.equal(peer.seat_exchange.You.burned_trumps,predicted.cards.length)
      assert.deepEqual(peer.your_exchange.burned_cards,[])
      if (deal === 'king') assert.deepEqual(predicted.cards.map(label),['K♥'])
    }
  }
})

test('a fresh draw, a playable lead and a forced burn are different facts',async () => {
  const game = await practice(bytes)
  const v = game.start('eight')
  assert.deepEqual(v.state.your_exchange.kitty_cards.map(label),['4♣','J♦','6♦','K♠','9♥','3♣','4♦','7♦','A♥'])
  assert.deepEqual(burns(v,'A♥'),['6♥','9♥'])
  assert.deepEqual(burns(v,'6♥'),['9♥','K♥'])
  assert.deepEqual(burns(v,'9♥'),['6♥','K♥'])
  const forced = game.start('king')
  const king = faceNamed(forced,'K♥')
  assert.ok(forced.state.your_exchange.drawn_card_ids.includes(king.id))
  assert.equal(cost(forced,king.id),null)
})

test('one-point and three-point burns remove exactly that much from the full ledger',async () => {
  const game = await practice(bytes)
  for (const [lead,out,total] of [['A♥','2♥',12],['2♥','3♥',10]]) {
    const initial = game.start('points')
    const card_id = faceNamed(initial,lead).id
    assert.deepEqual(burns(initial,lead),[out])
    assert.equal(cost(initial,card_id).points,13-total)
    let v = game.move({action:'play_card',card_id})
    for (let i = 0; v.phase === 'play' && i < 30; i++) {
      const turn = game.see(v.active_seats[0])
      v = game.move({action:'play_card',card_id:plays(turn).playable_card_ids[0]})
    }
    assert.equal(v.phase,'hand_summary')
    assert.equal(v.state.last_ledger.total_awarded_points,total)
  }
})

test('a return between full hands is observable with no turn of a card',async () => {
  const game = await practice(bytes)
  const start = game.start('return').state
  assert.equal(start.kitty.remaining,13)
  assert.equal(start.seat_exchange.You.kept_initial,4)
  const may = game.move({action:'kitty_pass',to:'May'}).state
  assert.equal(may.kitty.holder,'May')
  assert.equal(may.hand_counts.May,6)
  assert.equal(may.seat_exchange.May.kitty_cards_looked,12)
  const you = game.move({action:'kitty_pass',to:'You'})
  assert.deepEqual(you.state.hand_counts,may.hand_counts)
  assert.equal(you.state.kitty.remaining,1)
  assert.equal(you.state.kitty.holder,'You')
  const activity = pitchActivity(may,you)
  assert.equal(activity.turned,0)
  assert.deepEqual(activity.pass,{kind:'kitty_pass',from:'May',to:'You',kitty_remaining:1})
  assert.deepEqual(may.your_exchange, you.state.your_exchange)
})

test('the same last card puts May in, gives Jo a third or leaves You with a surplus',async () => {
  const game = await practice(bytes)
  for (const [to,counts] of [['You',[7,0,2]],['May',[6,1,2]],['Jo',[6,0,3]]]) {
    const v = game.start('last')
    const pass = v.legal_actions.allowed.find(a=>a.action === 'kitty_pass')
    assert.deepEqual(pass.targets,[{seat:'May',hand_count:0},{seat:'Jo',hand_count:2}])
    assert.equal(label(v.state.your_exchange.kitty_cards.at(-1)),'9♠')
    assert.equal(v.state.kitty.remaining,1)
    const after = game.move(to === 'You' ? {action:'kitty_draw'} : {action:'kitty_pass',to})
    assert.equal(after.phase,'play')
    assert.equal(after.state.kitty.remaining,0)
    assert.deepEqual(['You','May','Jo'].map(seat=>after.state.hand_counts[seat]),counts)
    for (const seat of ['You','May','Jo','Frank']) {
      const privateDraw = game.see(seat).state.your_exchange.kitty_cards.map(label)
      assert.equal(privateDraw.includes('3♥'),seat === to)
    }
    if (to === 'You') assert.deepEqual(burns(after,'A♥'),['8♥'])
  }
})
