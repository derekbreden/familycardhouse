import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { allowed, caption } from "./deal.mjs";
import { deal42, recording } from "./deal42.mjs";

const bytes = await readFile(new URL("target/pitch_study.wasm", import.meta.url));
const plays = (trick) => trick.plays.map((p) => [p.seat, caption(p.card)]);

test("the same seventeen cards and winners can make or set a seven bid", async () => {
  const first = await recording(bytes, false);
  const second = await recording(bytes, true);
  assert.deepEqual(first.slice(0, 5), second.slice(0, 5));
  const [a, b] = [first, second].map((r) => r.at(-1).state);
  assert.equal(a.rules.trump_only, true);
  const all = a.completed_tricks.flatMap(plays);
  const other = b.completed_tricks.flatMap(plays);
  assert.equal(all.length, 17);
  assert.deepEqual(
    all.filter((p, i) => p[1] !== other[i][1]),
    [
      ["Jo", "3♥"],
      ["Jo", "9♥"],
    ],
  );
  [other[4], other[9]] = [other[9], other[4]];
  assert.deepEqual(all, other);
  for (const state of [a, b]) {
    assert.deepEqual(
      state.completed_tricks.map((t) => [t.winner, t.plays.length]),
      [
        ["You", 5],
        ["May", 5],
        ["You", 4],
        ["You", 3],
      ],
    );
    const ledger = state.last_ledger;
    assert.equal(ledger.partner, "Grandpa");
    assert.equal(ledger.total_awarded_points, 13);
    for (const award of ledger.awards) {
      const trick = state.completed_tricks.find((t) => t.plays.some((p) => p.card.id === award.card.id));
      const expectedWinner =
        award.category === "low" && !state.rules.low_to_captor ? award.played_by : trick.winner;
      assert.equal(award.won_by, expectedWinner);
      assert.equal(award.played_by, trick.plays.find((p) => p.card.id === award.card.id).seat);
    }
  }
  assert.deepEqual(
    [a, b].map((s) => {
      const l = s.last_ledger;
      return [
        l.bidding_team_points,
        l.bid_made,
        l.score_deltas.You,
        l.awards.find((a) => a.category === "three").won_by,
      ];
    }),
    [
      [8, true, 8, "You"],
      [5, false, -7, "May"],
    ],
  );
});

test("each of the five chairs sees each new play once, including the last one", async () => {
  const { game, play } = await deal42(bytes);
  let previous = [];
  let declarations = 0;
  for (let step = 0; step <= 20; step++) {
    const s = game.view.state;
    const publicCards = s.completed_tricks.flatMap((t) => t.plays).concat(s.current_trick);
    const n = step - s.out_hands.length;
    assert.equal(publicCards.length, n);
    assert.equal(new Set(publicCards.map((p) => p.card.id)).size, n);
    assert.deepEqual(publicCards.slice(0, previous.length), previous);
    assert.equal(publicCards.length - previous.length, s.out_hands.length > declarations ? 0 : Number(step > 0));
    previous = publicCards;
    declarations = s.out_hands.length;
    assert.equal(s.partner_seat, n < 2 ? null : "Grandpa");
    if (step === 1) {
      const holder = game.look("Grandpa");
      const jack = holder.state.your_hand.find(c => caption(c) === "J♦");
      assert.deepEqual(allowed(holder, "play_card").playable_card_ids, [jack.id]);
    }
    if (step === 14) {
      assert.equal(s.hand_counts.Grandpa, 4);
      assert.deepEqual(s.out_hands, []);
    }
    if (step === 19) {
      assert.equal(s.hand_counts.You, 2);
      assert.deepEqual(allowed(game.view, "show_off_card").card_ids,
        s.your_hand.filter(c => caption(c) === "A♠").map(c => c.id));
    }
    for (const seat of s.seats) {
      const v = game.look(seat);
      assert.deepEqual(v.state.completed_tricks, s.completed_tricks);
      assert.equal(v.state.last_ledger != null, step === 20);
      assert.equal(s.hand_counts[seat], v.state.your_hand.length);
      assert.deepEqual(v.state.out_hands, s.out_hands);
      assert.deepEqual(v.state.laid_hands, s.laid_hands);
      assert.ok(v.state.your_hand.every((c) => !publicCards.some((p) => c.id === p.card.id)));
    }
    if (step < 20) play();
  }
  assert.deepEqual(game.view.state.out_hands.map(h => h.seat), ["Grandpa", "May", "You"]);
  assert.deepEqual(game.view.state.laid_hands.map(h => h.seat), ["Frank", "Jo"]);
});

test("take the hand and try every legal order of your cards in either deal", async () => {
  async function visit(nine, prefix) {
    const { game, play } = await deal42(bytes, nine);
    let i = 0;
    while (game.view.phase === "play") {
      if (game.view.active_seats[0] !== "You" || allowed(game.view, "announce_out")) play();
      else if (i < prefix.length) play(prefix[i++]);
      else {
        const ids = allowed(game.view, "play_card").playable_card_ids;
        let count = 0;
        for (const id of ids) count += await visit(nine, [...prefix, id]);
        return count;
      }
    }
    assert.equal(game.view.phase, "hand_summary");
    assert.equal(game.view.state.last_ledger.total_awarded_points, 13);
    assert.equal(game.view.state.completed_tricks.flatMap(plays).length, 17);
    return 1;
  }
  for (const nine of [false, true]) assert.equal(await visit(nine, []), 24);
});

test("off ace can be shown while the table still counts two, and stays out of the trick", async () => {
  for (const nine of [false, true]) {
    const { game, play } = await deal42(bytes, nine);
    for (let i = 0; i < 19; ++i) play();
    const before = game.view.state;
    const [ace] = allowed(game.view, "show_off_card").card_ids;
    assert.equal(caption(before.your_hand.find(c => c.id === ace)), "A♠");
    assert.throws(() => game.move({ action: "play_card", card_id: ace }), /trump/);
    game.move({ action: "show_off_card", card_id: ace });
    for (const seat of before.seats) {
      const { state } = game.look(seat);
      assert.equal(state.hand_counts.You, 2);
      assert.equal(state.showing_off.seat, "You");
      assert.equal(state.showing_off.card.id, ace);
      assert.deepEqual(state.completed_tricks, before.completed_tricks);
      assert.deepEqual(state.current_trick, []);
      assert.deepEqual(state.laid_hands, []);
      assert.equal(state.last_ledger, null);
    }
    game.move({ action: "announce_out" });
    assert.equal(game.view.state.showing_off, null);
    assert.deepEqual(game.view.state.out_hands.at(-1).cards, before.your_hand);
    const totals = game.view.state.last_ledger;
    assert.equal(totals.bidding_team_points, nine ? 5 : 8);
    assert.ok(totals.awards.every(a => a.card.id !== ace));
  }
});
