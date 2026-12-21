import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { engine, games } from './engine.mjs';
import { pitchDelay, soloTable } from './session.mjs';
import { gameCaption, tableSetup } from './setup.mjs';
import { choose } from './opponents.mjs';
import { cardName } from '../games/common.js';
import { face, pitchFan, nertsBack } from '../games/pitch-deck.js';
import { resolveGameRules, summarizeRules } from '../rules-ui.js';

const wasm = await readFile(new URL('../../site/solo/solo.wasm', import.meta.url));
const home = await readFile(new URL('../../site/index.html', import.meta.url), 'utf8');

test('the Pitch readout and the play button respect equal and ranked jokers, 10/13-point, and retired options', () => {
  const saved = { allow_call_joker: true, enable_cut_ritual: true, target_score: 62 };
  const four = resolveGameRules('pitch', saved, 4);
  const five = resolveGameRules('pitch', saved, 5);
  assert.equal(four.allow_call_joker, false);
  assert.equal(five.allow_call_joker, false);
  assert.equal(five.enable_cut_ritual, false);
  assert.doesNotMatch(summarizeRules('pitch', four, 4), /call a joker|Cut before dealing/);
  assert.match(summarizeRules('pitch', five, 5), /13-point to 62 · Two takes itself · Equal jokers · Bid to win/);
  const ten = resolveGameRules('pitch', { points_mode: 'ten', must_bid_to_win: false }, 5);
  assert.match(summarizeRules('pitch', ten, 5), /10-point to 52 .*First to 52/);
  const ranked = resolveGameRules('pitch', { ...saved, first_joker_high: false }, 5);
  assert.equal(ranked.allow_call_joker, false);
  for (const tier of ['high', 'low']) {
    const card = { kind: 'joker', joker: tier };
    assert.equal(cardName(card, five.first_joker_high), 'Joker');
    assert.equal(cardName(card, ranked.first_joker_high).toLowerCase(), tier + ' joker');
  }
});

test('the readout follows the rules of the current deal, including dependent choices', () => {
  assert.doesNotMatch(summarizeRules('cribbage'), /Muggins/);
  assert.match(summarizeRules('cribbage', { scoring_mode: 'count_aloud' }), /Muggins/);
  assert.match(summarizeRules('bridge'), /No takebacks/);
  assert.match(summarizeRules('bridge', { allow_undo_agreement: true }), /Table-agreed takebacks/);
  const tiles = { extra_high_value_tiles: 1, extra_z: 1, manual_count_aloud: true };
  assert.match(summarizeRules('tiles', tiles), /\+1 Q, \+2 Z, \+1 X · Count aloud/);
});

test('the home page offers every playable table', () => {
  assert.match(home, /href="#solo"[^>]*>[\s\S]*?Play solo/);
  const shelf = home.match(/<section id="solo"[^>]*>([\s\S]*?)<\/section>/)[1];
  const links = [...shelf.matchAll(/href="solo\/index\.html\?game=(\w+)"/g)].map(m => m[1]);
  assert.deepEqual(links.sort(), Object.keys(games).sort());
});

test('the two-trick introduction leads to a full game or the entire shelf', () => {
  const opening = home.match(/<section id="two-tricks"[^>]*>([\s\S]*?)<\/section>/)[1];
  assert.match(home, /href="#two-tricks"/);
  assert.match(opening, /id="cards"/);
  assert.match(opening, /id="replay"/);
  assert.match(opening, /href="solo\/index\.html\?game=pitch"/);
  assert.match(opening, /href="#solo"/);
});

test('the invitation fan follows the scoring cards and always ends in the house ace', () => {
  const ace = face({ face: { rank: 'ace', suit: 'hearts' } });
  for (const [mode, ranks] of [['thirteen', '33A'], ['ten', '3JA'], ['three', '2JA']]) {
    const fan = pitchFan(resolveGameRules('pitch', { points_mode: mode }, 5));
    const corners = [...fan.matchAll(/<text [^>]*>([2-9JKA])<\/text>/g)].map(m => m[1]);
    assert.equal(corners.filter((_, i) => i % 2 === 0).join(''), ranks);
    assert.ok(fan.endsWith(ace + '</span>'));
    assert.equal(fan.includes('paper diamonds'), mode !== 'three');
  }
});

test('multiple Nerts hands can contain identical faces with independent prints', () => {
  const fabrics = new Set();
  const ids = new Set();
  for (let index = 0; index < 8; index++) {
    const back = nertsBack(index);
    fabrics.add(back.replaceAll(/fch-print-\d+-/g, ''));
    for (const print of [back, face({ face: { rank: 'jack', suit: 'hearts' } })]) {
      const local = new Set([...print.matchAll(/id="([^"]+)"/g)].map(m => m[1]));
      for (const id of local) {
        assert.ok(!ids.has(id));
        ids.add(id);
      }
      for (const [, ref] of print.matchAll(/(?:href="#|url\(#)([\w-]+)/g)) assert.ok(local.has(ref));
    }
  }
  assert.equal(fabrics.size, 8);
});

test('the kitty belongs to its viewer and only an accepted first play burns the surplus', async () => {
  for (const lead of ['A♥', '9♥', '6♥']) {
    const ask = await engine(wasm);
    const rules = { ...tableSetup('pitch').rules, seed: 28 };
    let view = ask({ kind: 'pitch', seats: games.pitch.seats, rules });
    const move = action => { view = ask({ seat: view.active_seats[0], version: view.version, action }); };
    assert.equal(pitchDelay(view), 4200);
    for (let i = 0; i < 4; i++) {
      move({ action: 'pass' });
      assert.equal(pitchDelay(view), 1800);
    }
    move({ action: 'bid', amount: 7 });
    const auction = view.state;
    move({ action: 'choose_trump', suit: 'hearts', call_partner_rank: 'jack' });
    assert.equal(pitchDelay(view, auction), 10450);
    const { your_hand: hand, your_exchange: privateView } = view.state;
    assert.equal(hand.length, 8, 'All eight trumps must be in hand before choosing the lead');
    assert.deepEqual(privateView.burned_cards, []);
    assert.equal(privateView.kitty_cards.length, 9);
    const drawn = privateView.kitty_cards.filter(c => privateView.drawn_card_ids.includes(c.id));
    assert.deepEqual(drawn.map(c => cardName(c)).sort(), ['9♥', 'A♥', 'J♦']);
    const other = ask({ viewer: 'May' });
    assert.deepEqual(other.state.your_exchange.kitty_cards, []);
    assert.equal(other.state.hand_counts.You, 8);
    assert.equal(other.state.seat_exchange.You.burned_trumps, 0);
    assert.doesNotMatch(JSON.stringify(other.legal_actions), /burns_by_play/);
    const play = view.legal_actions.allowed.find(a => a.action === 'play_card');
    const id = hand.find(c => cardName(c) === lead).id;
    assert.ok(play.playable_card_ids.includes(id));
    const expected = lead === 'A♥' ? ['6♥','9♥'] : [lead === '9♥' ? '6♥' : '9♥', 'K♥'];
    assert.deepEqual(play.burns_by_play[id].map(i => cardName(hand.find(c => c.id === i))), expected);
    assert.throws(() => move({action:'play_card',card_id:999}));
    assert.deepEqual(ask({ viewer:'You' }).state.your_exchange.burned_cards, []);
    const beforePlay = view.state;
    move({action:'play_card',card_id:id});
    assert.equal(pitchDelay(view, beforePlay), 2600);
    assert.deepEqual(view.state.your_exchange.burned_cards.map(c => cardName(c)), expected);
    assert.equal(view.state.your_hand.length, 5);
    assert.equal(cardName(view.state.current_trick[0].card), lead);
    const peer = ask({ viewer:'May' }).state;
    assert.equal(peer.hand_counts.You, 5);
    assert.equal(peer.seat_exchange.You.burned_trumps, 2);
    assert.deepEqual(peer.your_exchange.burned_cards, []);
    assert.deepEqual(peer.your_exchange.drawn_trumps, []);
  }
});

test('the picker shows the actual solo seats and rules before a one-tap deal', () => {
  for (const [kind, game] of Object.entries(games)) {
    const setup = tableSetup(kind);
    assert.ok(gameCaption(kind, setup).startsWith(game.seats.length + ' players'));
  }
  const caption = (kind, rules, seatCount) => gameCaption(kind, tableSetup(kind, { rules, seatCount }));
  assert.equal(caption('pitch'), '5 players · 13-point to 52');
  assert.equal(caption('pitch', { points_mode: 'ten', target_score: 63 }, 4), '4 players · 10-point to 63');
  assert.equal(caption('pitch', { points_mode: 'three' }), '5 players · 4-point to 11');
  assert.equal(caption('bridge', { scoring_mode: 'rubber' }), '4 players · Rubber');
  assert.equal(caption('tiles', { extra_high_value_tiles: 2 }), '2 players · +2 each of Q, Z & X');
});

function finishHand(table, words, ask) {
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
      const action = choose(v, words, ask);
      assert.ok(action, v.summary);
      table.play(action);
    }
  }
  assert.fail(table.view.summary);
}

test('the Pitch shelf and the table use the same seats, points mode, and joker choices', async () => {
  const ask = await engine(wasm);
  const rules = { points_mode: 'ten', target_score: 62, allow_call_joker: true, enable_cut_ritual: true, seed: 42 };
  for (const seatCount of [5, 4]) {
    const setup = tableSetup('pitch', { seatCount, rules });
    assert.ok(!('seed' in setup.rules));
    const game = soloTable('pitch', ask, setup);
    assert.equal(game.seats.length, seatCount);
    assert.equal(game.view.state.rules.points_mode, 'ten');
    assert.equal(game.view.state.rules.target_score, 62);
    assert.equal(game.view.state.rules.call_partner, seatCount === 5);
    assert.equal(game.view.state.rules.allow_call_joker, false);
    finishHand(game);
  }
});

test('4-point Pitch deals six, bids 2–4 and plays all suits with Game across 4, 5, and 6 seats', async () => {
  const ask = await engine(wasm);
  for (const seatCount of [4, 5, 6]) {
    const setup = tableSetup('pitch', { seatCount, rules: {
      points_mode: 'three', deal_cards: 9, max_bid: 13, min_bid: 5, allow_moon: true,
      trump_only: true, award_game_point: false, enable_cut_ritual: true, allow_call_joker: true,
    } });
    if (seatCount !== 6) {
      assert.equal(summarizeRules('pitch', setup.rules), '4-point to 11 · Low takes itself · Bid to win');
    } else {
      assert.match(summarizeRules('pitch', setup.rules, 6), /4-point to 11 · Two teams of 3 .*Min bid 2/);
    }
    assert.deepEqual(tableSetup('pitch', JSON.parse(JSON.stringify(setup))), setup);
    const game = soloTable('pitch', ask, setup);
    const state = game.view.state;
    assert.equal(state.your_hand.length, 6);
    assert.equal(state.rules.target_score, 11);
    assert.equal(state.rules.call_partner, seatCount === 5);
    assert.equal(state.rules.award_game_point, true);
    assert.equal(state.rules.trump_only, false);
    assert.equal(state.rules.allow_moon, false);
    assert.equal(state.rules.allow_call_joker, false);
    assert.equal(state.rules.enable_cut_ritual, false);
    assert.deepEqual([state.rules.min_bid, state.rules.max_bid], [2, 4]);
    finishHand(game);
  }
});

test('six-handed Pitch supports 3 vs 3, 2 vs 2 vs 2, 9-each and 8+6 kitty, and custom min bid / stick dealer', async () => {
  const ask = await engine(wasm);
  const defaultSix = tableSetup('pitch', { seatCount: 6 });
  assert.equal(defaultSix.seatCount, 6);
  assert.equal(defaultSix.rules.six_player_teams, '3v3');
  assert.equal(defaultSix.rules.deal_cards, 9);
  assert.equal(defaultSix.rules.min_bid, 6);
  assert.equal(defaultSix.rules.stick_dealer, true);
  assert.equal(gameCaption('pitch', defaultSix), '6 players · 3 vs 3 · 13-point to 52');
  assert.match(summarizeRules('pitch', defaultSix.rules, 6), /Two teams of 3 · 9 each, no kitty .*Min bid 6 · Stick dealer/);

  const threePairs = tableSetup('pitch', {
    seatCount: 6,
    rules: { six_player_teams: '2v2v2', deal_cards: 8, stick_dealer: false },
  });
  assert.equal(threePairs.rules.six_player_teams, '2v2v2');
  assert.equal(threePairs.rules.deal_cards, 8);
  assert.equal(threePairs.rules.min_bid, 5);
  assert.equal(threePairs.rules.stick_dealer, false);
  assert.equal(gameCaption('pitch', threePairs), '6 players · 2 vs 2 vs 2 · 13-point to 52');
  assert.match(summarizeRules('pitch', threePairs.rules, 6), /Three teams of 2 · 8 each \+ 6 kitty .*Min bid 5 · All pass redeals/);

  for (const setup of [
    defaultSix,
    tableSetup('pitch', { seatCount: 6, rules: { six_player_teams: '3v3', deal_cards: 8 } }),
    threePairs,
  ]) {
    const game = soloTable('pitch', ask, setup);
    assert.equal(game.seats.length, 6);
    assert.equal(game.view.state.your_hand.length, setup.rules.deal_cards);
    assert.equal(game.view.state.stock_count, setup.rules.deal_cards === 8 ? 6 : 0);
    finishHand(game);
    const deltas = game.view.state.last_ledger.score_deltas;
    if (setup.rules.six_player_teams === '2v2v2') {
      assert.equal(deltas[game.seats[0]], deltas[game.seats[3]]);
      assert.equal(deltas[game.seats[1]], deltas[game.seats[4]]);
      assert.equal(deltas[game.seats[2]], deltas[game.seats[5]]);
    } else {
      assert.equal(deltas[game.seats[0]], deltas[game.seats[2]]);
      assert.equal(deltas[game.seats[0]], deltas[game.seats[4]]);
      assert.equal(deltas[game.seats[1]], deltas[game.seats[3]]);
      assert.equal(deltas[game.seats[1]], deltas[game.seats[5]]);
    }
  }
});

test('switching back to a trump-only deal retains the chosen target and clears classic settings', () => {
  const classic = resolveGameRules('pitch', { points_mode: 'three', target_score: 21, first_joker_high: false });
  for (const [mode, cap] of [['thirteen', 13], ['ten', 10]]) {
    const { rules } = tableSetup('pitch', { rules: { ...classic, points_mode: mode } });
    assert.equal(rules.target_score, 21);
    assert.equal(rules.award_game_point, false);
    assert.equal(rules.trump_only, true);
    assert.equal(rules.first_joker_high, false);
    assert.equal(rules.allow_moon, true);
    assert.deepEqual([rules.deal_cards, rules.keep_cards, rules.min_bid, rules.max_bid], [9, 6, 5, cap]);
  }
});

test('a short Cribbage game with Muggins lets each side count and check the show', async () => {
  const ask = await engine(wasm);
  const rules = { target_score: 61, scoring_mode: 'count_aloud' };
  const game = soloTable('cribbage', ask, tableSetup('cribbage', { rules }));
  assert.equal(game.view.state.rules.target_score, 61);
  finishHand(game, null, ask);
  assert.equal(game.view.state.scored_shows.length, 3);
  for (const show of game.view.state.scored_shows) {
    assert.equal(show.awarded_points, show.claimed_points);
    assert.equal(show.muggins_points, 0);
  }
});

test('Tiles adds six letters and lets players check words and write a running score', async () => {
  const ask = await engine(wasm);
  const rules = { extra_high_value_tiles: 2, manual_count_aloud: true, auto_challenge_all_words: false };
  const game = soloTable('tiles', ask, tableSetup('tiles', { rules }));
  assert.equal(game.view.state.bag_count, 92);
  const placements = game.view.state.my_rack.slice(0, 2).map((tile, i) => ({
    tile_id: tile.id, row: 7, col: 7 + i, assigned_letter: tile.letter ? undefined : 'A',
  }));
  game.play({ action: 'play_tiles', placements });
  assert.ok(game.view.legal_actions.can_record_score);
  const words = game.view.state.pending_challenge.words.map(entry => entry.word);
  const accepted = ask({ check_words: words });
  const { move_number, seat } = game.view.state.score_history[0];
  game.play({ action: 'record_score', move_number, total: 42 });
  assert.equal(game.view.scores[seat], 42);
  assert.ok(game.step());
  assert.equal(game.view.state.pending_challenge, null);
  assert.equal(game.view.scores[seat], accepted ? 42 : 0);
});

test('practice scoring and deck choices reach the three remaining engines', async () => {
  const ask = await engine(wasm);
  const nerts = soloTable('nerts', ask, { rules: { flip_count: 1, nerts_pile_size: 10 } });
  nerts.play({ action: 'flip_stock' });
  assert.equal(nerts.view.state.players[0].waste_count, 1);
  const green = soloTable('rolling_green', ask, { rules: { deck_count: 5, hand_size: 6 } });
  green.play({ action: 'quick_wash' });
  green.play({ action: 'start_deal' });
  assert.equal(green.view.state.your_hand.length, 6);
  const bridge = soloTable('bridge', ask, { rules: { scoring_mode: 'rubber', allow_undo_agreement: true } });
  assert.equal(bridge.view.state.rules.scoring_mode, 'rubber');
  assert.equal(bridge.view.state.rules.allow_undo_agreement, false);
  const house = ask({ kind: 'bridge', seats: games.bridge.seats, rules: { allow_undo_agreement: true } });
  assert.equal(house.state.rules.allow_undo_agreement, true);
});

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
