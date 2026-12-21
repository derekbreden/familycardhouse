import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { cardName } from '../games/common.js';
import { pitchScoreSides } from '../games/pitch.js';
import { engine } from './engine.mjs';
import { choose } from './opponents.mjs';
import { tableSetup } from './setup.mjs';

const wasm = await readFile(new URL('../../site/solo/solo.wasm', import.meta.url));
const name = card => card.face.kind === 'joker' ? 'joker' : cardName(card, true);

async function deal(seed, seats = ['Grandpa', 'May', 'Frank', 'Jo', 'You'], bidder = 'You') {
  const ask = await engine(wasm);
  const rules = { ...tableSetup('pitch', {seatCount: 5}).rules, seed };
  let view = ask({kind: 'pitch', seats, rules});
  const turn = () => view.active_seats[0];
  const see = (viewer = turn()) => ask({viewer});
  function move(action) {
    view = ask({seat: turn(), version: view.version, action});
  }
  function play(...cards) {
    for (const rank of cards) {
      if (rank === 'out') {
        assert.equal(choose(see()).action, 'announce_out');
        move({action: 'announce_out'});
      } else {
        const card = see().state.your_hand.find(c => name(c) === rank);
        assert.ok(card, turn() + ' must hold ' + rank);
        move({action: 'play_card', card_id: card.id});
      }
    }
  }
  for (let i = 0; i < seats.length; i++) {
    move(turn() === bidder ? {action: 'bid', amount: 7} : {action: 'pass'});
  }
  move({action: 'choose_trump', suit: 'hearts', call_partner_rank: 'jack'});
  return {turn, see, move, play, seats};
}

test('the bidder who finds the called jack has only one legal lead', async () => {
  const {see, play} = await deal(64);
  const before = see();
  const jack = before.state.your_hand.find(c => name(c) === 'J♥');
  assert.deepEqual(before.legal_actions.allowed[0].playable_card_ids, [jack.id]);
  assert.throws(() => play('8♥'));
  assert.deepEqual(see(), before);
  play('J♥');
});

test('the homepage offers two real endings to the same five-handed deal', async () => {
  for (const take of [false, true]) {
    const {see, play} = await deal(4459710, ['Jo', 'Frank', 'You', 'Grandpa', 'May'], 'Grandpa');
    play('2♥', '8♥', 'joker', '5♥', 'J♥');
    play('joker', 'J♦', '6♥', '3♦', '7♥');
    play('K♥', '10♥', 'out', '9♥');
    assert.equal(see().seat, 'You');
    assert.deepEqual(see().state.current_trick.map(p => p.seat), ['Grandpa', 'May', 'Frank']);
    if (take) play('A♥', '4♥', '3♥', 'out', 'Q♥', 'out');
    else play('4♥', '3♥', 'out', 'Q♥', 'A♥', 'out', 'out');
    const {completed_tricks, last_ledger} = see('You').state;
    assert.deepEqual(completed_tricks.slice(-2).map(t => t.winner),
      take ? ['You', 'Frank'] : ['Grandpa', 'You']);
    assert.equal(last_ledger.bidding_team_points, take ? 10 : 13);
  }
});

test('showing an off ace leaves the same seven and six as declaring directly', async () => {
  let direct;
  for (const show of [false, true]) {
    const {seats, play, see, turn, move} = await deal(11393515);
    for (const seat of seats) {
      assert.deepEqual(Object.values(see(seat).state.hand_counts), Array(5).fill(6));
    }
    play('J♦', 'A♥');
    assert.throws(() => play('5♥'));
    play('J♥', '2♥', 'joker');
    play('4♥', 'joker', '3♦', 'out', 'Q♥');
    play('6♥', '10♥', '5♥', 'out');
    assert.equal(turn(), 'Grandpa');
    const before = see('You').state;
    assert.equal(before.hand_counts.Grandpa, 3);
    assert.equal(before.showing_off, null);
    assert.deepEqual(before.out_hands.map(p => p.seat), ['Jo','Frank']);
    const ace = see().state.your_hand.find(c => name(c) === 'A♦');
    assert.throws(() => play('A♦'));
    if (show) {
      move({action: 'show_off_card', card_id: ace.id});
      assert.equal(turn(), 'Grandpa');
      for (const seat of seats) {
        const {state} = see(seat);
        assert.equal(state.hand_counts.Grandpa, 3);
        assert.deepEqual(state.showing_off, {seat: 'Grandpa', card: ace});
        assert.deepEqual(state.completed_tricks, before.completed_tricks);
      }
    }
    play('out');
    const {state, phase} = see('You');
    assert.equal(phase, 'hand_summary');
    assert.deepEqual(state.laid_hands.map(h => h.seat), ['May', 'You']);
    assert.equal(state.out_hands.at(-1).seat, 'Grandpa');
    const [bid, defenders] = pitchScoreSides(state);
    assert.deepEqual(bid.awards.map(a => a.points), [3, 3, 1]);
    assert.equal(defenders.points, 6);
    assert.equal(defenders.awards.find(a => a.label === 'Low').won_by, 'Frank');
    assert.ok(!state.last_ledger.awards.some(a => a.card?.id === ace.id));
    if (show) assert.deepEqual(state.last_ledger, direct);
    else direct = state.last_ledger;
  }
});
