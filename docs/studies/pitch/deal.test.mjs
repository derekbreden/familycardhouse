import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { practice, allowed, caption, suits } from "./deal.mjs";

const bytes = await readFile(new URL("target/pitch_study.wasm", import.meta.url));
const you = "You";
function waitForSeat(p) {
  for (let i = 0; i < 12; i++) {
    if (p.view.phase === "hand_summary" || p.view.active_seats.includes(you)) return;
    p.advance();
  }
  assert.fail("Opponent did not yield the turn");
}
function finishHand(p) {
  while (p.view.phase !== "hand_summary") {
    waitForSeat(p);
    if (p.view.phase === "hand_summary") break;
    if (p.view.phase === "exchange") {
      p.move({ action: "discard", card_ids: p.discards(p.view) });
    } else {
      assert.equal(p.view.phase, "play");
      const { playable_card_ids: ids } = allowed(p.view, "play_card");
      p.move({ action: "play_card", card_id: ids[0] });
    }
  }
  assert.equal(p.view.state.last_trick.number, 6);
  assert.equal(p.view.state.your_hand.length, 0);
  assert.deepEqual(p.view.state.last_ledger.cumulative_scores, p.view.scores);
}

test("Private sorting keeps the same deal and uses Pitch rank even for off-suit cards", async () => {
  const p = await practice(bytes);
  const view = p.reset();
  assert.equal(view.state.auction.high_bidder, "Grandpa");
  assert.deepEqual(view.active_seats, [you]);
  assert.equal(allowed(view, "bid").min_amount, 7);
  const order = (s) => p.sorted(view.state.your_hand, s).map(caption);
  assert.deepEqual(order(null), ["K♦", "J♦", "10♦", "7♣", "Q♥", "9♥", "7♠", "2♠", "Low joker"]);
  assert.deepEqual(order("diamonds").slice(0, 4), ["K♦", "J♦", "Low joker", "10♦"]);
  assert.deepEqual(order("hearts").slice(0, 4), ["Q♥", "J♦", "Low joker", "9♥"]);
  assert.equal(view, p.view);
  assert.throws(() => p.move({ action: "bid", amount: 6 }), /beat/);
  assert.equal(p.view, view);
});

test("All five seats bid, called card stays private until it falls, all six tricks score", async () => {
  const p = await practice(bytes);
  p.reset({ replay: true });
  for (const seat of ["Grandpa", "May", "Frank", "Jo"]) {
    assert.equal(p.view.state.auction.turn, seat);
    p.advance();
  }
  p.move({ action: "pass" });
  assert.equal(p.view.state.auction.high_bid, 6);
  p.advance();
  assert.equal(p.view.state.you_are_partner, true);
  assert.equal(p.view.state.partner_seat, null);
  p.move({ action: "discard", card_ids: p.discards(p.view) });
  waitForSeat(p);
  const id = (label) => p.view.state.your_hand.find((c) => caption(c) === label).id;
  const legal = allowed(p.view, "play_card").playable_card_ids;
  assert.ok(legal.includes(id("J♦")));
  assert.ok(!legal.includes(id("K♦")));
  p.move({ action: "play_card", card_id: id("J♦") });
  assert.equal(p.view.state.partner_seat, you);
  finishHand(p);
});

test("Stock pickup, legal discards, score and dealer rotation on fresh hands", async () => {
  const p = await practice(bytes);
  for (let i = 0; i < 32; i++) {
    p.reset(i < 4 ? {} : { seed: i });
    waitForSeat(p);
    assert.equal(p.view.phase, "auction");
    p.move(i % 2 ? { action: "moon" } : { action: "bid", amount: 13 });
    waitForSeat(p);
    p.move({ action: "choose_trump", suit: suits[i % 4], call_partner_rank: i % 2 ? "alone" : "off_three" });
    assert.equal(p.view.state.your_hand.length, 18);
    const trumps = p.view.state.your_hand.filter(c => p.trumps(c, p.view.state.trump));
    assert.equal(p.discards(p.view).length, 18 - Math.max(6, trumps.length));
    finishHand(p);
    const scores = p.view.scores;
    p.move({ action: "next_hand" });
    assert.equal(p.view.state.dealer, "Grandpa");
    assert.deepEqual(p.view.scores, scores);
    waitForSeat(p);
    p.move({ action: "pass" });
    waitForSeat(p);
    if (p.view.phase === "exchange") finishHand(p);
  }
});

test("May shows the called queen and the other seats keep their off-suits until they go out", async () => {
  const game = await practice(bytes);
  game.reset({ seed: 12356, trumpOnly: true });
  game.move({ action: "bid", amount: 7 }, "Grandpa");
  for (const seat of ["May", "Frank", "Jo", "You"]) game.move({ action: "pass" }, seat);
  game.move({ action: "choose_trump", suit: "hearts", call_partner_rank: "queen" }, "Grandpa");
  for (let i = 0; i < 4; ++i) game.advance();
  assert.equal(game.view.state.partner_seat, "May");
  assert.equal(caption(game.view.state.current_trick[1].card), "Q♥");
  assert.deepEqual(game.view.state.hand_counts, { Grandpa: 5, May: 5, Frank: 5, Jo: 5, You: 6 });
  assert.equal(allowed(game.view, "play_card").playable_card_ids.length, 6);
  for (let n = 0; game.view.phase === "play" && n < 30; ++n) {
    if (game.view.active_seats[0] !== you) game.advance();
    else game.move({ action: "play_card", card_id: allowed(game.view, "play_card").playable_card_ids[0] });
  }
  assert.equal(game.view.phase, "hand_summary");
  assert.ok(game.view.state.out_hands.length > 0);
  assert.equal(game.view.state.last_ledger.total_awarded_points, 13);
});
