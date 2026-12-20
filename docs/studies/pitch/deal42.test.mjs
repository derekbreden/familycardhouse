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
      [7, true, 7, "You"],
      [4, false, -7, "May"],
    ],
  );
});

test("each of the five chairs sees each new play once, including the last one", async () => {
  const { game, play } = await deal42(bytes);
  const views = [];
  for (let n = 0; n <= 17; n++) {
    const s = game.view.state;
    const publicCards = s.completed_tricks.flatMap((t) => t.plays).concat(s.current_trick);
    assert.equal(publicCards.length, n);
    assert.equal(new Set(publicCards.map((p) => p.card.id)).size, n);
    assert.deepEqual(publicCards.slice(0, -1), views.at(-1) || []);
    views.push(publicCards);
    assert.equal(s.partner_seat, n < 7 ? null : "Grandpa");
    for (const seat of s.seats) {
      const v = game.look(seat);
      assert.deepEqual(v.state.completed_tricks, s.completed_tricks);
      assert.equal(v.state.last_ledger != null, n === 17);
      assert.ok(v.state.your_hand.every((c) => !publicCards.some((p) => c.id === p.card.id)));
    }
    if (n < 17) play();
  }
});

test("take the hand and try every legal order of your cards in either deal", async () => {
  async function visit(nine, prefix) {
    const { game, play } = await deal42(bytes, nine);
    let i = 0;
    while (game.view.phase === "play") {
      if (game.view.active_seats[0] !== "You") play();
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
