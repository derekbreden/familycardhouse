export const suits = ["diamonds", "clubs", "hearts", "spades"];
export const ranks = {
  ace: "A",
  king: "K",
  queen: "Q",
  jack: "J",
  ten: "10",
  nine: "9",
  eight: "8",
  seven: "7",
  six: "6",
  five: "5",
  four: "4",
  three: "3",
  two: "2",
};
export const suitMark = { diamonds: "♦", clubs: "♣", hearts: "♥", spades: "♠" };
export const otherRedOrBlack = { diamonds: "hearts", hearts: "diamonds", spades: "clubs", clubs: "spades" };
export const cardName = ({ face }) => (face.joker ? face.joker + " joker" : face.rank + " of " + face.suit);
export const caption = ({ face }) =>
  face.joker ? (face.joker === "high" ? "High" : "Low") + " joker" : ranks[face.rank] + suitMark[face.suit];
export const allowed = (view, action) => view.legal_actions.allowed.find((a) => a.action === action);

export async function practice(bytes) {
  const { instance } = await WebAssembly.instantiate(bytes);
  const wasm = instance.exports;
  const utf8 = new TextEncoder(),
    text = new TextDecoder();
  function ask(request) {
    const input = utf8.encode(JSON.stringify(request));
    const address = wasm.reserve(input.length);
    new Uint8Array(wasm.memory.buffer, address, input.length).set(input);
    const length = wasm.run();
    const answer = JSON.parse(text.decode(new Uint8Array(wasm.memory.buffer, wasm.response(), length)));
    if (answer.error) throw new Error(answer.error);
    return answer;
  }

  const order = ask({ order: true });
  const trumps = (card, suit) => !!order[suit]?.includes(card.id);
  const group = (card, suit) => (trumps(card, suit) ? "trump" : card.face.suit || "joker");

  function sorted(cards, suit) {
    const groups = ["trump", ...suits, "joker"];
    const value = (c) =>
      group(c, suit) === "trump" ? order[suit].indexOf(c.id) : c.face.joker ? c.id : -c.id;
    return [...cards].sort(
      (a, b) => groups.indexOf(group(a, suit)) - groups.indexOf(group(b, suit)) || value(a) - value(b),
    );
  }

  // Suggest just the loose cards. The player can swap any legal discards.
  function discards(view) {
    const { trump, your_hand } = view.state;
    const { min_cards, discardable_card_ids } = allowed(view, "discard");
    const priority = (c) => {
      if (!trumps(c, trump)) return (c.id - 1) % 13;
      const named = c.face.joker || ["ace", "jack", "ten", "three", "two"].includes(c.face.rank);
      return (named ? 100 : 50) - order[trump].indexOf(c.id);
    };
    return your_hand
      .filter((c) => discardable_card_ids.includes(c.id))
      .sort((a, b) => priority(a) - priority(b))
      .slice(0, min_cards)
      .map((c) => c.id);
  }

  function opponent(view) {
    const { your_hand, current_trick, trump, auction, hand_number } = view.state;
    const count = (suit) => your_hand.filter((c) => trumps(c, suit)).length;
    const best = [...suits].sort((a, b) => count(b) - count(a))[0];
    const opening = fixed && hand_number === 1;
    switch (view.phase) {
      case "auction": {
        if (opening) return view.seat === "Grandpa" ? { action: "bid", amount: 6 } : { action: "pass" };
        const bid = allowed(view, "bid");
        const target = Math.min(10, count(best) + 2);
        if (bid && target >= bid.min_amount)
          return { action: "bid", amount: Math.min(target, bid.max_amount) };
        return { action: "pass" };
      }
      case "choose_trump_and_partner": {
        const missing = Object.keys(ranks).find(
          (rank) => !your_hand.some((c) => c.face.suit === best && c.face.rank === rank),
        );
        return {
          action: "choose_trump",
          suit: opening ? "hearts" : best,
          call_partner_rank: opening ? "off_jack" : missing,
        };
      }
      case "exchange":
        return { action: "discard", card_ids: discards(view) };
      case "play": {
        const out = allowed(view, "announce_out");
        if (out) return out;
        const ids = allowed(view, "play_card").playable_card_ids;
        const led = current_trick[0]?.card.face.suit;
        const value = (c) =>
          trumps(c, trump)
            ? 100 - order[trump].indexOf(c.id)
            : (c.face.suit === led ? 20 : 0) + ((c.id - 1) % 13);
        const legal = your_hand.filter((c) => ids.includes(c.id)).sort((a, b) => value(a) - value(b));
        const high = Math.max(-1, ...current_trick.map((p) => value(p.card)));
        const card = current_trick.length ? legal.find((c) => value(c) > high) || legal[0] : legal.at(-1);
        return { action: "play_card", card_id: card.id };
      }
    }
  }

  let fixed, view;
  function move(action, seat = "You") {
    view = ask({ seat, move: action, version: view.version });
    return view;
  }
  function advance() {
    const seat = view.active_seats.find((s) => s !== "You");
    if (!seat || view.phase === "hand_summary") return view;
    return move(opponent(ask({ view: seat })), seat);
  }
  function reset({ seed, replay = false, trumpOnly = false } = {}) {
    fixed = seed === undefined;
    view = ask({ reset: true, seed, trump_only: trumpOnly });
    if (fixed && !replay) while (view.phase === "auction" && !view.active_seats.includes("You")) advance();
    return view;
  }
  return {
    get view() {
      return view;
    },
    look: (seat) => ask({ view: seat }),
    reset,
    move,
    advance,
    discards,
    order,
    sorted,
    group,
    trumps,
  };
}
