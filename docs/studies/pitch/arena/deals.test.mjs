import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {pitchActivity} from '../../../../web/games/pitch-table.js'
import {label, pointsLost, practice, setAside, wasm} from './deals.mjs'

const bytes = readFileSync(wasm)
const leads = view => view.legal_actions.allowed.find(a => a.action === 'play_card').playable_card_ids
const names = (view, ids) => ids.map(id => label(view.state.your_hand.find(card => card.id === id))).sort()

test('four draws join four held diamonds, with only six leads available', async () => {
  const game = await practice(bytes)
  const v = game.start('eight')
  assert.equal(v.state.auction.high_bid, 10)
  assert.equal(v.state.trump, 'diamonds')
  assert.deepEqual(v.state.hand_counts, {You:8, Grandpa:6, May:6, Frank:6, Jo:6})
  assert.equal(v.state.called_partner_label, 'J♦')
  assert.ok(game.see('Jo').state.your_hand.map(label).includes('J♦'))
  assert.deepEqual(names(v, v.state.your_exchange.drawn_card_ids), ['J♥','7♦','5♦','4♦'].sort())
  assert.deepEqual(names(v, leads(v)), ['A♦','K♦','Q♦','J♥','7♦','6♦'].sort())
  assert.deepEqual(setAside(v).map(label), ['4♦','5♦'])
})

test('set-aside cards stay in hand until any legal lead makes them public under that card', async () => {
  const game = await practice(bytes)
  for (const [deal, expected] of Object.entries({eight:['4♦','5♦'], king:['K♥'], points:['2♥'], three:['3♦']})) {
    const v = game.start(deal)
    const burns = setAside(v)
    const peers = v.state.seats.filter(id => id !== v.seat)
    assert.deepEqual(burns.map(label), expected)
    assert.equal(leads(v).length, 6)
    assert.equal(v.state.hand_counts.You, 6 + burns.length)
    assert.deepEqual(v.state.your_exchange.burned_cards, [])
    for (const seat of peers) {
      const peer = game.see(seat).state
      assert.deepEqual(peer.current_trick, [])
      assert.deepEqual(peer.your_exchange.set_aside_card_ids, [])
      assert.deepEqual(peer.your_exchange.burned_cards, [])
      assert.equal(peer.hand_counts.You, v.state.your_hand.length)
    }
    for (const card of burns) {
      assert.ok(!leads(v).includes(card.id))
      assert.throws(() => game.move({action:'play_card', card_id:card.id}), /set aside/)
      assert.deepEqual(game.see('You'), v)
    }
    for (const id of leads(v)) {
      game.start(deal)
      const next = game.move({action:'play_card', card_id:id})
      assert.equal(next.state.your_hand.length, 5)
      assert.deepEqual(setAside(next), [])
      assert.deepEqual(next.state.your_exchange.burned_cards, burns)
      const card = v.state.your_hand.find(c => c.id === id)
      for (const seat of v.state.seats) {
        const state = game.see(seat).state
        assert.deepEqual(state.current_trick, [{seat:'You', card, burned_cards:burns}])
        assert.equal(state.hand_counts.You, 5)
        assert.equal(state.seat_exchange.You.burned_trumps, burns.length)
        if (seat !== 'You') assert.deepEqual(state.your_exchange.burned_cards, [])
      }
    }
  }
})

test('the same six leads in two different hands leave twelve and ten points respectively', async () => {
  const game = await practice(bytes)
  const ids = leads(game.start('points')).sort()
  assert.deepEqual(leads(game.start('three')).sort(), ids)
  for (const [deal, total] of [['points', 12], ['three', 10]]) {
    for (const card_id of ids) {
      const initial = game.start(deal)
      const burns = setAside(initial)
      assert.equal(pointsLost(initial, burns), 13 - total)
      let v = game.move({action:'play_card', card_id})
      for (let i = 0; v.phase === 'play' && i < 30; i++) {
        const turn = game.see(v.active_seats[0])
        const out = turn.legal_actions.allowed.find(a => a.action === 'announce_out')
        v = game.move(out ?? {action:'play_card', card_id:leads(turn)[0]})
      }
      assert.equal(v.phase, 'hand_summary')
      assert.equal(v.state.last_ledger.total_awarded_points, total)
      const firstPlay = game.see('May').state.completed_tricks[0].plays[0]
      assert.equal(firstPlay.card.id, card_id)
      assert.deepEqual(firstPlay.burned_cards, burns)
    }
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
    if (to === 'You') assert.deepEqual(setAside(after).map(label), ['8♥'])
  }
})
