import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { engine, games } from './engine.mjs';
import { soloTable } from './session.mjs';
import { choose } from './opponents.mjs';

const wasm = await readFile(new URL('../../site/solo/solo.wasm', import.meta.url));
const home = await readFile(new URL('../../site/index.html', import.meta.url), 'utf8');

test('the home page offers every playable table', () => {
  assert.match(home, /href="#solo"[^>]*>[\s\S]*?Play solo/);
  const links = [...home.matchAll(/href="solo\/index\.html\?game=(\w+)"/g)].map(m => m[1]);
  assert.deepEqual(links.sort(), Object.keys(games).sort());
});

function finishHand(table, words) {
  for (let i = 0; i < 300; i++) {
    const v = table.view;
    if (v.finished || v.phase === 'hand_summary') {
      assert.equal(table.delay, null);
      assert.equal(table.step(), false);
      return;
    }
    if (table.delay != null) {
      assert.ok(table.step(), v.summary);
    } else {
      assert.ok(v.active_seats.includes('You'), v.summary);
      const action = choose(v, words);
      assert.ok(action, v.summary);
      table.play(action);
    }
  }
  assert.fail(table.view.summary);
}

for (const kind of ['pitch', 'bridge', 'cribbage', 'tiles']) {
  test(kind + ' waits for you, reaches scoring and only deals again on request', async () => {
    const ask = await engine(wasm);
    const table = soloTable(kind, ask);
    const words = kind === 'tiles' && ask({ max_len: 5 }).map(w => w.toUpperCase());
    const start = table.view;
    finishHand(table, words);
    if (kind === 'tiles') {
      assert.ok(table.view.finished);
      assert.ok(Object.values(table.view.scores).some(x => x > 0));
      return;
    }
    const ending = table.view;
    if (kind !== 'cribbage') {
      table.deal(true);
      assert.deepEqual(table.view, start);
      finishHand(table);
      assert.deepEqual(table.view.scores, ending.scores);
    }
    const { scores } = table.view;
    table.play({ action: 'next_hand' });
    const next = table.view;
    assert.deepEqual(next.scores, scores);
    assert.equal(next.state.hand_number ?? next.state.deal_number, 2);
    if (kind !== 'cribbage') {
      table.step();
      table.deal(true);
      assert.deepEqual(table.view, next);
    }
  });
}

test('a stale play cannot apply to another turn', async () => {
  const ask = await engine(wasm);
  const table = soloTable('pitch', ask);
  const { version, active_seats: [seat] } = table.view;
  table.step();
  assert.throws(() => ask({ seat, version, action: { action: 'pass' } }));
  assert.deepEqual(ask({ viewer: 'You' }), table.view);
});

test('turn-based and simultaneous games keep separate clocks', async () => {
  const green = soloTable('rolling_green', await engine(wasm));
  assert.equal(green.delay, null);
  assert.equal(green.step(), false);
  green.play({ action: 'quick_wash' });
  green.play({ action: 'start_deal' });
  assert.ok(green.step());
  green.play({ action: 'end_round' });
  assert.equal(green.delay, null);
  assert.equal(green.step(), false);
  green.play({ action: 'next_wash' });
  assert.equal(green.view.phase, 'wash');
  const nerts = soloTable('nerts', await engine(wasm));
  nerts.play({ action: 'flip_stock' });
  for (let n = 0; n < 20; n++) assert.ok(nerts.step());
  assert.equal(nerts.view.state.players[0].waste_count, 3);
});

test('settled 13-point Pitch defaults and 4-player kitty flow run cleanly in WASM', async () => {
  const ask = await engine(wasm);
  const seats = ['You', 'Grandpa', 'May', 'Frank'];
  let view = ask({ kind: 'pitch', seats });
  assert.equal(view.state.rules.first_joker_high, true);
  assert.equal(view.state.rules.allow_call_joker, false);
  assert.equal(view.state.rules.low_to_captor, false);
  assert.equal(view.state.rules.must_bid_to_win, true);
  assert.equal(view.state.rules.auto_discard, true);
  let sawKitty = false;
  for (let i = 0; i < 200 && view.phase !== 'hand_summary'; i++) {
    if (view.phase === 'kitty') sawKitty = true;
    const seat = view.active_seats[0];
    const seatView = ask({ viewer: seat });
    const action = choose(seatView);
    assert.ok(action, `no action for ${seat} in ${seatView.phase}`);
    view = ask({ seat, version: seatView.version, action });
  }
  assert.equal(view.phase, 'hand_summary');
  assert.equal(view.state.stock_count, 0);
  assert.ok(sawKitty || view.state.exchange_log.some(e => e.kind === 'kitty_auto_fill'));
  const low = view.state.last_ledger.awards.find(a => a.category === 'low');
  if (low?.played_by) assert.equal(low.won_by, low.played_by);
});
