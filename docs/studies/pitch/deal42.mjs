import { allowed, caption, practice } from "./deal.mjs";

// Keep each chair's cards fixed. Only Jo's first two plays trade places.
// The game still decides whose turn it is, when a seat runs out and who scores.
export async function deal42(bytes, nineFirst = false) {
  const game = await practice(bytes);
  game.reset({ seed: 42, trumpOnly: true });
  game.move({ action: "bid", amount: 6 }, "Grandpa");
  for (const seat of ["May", "Frank", "Jo"]) game.move({ action: "pass" }, seat);
  game.move({ action: "bid", amount: 7 });
  game.move({ action: "choose_trump", suit: "hearts", call_partner_rank: "off_jack" });
  const exchange = game.look("You");
  if (game.view.phase === "exchange") {
    for (const seat of ["Grandpa", "May", "Frank", "Jo", "You"]) {
      if (!game.view.state.exchange_done?.[seat]) {
        game.move({ action: "discard", card_ids: game.discards(game.look(seat)) }, seat);
      }
    }
  }
  const hands = {
    You: ["A♥", "3♦", "K♥", "Low joker"],
    Grandpa: ["J♦", "8♥"],
    May: ["2♥", "Q♥", "5♥"],
    Frank: ["4♥", "High joker", "10♥", "6♥"],
    Jo: [...(nineFirst ? ["9♥", "3♥"] : ["3♥", "9♥"]), "J♥", "7♥"],
  };
  function play(cardId) {
    const seat = game.view.active_seats[0];
    const view = game.look(seat);
    const out = allowed(view, "announce_out");
    if (out && cardId == null) return game.move(out, seat);
    const legal = allowed(view, "play_card")?.playable_card_ids ?? [];
    const cards = view.state.your_hand.filter((c) => legal.includes(c.id));
    const card =
      cardId == null
        ? hands[seat].map((label) => cards.find((c) => caption(c) === label)).find(Boolean)
        : cards.find((c) => c.id === cardId && seat === "You");
    if (!card) throw new Error(`No legal play for ${seat}`);
    return game.move({ action: "play_card", card_id: card.id }, seat);
  }
  return { game, play, exchange };
}

export async function recording(bytes, nineFirst) {
  const { game, play } = await deal42(bytes, nineFirst);
  const frames = [game.view];
  while (game.view.phase === "play") frames.push(play());
  return frames;
}
