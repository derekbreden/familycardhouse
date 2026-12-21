import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { engine } from './engine.mjs';
import { choose } from './opponents.mjs';
import { soloTable } from './session.mjs';
import { tableSetup } from './setup.mjs';
import { pitchScoreSides } from '../games/pitch.js';

const ask = await engine(await readFile(new URL('../../site/solo/solo.wasm', import.meta.url)));

function hand(seatCount, seed, options, number = 1) {
  const { rules } = tableSetup('pitch', { seatCount, rules: options });
  const table = soloTable('pitch', ask, { seatCount, rules: { ...rules, seed } });
  for (let i = 0; i < 300; i++) {
    const view = table.view;
    if (view.phase === 'hand_summary') {
      if (view.state.hand_number === number) return view.state;
      table.play({ action: 'next_hand' });
    } else if (view.active_seats.includes('You')) {
      table.play(choose(view, null, ask));
    } else {
      assert.ok(table.step(), view.summary);
    }
  }
  assert.fail('No hand summary');
}

test('the Pitch tally accounts for each awarded point once, including Low and three different pairs', () => {
  for (const count of [4, 5, 6]) {
    for (const mode of ['thirteen', 'ten', 'three']) {
      for (const capture of [true, false]) {
        const state = hand(count, 110, {
          points_mode: mode, low_to_captor: capture, six_player_teams: '2v2v2',
        });
        const [bidders, ...defenders] = pitchScoreSides(state);
        const ledger = state.last_ledger;
        assert.equal(defenders.length, count === 6 ? 2 : 1);
        assert.equal(bidders.points, ledger.bidding_team_points);
        assert.equal(defenders.reduce((sum, side) => sum + side.points, 0), ledger.defending_team_points);
        for (const side of defenders) {
          for (const id of side.members) assert.equal(side.points, ledger.score_deltas[id]);
        }
        for (const side of [bidders, ...defenders]) {
          for (const award of side.awards) {
            assert.ok(side.members.includes(award.won_by));
            if (award.category === 'game') {
              for (const other of [bidders, ...defenders]) if (other !== side) assert.ok(other.pips < side.pips);
            }
          }
        }
      }
    }
  }
});

test('an unclaimed Low stays out of the count, including when a side earned nothing', () => {
  const state = hand(5, 111, {}, 3);
  const low = state.last_ledger.awards.find(a => a.category === 'low');
  assert.equal(low.won_by, null);
  const groups = pitchScoreSides(state);
  assert.deepEqual(groups.map(side => side.points), [12, 0]);
  assert.ok(groups.every(side => !side.awards.includes(low)));
});

test('one physical Jack can score High and Jack while tied pip counts leave Game unclaimed', () => {
  const jackHand = hand(5, 104, { points_mode: 'three' }, 1);
  const jackSide = pitchScoreSides(jackHand).find(side =>
    side.marks.some(group => group.map(a => a.category).join(',') === 'high,jack')
  );
  assert.ok(jackSide, 'expected one physical Jack to combine High and Jack');
  assert.ok(jackSide.points >= 2);

  const tiedHand = hand(5, 14, { points_mode: 'three' }, 2);
  const [bid, defense] = pitchScoreSides(tiedHand);
  assert.equal(bid.pips, defense.pips);
  assert.equal(tiedHand.last_ledger.awards.find(a => a.category === 'game').won_by, null);
});
