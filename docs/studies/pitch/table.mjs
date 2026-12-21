import { practice, suits, ranks, suitMark, otherRedOrBlack, cardName, caption, allowed } from "./deal.mjs";
import { face, pip, back } from "./deck.mjs";
import { portrait } from "./portraits.mjs";
import { icon } from "./icons.mjs";

const $ = (id) => document.getElementById(id);
const table = $("table"),
  sheet = $("sheet");
const params = new URLSearchParams(location.search);
const reduced = matchMedia("(prefers-reduced-motion: reduce)");
let game, view, state, preview, timer, result, pending, partner, confirmReset;
let selected = new Set(),
  scores = [],
  playerSpeed = 1,
  choosing = false,
  onHold = false;
let width, height, phone, tall;
const human = "You";
const isMine = () => view.active_seats.includes(human);
const possessive = (seat) => (seat === human ? "Your" : seat + "’s");
const nameOf = (suit) => suit[0].toUpperCase() + suit.slice(1);
function inConfidence(card) {
  if (!state.you_are_partner || state.partner_revealed || !state.called_partner_label) return false;
  return state.called_partner_label.toLowerCase().startsWith(caption(card).toLowerCase());
}
const chip = `<span class="dealer" title="Dealer" aria-label="Dealer">D</span>`;

function texture() {
  const cloth = document.createElement("canvas");
  const s = 224;
  cloth.width = cloth.height = s;
  const ctx = cloth.getContext("2d");
  let seed = 67431;
  const rand = () => (seed = (Math.imul(1664525, seed) + 1013904223) >>> 0) / 4294967296;
  const pixels = ctx.createImageData(s, s);
  for (let i = 0; i < pixels.data.length; i += 4) {
    const tone = rand() > 0.47 ? 255 : 0;
    pixels.data.set([tone, tone, tone, rand() * 31], i);
  }
  ctx.putImageData(pixels, 0, 0);
  for (let i = 0; i < 2200; i++) {
    const x = rand() * s,
      y = rand() * s;
    ctx.strokeStyle = rand() > 0.5 ? "#fff9cc1e" : "#000e121f";
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(x + rand() * 3 - 1.5, y + rand() * 3);
    ctx.stroke();
  }
  table.style.setProperty("--grain", "url(" + cloth.toDataURL() + ")");
}
function size() {
  const w = innerWidth,
    h = innerHeight;
  tall = h > w * 1.1;
  phone = tall && w < 700;
  const scale = phone
    ? Math.min(w / 380, h / 817, 1.24)
    : tall
      ? Math.min(w / 844, h / 1060, 1.38)
      : Math.min(w / 1120, h / 800, 1.5);
  width = w / scale;
  height = h / scale;
  table.style.zoom = scale;
  table.classList.toggle("phone", phone);
  table.classList.toggle("tall", tall);
  if (view) render();
}
function btn(action, content, classes = "", extra = "") {
  return `<button type="button" class="${classes}" data-cmd="${action}" ${extra}>${content}</button>`;
}

function people() {
  $("seats").innerHTML = state.seats
    .slice(1)
    .map((name, i) => {
      const call = state.auction.history.find((item) => item.seat === name)?.bid;
      const high = state.auction.high_bidder === name;
      const count = state.hand_counts[name];
      const backs = `<div class="held-backs" role="img" aria-label="${name} has ${count} ${count === 1 ? "card" : "cards"} left"
        style="--count:${count}">${back.repeat(count)}</div>`;
      const speech =
        call && view.phase === "auction"
          ? `<div class="speech ${high ? "highest" : ""}">${high ? "<small>High bid</small>" : ""}${call.kind === "pass" ? "Pass" : call.kind === "moon" ? "Moon" : call.amount}</div>`
          : "";
      return `<div class="seat s${i + 1}" id="seat-${name}">
     <div class="portrait">${portrait(name)}<span aria-label="Camera off">${icon("video")}</span></div>
     ${backs}<div class="name">${name === state.dealer ? chip : ""}${name}</div>${speech}
   </div>`;
    })
    .join("");
  $("self").innerHTML = `<div class="mine">${state.dealer === human ? chip : ""}You</div>
  <span class="offline">${icon("mic")} ${icon("video")} Practice</span>`;
}

function turn() {
  const marker = $("marker");
  const owner = isMine() ? human : view.active_seats[0];
  if (result || view.phase === "hand_summary" || !owner || (view.phase === "exchange" && !isMine())) {
    marker.hidden = true;
    return;
  }
  const label = {
    auction: "bid",
    choose_trump_and_partner: "call",
    exchange: "discard",
    play: state.current_trick.length ? "play" : "lead",
  }[view.phase];
  const place = state.seats.indexOf(owner);
  marker.hidden = false;
  marker.className = "at-" + place;
  marker.innerHTML = `<span>${possessive(owner)} ${label}</span>`;
}

function auction() {
  const bid = allowed(view, "bid");
  if (choosing) return previewMenu();
  if (!isMine()) return "";
  if (pending) {
    const moon = pending.action === "moon";
    const name = moon ? "Shoot the moon" : pending.action === "pass" ? "Pass" : "Bid " + pending.amount;
    return `<div class="accept">${btn("cancel", icon("back") + " Change", "subtle")}${btn("commit", name + " " + icon("check"), "key acceptKey")}</div>`;
  }
  let choices = "";
  if (bid)
    for (let n = bid.min_amount; n <= bid.max_amount; n++)
      choices += btn("bid/" + n, n, "key number", `aria-label="Bid ${n}"`);
  return `<div class="bidline">${allowed(view, "pass") ? btn("pass", "Pass", "key pass") : ""}<div class="numbers">${choices}</div>${allowed(view, "moon") ? btn("moon", icon("moon") + " Moon", "key moon", 'aria-label="Shoot the moon"') : ""}</div>`;
}

function showHand() {
  const hand = $("hand");
  const suit = state.trump || preview;
  const exchange = view.phase === "exchange" && isMine();
  const cards = game.sorted(
    state.your_hand.filter((c) => !exchange || !selected.has(c.id)),
    suit,
  );
  const legal = allowed(view, "play_card")?.playable_card_ids || [];
  const canChoose = view.phase === "auction" || (view.phase === "choose_trump_and_partner" && isMine());
  let last,
    offset = 0;
  const indexes = cards.map((c, i) => {
    const group = game.group(c, suit);
    if (i) offset += 1 + (last === group ? 0 : 0.24);
    last = group;
    return offset;
  });
  const available = tall ? (width - 12) * 0.83 : Math.min(width * 0.6, 700);
  const step = Math.min(
    cards.length <= 6 ? 75 : 59,
    phone ? (width - 21) / (offset + 3.3) : available / (offset + 1.1),
  );
  const cardW = Math.min(phone ? 108 : 193, step * 2.95),
    span = step * offset;
  const angle = phone ? 10 : Math.min(17, span * 0.033);
  const base = height - (phone ? 143 : tall ? 252 : Math.min(261, height * 0.311));
  const spread = span ? span / (2 * Math.tan((angle * Math.PI) / 180)) : Infinity;
  const old = new Map(Array.from(hand.children, (el) => [+el.dataset.id, el]));
  const keep = new Set();
  cards.forEach((c, i) => {
    const dx = step * indexes[i] - span / 2;
    const x = width / 2 + dx - cardW * (span ? 0.46 : 0.5);
    const y = base + (dx - cardW * 0.31) ** 2 / (2 * spread);
    const tilt = span ? (angle * dx * 2) / span : 0;
    const raised = selected.has(c.id);
    const up = game.trumps(c, preview);
    const playable = legal.includes(c.id);
    const aside = state.your_exchange?.set_aside_card_ids.includes(c.id);
    const disabled =
      !!result ||
      (exchange
        ? cards.length <= 5 || !allowed(view, "discard").discardable_card_ids.includes(c.id)
        : !canChoose && !playable);
    const el = old.get(c.id) || document.createElement("button");
    if (!old.has(c.id)) {
      el.dataset.id = c.id;
      el.dataset.cmd = "card/" + c.id;
      el.innerHTML = face(c);
      hand.append(el);
    }
    keep.add(c.id);
    el.disabled = disabled;
    el.className = [
      "card",
      i + 1 < cards.length ? "covered" : "",
      raised ? "selected" : "",
      aside || legal.length && !playable ? "blocked" : "",
      up ? "lift" : "",
    ].join(" ");
    const action = canChoose
      ? c.face.suit
        ? "Preview " + c.face.suit + " as trump with"
        : "Preview trump with"
      : exchange
        ? disabled
          ? "Must keep"
          : "Discard"
        : playable
          ? "Play"
          : "";
    const privateCard = inConfidence(c);
    if (privateCard && !el.querySelector(".secret"))
      el.insertAdjacentHTML("beforeend", `<span class="secret">${icon("lock")} Partner</span>`);
    if (!privateCard) el.querySelector(".secret")?.remove();
    el.setAttribute(
      "aria-label",
      action + " " + cardName(c) + (aside ? ", set aside to burn" : "")
        + (privateCard ? ", you hold the called card" : ""),
    );
    el.style.cssText = `width:${cardW}px;left:${x}px;top:${y}px;z-index:${i + 1};--tilt:${tilt}deg`;
  });
  for (const [id, el] of old) if (!keep.has(id)) el.remove();
}
function layout() {
  const auctionTime = ["auction", "choose_trump_and_partner"].includes(view.phase);
  table.classList.toggle("drawing", view.phase === "exchange" && isMine());
  const trickNumber = result?.number || (view.phase === "play" ? state.trick_number : null);
  $("game").innerHTML =
    `<strong>Pitch</strong><span>All suits · Hand ${state.hand_number}${trickNumber ? " · Trick " + trickNumber : ""}</span>`;
  $("score").innerHTML = `<span>${icon("pencil")} Scores</span>`;
  table.dataset.phase = view.phase;

  people();
  const previous = new Set([...document.querySelectorAll("[data-play]")].map((el) => el.dataset.play));
  $("center").innerHTML = auctionTime
    ? `<div class="stock" aria-label="${state.stock_count} cards in the stock">${back}${back}${back}</div>`
    : "";
  drawPlay(previous);
  $("choices").innerHTML = controls();
  $("sort").innerHTML = extras();
  turn();
  showHand();
}
function render() {
  view = game.view;
  state = view.state;
  layout();
}
function fail(e) {
  $("error").hidden = false;
  $("error").textContent = e.message;
}
async function start() {
  size();
  texture();
  $("pause").innerHTML = icon("pause");
  const response = await fetch("target/pitch_study.wasm");
  if (!response.ok) throw new Error("Build the Pitch study to deal a hand.");
  game = await practice(await response.arrayBuffer());
  wire();
  restart(params.get("deal") || "opening");
  window.addEventListener("resize", size);
}
start().catch(fail);
function previewMenu() {
  return `<div class="sorting"><span>Try a trump suit</span>
   <div>${suits.map((s) => btn("try/" + s, pip(s), "key", `aria-label="Try ${s} as trump" aria-pressed="${preview === s}"`)).join("")}</div>
   ${btn("try/none", "By suit", "subtle")}</div>`;
}
function extras() {
  if (view.phase === "auction") {
    const count = state.your_hand.filter((c) => game.trumps(c, preview)).length;
    const label = preview
      ? `<span>${count} trump${count === 1 ? "" : "s"}<br><small>if ${preview}</small></span>`
      : "Sort hand";
    return btn(
      "preview",
      choosing ? icon("close") + " Close" : icon("fan") + label,
      "quiet",
      `aria-expanded="${choosing}"`,
    );
  }
  return state.last_trick && view.phase === "play"
    ? btn("last", icon("replay") + " Last trick", "quiet")
    : "";
}
function call() {
  if (!isMine()) return "";
  if (!preview)
    return `<div class="choose-suit"><div class="ask">Choose trump</div>
   <div class="bidline">${suits.map((s) => btn("trump/" + s, pip(s) + nameOf(s), "key suit")).join("")}</div></div>`;
  const same = otherRedOrBlack[preview];
  const names = Object.keys(ranks);
  names.splice(4, 0, "off_jack");
  names.splice(-1, 0, "off_three");
  const options = names.map((value) => {
    const suit = value.startsWith("off") ? same : preview;
    const rank = value.replace("off_", "");
    const unavailable = state.your_hand.some(c => c.face.suit === suit && c.face.rank === rank);
    const label = rank + " of " + suit;
    const mark = ranks[rank] + pip(suit);
    return btn(
      "partner/" + value,
      mark,
      "key rank " + suit,
      `aria-pressed="${partner === value}" aria-label="${unavailable ? "Held" : "Call"} ${label}" ${unavailable ? "disabled" : ""}`,
    );
  });
  const label = partner && (ranks[partner] ? ranks[partner] + suitMark[preview] : partner.replace("_", " "));
  return `<div class="call">
   <div class="ask">${btn("trump/none", icon("back") + nameOf(preview), "subtle")}<span>Call your partner</span></div>
   <div class="ranks">${options.join("")}</div>
   <div class="accept">${btn("partner/alone", "Go alone", "subtle", `aria-pressed="${partner === "alone"}"`)}
   ${btn("name", partner === "alone" ? "Play alone" : partner ? "Call " + label + " " + icon("check") : "Call a card", "key acceptKey", partner ? "" : "disabled")}</div>
 </div>`;
}

function controls() {
  if (result)
    return `<div class="winner">${result.winner === human ? "You take" : result.winner + " takes"} trick ${result.number}</div>`;
  switch (view.phase) {
    case "auction":
      return auction();
    case "choose_trump_and_partner":
      return call();
    case "exchange": {
      const rule = allowed(view, "discard");
      if (!rule) return "";
      const kept = state.your_hand.length - selected.size;
      const suggested = game.discards(view);
      const unchanged = suggested.length === selected.size && suggested.every((id) => selected.has(id));
      const target = rule.keep_cards;
      const label = kept === target ? `Keep these ${target}`
        : kept > target ? `Discard ${kept - target} more` : `Take ${target - kept} back`;
      return `<div class="accept">${unchanged ? "" : btn("resetSwap", icon("replay") + " Undo edits", "subtle")}${btn("keep", label + (kept === target ? " " + icon("check") : ""), "key acceptKey", kept === target ? "" : "disabled")}</div>`;
    }
    case "play": {
      if (!isMine()) return "";
      const card = state.your_hand.find((c) => selected.has(c.id));
      if (card)
        return `<div class="accept">${btn("cancel", "Cancel", "subtle")}${btn("play", "Play " + caption(card) + " " + icon("check"), "key acceptKey")}</div>`;
      return "";
    }
    case "hand_summary":
      return btn(view.finished ? "fresh" : "next", view.finished ? "New game" : "Deal next hand", "key");
  }
}

function contract() {
  const suit = state.trump,
    a = state.auction;
  const called = state.called_partner_label.replace(/ \(Off-.+\)/, "");
  const alone = state.called_partner_spec.kind === "alone" || state.going_alone;
  const partner = alone
    ? "Alone"
    : state.partner_seat
      ? "With " + (state.you_are_partner ? "you" : state.partner_seat)
      : "Called " + called;
  return `<div class="contract">
 <strong>${pip(suit)}${nameOf(suit)}</strong>
 <span>${a.high_bidder} bid ${a.high_bid_moon ? "Moon" : a.high_bid}</span>
 <span>${partner}</span>
 </div>`;
}

function played(trick) {
  return trick
    .map(({ seat, card, burned_cards: burns = [] }) => {
      const place = state.seats.indexOf(seat);
      const won = result?.winner === seat;
      const under = burns.map((c, i) => `<span class="under" style="--depth:${burns.length - i}">${face(c)}</span>`).join("");
      const credit = burns.length ? ", burned " + burns.map(cardName).join(", ") : "";
      return `<div class="played p${place} ${won ? "won" : ""}" data-play="${card.id}" aria-label="${seat} played ${cardName(card)}${credit}">${under}${face(card)}</div>`;
    })
    .join("");
}

function drawPlay(previous) {
  table.classList.toggle("calling", view.phase === "choose_trump_and_partner" && isMine() && !!preview);
  table.classList.toggle("done", view.phase === "hand_summary" && !result);
  table.classList.toggle("acting", view.phase === "play" && !!selected.size);

  if (view.phase === "choose_trump_and_partner" && isMine() && preview) $("center").innerHTML = "";
  if (!state.trump) return;

  const discards = game.sorted(
    state.your_hand.filter((c) => selected.has(c.id)),
    state.trump,
  );
  const piles =
    view.phase === "exchange" && isMine()
      ? `<div class="discards"><span>${discards.length} to discard</span>
  <div>${discards.map((c) => btn("card/" + c.id, face(c), "small-card", `aria-label="Take back ${cardName(c)}"`)).join("")}</div></div>`
      : "";
  const trick = result ? result.plays : state.current_trick;
  $("center").innerHTML = contract() + piles + `<div class="trick">${played(trick)}</div>`;
  for (const el of document.querySelectorAll("[data-play]")) {
    if (previous.has(el.dataset.play) || reduced.matches) continue;
    const target = el.getBoundingClientRect();
    const { seat } = trick.find((p) => p.card.id === +el.dataset.play);
    const from =
      seat === human ? document.querySelector(`.card[data-id="${el.dataset.play}"]`) : $("seat-" + seat);
    if (!from) continue;
    el.animate(
      [
        {
          translate: distance(target, from.getBoundingClientRect()),
          scale: seat === human ? "1.5" : ".6",
          opacity: seat === human ? 1 : 0.3,
        },
        { translate: "0px 0px", scale: "1", opacity: 1 },
      ],
      { duration: 310, easing: "ease-out" },
    );
  }
}

function distance(a, b) {
  const dx = (b.x - a.x + (b.width - a.width) / 2) / table.style.zoom;
  const dy = (b.y - a.y + (b.height - a.height) / 2) / table.style.zoom;
  return `${dx}px ${dy}px`;
}

function collect() {
  const destination = $(result.winner === human ? "self" : "seat-" + result.winner).getBoundingClientRect();
  if (!reduced.matches)
    for (const el of document.querySelectorAll("[data-play]")) {
      const delta = distance(el.getBoundingClientRect(), destination);
      el.animate(
        [
          { translate: "0px 0px", scale: "1", opacity: 1 },
          { translate: delta, scale: ".36", opacity: 0 },
        ],
        { duration: 340, fill: "forwards", easing: "ease-in" },
      );
    }
  timer = setTimeout(
    () => {
      result = null;
      paint();
    },
    reduced.matches ? 0 : 350,
  );
}

function later() {
  clearTimeout(timer);
  if (sheet.open || onHold) return;
  let delay = 0;
  if (result) delay = 2150;
  else if (view.phase === "hand_summary") return;
  else if (view.phase === "exchange" && view.active_seats.some((s) => s !== human)) delay = 80;
  else if (!isMine()) delay = view.phase === "choose_trump_and_partner" ? 1750 : 1075;
  if (!delay) return;
  timer = setTimeout(() => {
    if (sheet.open || onHold) return;
    if (result) {
      collect();
      return;
    }
    try {
      step(() => game.advance());
    } catch (e) {
      fail(e);
    }
  }, delay * playerSpeed);
}
function paint() {
  render();
  later();
  if (view.phase === "hand_summary" && !result && !sheet.open) openSheet("summary");
}
function step(act) {
  const before = view;
  const next = act();
  const exchanged =
    before.phase === "exchange" && next.phase === "exchange" && next.active_seats.includes(human);
  if (!exchanged) {
    selected.clear();
    pending = partner = null;
    if (next.phase !== "auction") choosing = false;
    if (
      next.phase !== "auction" &&
      !(next.phase === "choose_trump_and_partner" && !next.active_seats.includes(human))
    )
      preview = null;
    if (next.phase === "exchange" && next.active_seats.includes(human)) {
      selected = new Set(game.discards(next));
    }
  }
  if (before.phase === "play" && !next.state.current_trick.length && next.state.last_trick) {
    result = next.state.last_trick;
  }
  if (next.phase === "hand_summary") scores.push(next.state.last_ledger);
  paint();
}
function restart(deal) {
  clearTimeout(timer);
  preview = pending = partner = result = null;
  scores = [];
  selected.clear();
  choosing = false;
  onHold = false;
  const seed = deal === "fresh" ? crypto.getRandomValues(new Uint32Array(1))[0] : undefined;
  game.reset({ seed, replay: deal === "replay" });
  if (deal === "hearts" || deal === "diamonds") preview = deal;
  if (deal === "play" || deal === "swap") {
    game.move({ action: "pass" });
    game.advance();
    selected = new Set(game.discards(game.view));
    while (game.view.active_seats.some((s) => s !== human)) game.advance();
    if (deal === "play") {
      game.move({ action: "discard", card_ids: [...selected] });
      selected.clear();
      while (!game.view.active_seats.includes(human)) game.advance();
    }
  }
  paint();
}
function ledger(ledger) {
  const team = [ledger.high_bidder, ledger.partner].filter(Boolean).join(" & ");
  const bid = ledger.bid_moon ? "Moon" : ledger.bid_amount;
  return `<section class="ledger"><h3>${team} · ${ledger.bid_made ? "made" : "missed"} ${bid}</h3>
 <p>${ledger.bidding_team_points} points for the bidders · ${ledger.defending_team_points} for the defense</p>
 <details><summary>Who took each point?</summary>
 ${ledger.awards.map((a) => `<div><span>${a.label} ${a.card && !a.card.face.joker ? caption(a.card) : ""}</span><b>${a.won_by || "Unplayed"} ${a.won_by ? "+" + a.points : ""}</b></div>`).join("")}
 </details></section>`;
}
function scoreSheet(summary) {
  return `<div class="scoreboard"><div><span>Player</span><span>Hand</span><span>Total</span></div>
 ${state.seats
   .map((seat) => {
     const add = scores.at(-1)?.score_deltas[seat] || 0;
     return `<div><span>${seat}</span><span>${add > 0 ? "+" : ""}${add || "–"}</span><b>${view.scores[seat]}</b></div>`;
   })
   .join("")}</div>
 <p>First to ${state.rules.target_score}</p>
 ${scores.length ? ledger(scores.at(-1)) : ""}
 ${summary ? btn(view.finished ? "fresh" : "next", view.finished ? "New game" : "Deal next hand", "key acceptKey") : ""}`;
}

function openSheet(type) {
  clearTimeout(timer);
  if (result)
    for (const element of document.querySelectorAll("[data-play]"))
      element.getAnimations().forEach((animation) => animation.cancel());
  let title, body;
  switch (type) {
    case "pause":
      title = "Practice paused";
      body = `<div class="menu">
    ${btn("close", "Back to the table", "key acceptKey")}
    ${btn("score", "Scores")}
    ${btn("speed", "Table pace · " + (playerSpeed === 1 ? "Regular" : playerSpeed > 1 ? "Leisurely" : "Quick"))}
    ${btn("confirm/replay", "Replay the opening hand")}
    ${btn("confirm/fresh", "Start a new game")}
   </div>`;
      break;
    case "confirm":
      title = confirmReset === "replay" ? "Replay the opening?" : "Start a new game?";
      body = `<p>This clears the current hand and scores.</p><div class="menu">${btn("close", "Keep playing", "key acceptKey")}${btn("restart", confirmReset === "replay" ? "Replay hand" : "Start over")}</div>`;
      break;
    case "last": {
      const t = state.last_trick;
      title = `Trick ${t.number} · ${t.winner} won`;
      body = `<div class="history">${t.plays.map(({ seat, card }) => `<div>${face(card)}${seat}</div>`).join("")}</div>`;
      break;
    }
    case "summary":
      title = view.finished
        ? state.winner === human
          ? "You win"
          : state.winner + " wins"
        : "Hand " + state.hand_number;
      body = scoreSheet(true);
      break;
    case "score":
      title = "Scores";
      body = scoreSheet(false);
      break;
  }
  sheet.innerHTML = `<h2 id="sheetTitle">${title}</h2>${btn("close", icon("close"), "close", 'aria-label="Close"')}${body}`;
  if (!sheet.open) sheet.showModal();
}
function playCard(id) {
  if (allowed(view, "play_card")?.playable_card_ids.includes(id))
    step(() => game.move({ action: "play_card", card_id: id }));
}
function handle(command) {
  const [cmd, arg] = command.split("/");
  $("error").hidden = true;
  if (["close", "next", "fresh", "restart"].includes(cmd)) sheet.close();
  if (cmd === "close") {
    later();
    return;
  }
  if (["pause", "last", "score"].includes(cmd)) {
    openSheet(cmd);
    return;
  }
  if (cmd === "speed") {
    playerSpeed = playerSpeed === 1 ? 1.65 : playerSpeed > 1 ? 0.58 : 1;
    openSheet("pause");
    return;
  }
  if (cmd === "confirm") {
    confirmReset = arg;
    openSheet("confirm");
    return;
  }
  if (cmd === "restart" || cmd === "fresh") {
    restart(cmd === "fresh" ? "fresh" : confirmReset);
    return;
  }
  if (cmd === "next") {
    step(() => game.move({ action: "next_hand" }));
    return;
  }
  if (result) return;
  choosing = cmd === "preview" ? !choosing : false;
  switch (cmd) {
    case "preview":
      break;
    case "try":
      preview = arg === "none" ? null : arg;
      break;
    case "card": {
      const id = +arg;
      const card = state.your_hand.find((c) => c.id === id);
      if (!card) return;
      if (view.phase === "auction") {
        if (!card.face.suit) choosing = true;
        else preview = card.face.suit === preview ? null : card.face.suit;
      } else if (view.phase === "choose_trump_and_partner") {
        if (card.face.suit) preview = card.face.suit;
        partner = null;
      } else if (view.phase === "exchange") {
        if (!allowed(view, "discard")?.discardable_card_ids.includes(id)) return;
        if (selected.has(id)) {
          if (state.your_hand.length - selected.size < 7) selected.delete(id);
        } else if (state.your_hand.length - selected.size > 5) selected.add(id);
      } else if (view.phase === "play") {
        if (selected.has(id)) {
          playCard(id);
          return;
        }
        selected = new Set([id]);
      }
      break;
    }
    case "bid":
      pending = { action: cmd, amount: +arg };
      break;
    case "moon":
    case "pass":
      pending = { action: cmd };
      break;
    case "cancel":
      pending = null;
      selected.clear();
      break;
    case "commit":
      if (pending) step(() => game.move(pending));
      return;
    case "trump":
      preview = arg === "none" ? null : arg;
      partner = null;
      break;
    case "partner":
      partner = arg;
      break;
    case "name":
      step(() => game.move({ action: "choose_trump", suit: preview, call_partner_rank: partner }));
      return;
    case "resetSwap":
      selected = new Set(game.discards(view));
      break;
    case "keep":
      step(() => game.move({ action: "discard", card_ids: [...selected] }));
      return;
    case "play":
      playCard([...selected][0]);
      return;
  }
  render();
}

function wire() {
  document.addEventListener("click", (event) => {
    const button = event.target.closest("button[data-cmd]");
    if (button && !button.disabled) {
      try {
        handle(button.dataset.cmd);
      } catch (e) {
        fail(e);
      }
    } else if (choosing) {
      choosing = false;
      render();
    }
  });
  document.addEventListener("keydown", (e) => {
    if (sheet.open || e.key !== "Escape") return;
    if (choosing || pending || (selected.size && view.phase === "play")) handle("cancel");
    else openSheet("pause");
  });
  sheet.addEventListener("cancel", (e) => {
    e.preventDefault();
    handle("close");
  });
  document.addEventListener("visibilitychange", () => {
    onHold = document.hidden;
    later();
  });
  let drag;
  $("hand").addEventListener("pointerdown", (e) => {
    const card = e.target.closest(".card");
    if (card && !card.disabled && view.phase === "play" && e.isPrimary) {
      card.setPointerCapture(e.pointerId);
      drag = { card, y: e.clientY };
    }
  });
  $("hand").addEventListener("pointermove", (e) => {
    if (!drag || !e.isPrimary) return;
    drag.card.style.translate = `0 ${Math.min(0, e.clientY - drag.y)}px`;
  });
  $("hand").addEventListener("pointerup", (e) => {
    if (!drag || !e.isPrimary) return;
    const { card, y } = drag;
    drag = null;
    card.style.translate = "";
    if (y - e.clientY > 78) playCard(+card.dataset.id);
  });
  $("hand").addEventListener("pointercancel", () => {
    if (drag) drag.card.style.translate = "";
    drag = null;
  });
}
