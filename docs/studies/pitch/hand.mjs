import { allowed, caption, cardName, practice } from "./deal.mjs";
import { back, face, pip } from "./deck.mjs";
import { dimensions, spread } from "./spread.mjs";

const $ = (q) => document.querySelector(q);
const table = $("#table"), hand = $("#hand"), dialog = $("dialog");
const seats = ["Grandpa", "May", "Frank", "Jo"];
const nameOf = (c) => c.face.joker ? "Joker" : cardName(c);
const paper = (c) => face(c.face.joker ? { face: { joker: "high" } } : c);
const mark = (c) => c.face.joker ? "Joker" : caption(c);
const seatFor = (seat) => seat === "You" ? $("#self") : document.getElementById(seat);
const turn = document.createElement("span");
turn.className = "turn";
const cameraOff = `<svg viewBox="0 0 28 24" role="img" aria-label="Camera off">
  <path d="M7 4h11a2 2 0 0 1 2 2v8m0-5 6-4v13l-3-2M2 7v11a2 2 0 0 0 2 2h14M2 1l23 22"/>
</svg>`;
$("#seats").innerHTML = seats.map(s => `<div class="seat" id="${s}">
  <div class="camera">${cameraOff}<b>${s}</b></div>
  <div class="backs" role="img"></div>
</div>`).join("");
$("#pack").innerHTML = back.repeat(3);
const bid = document.createElement("button");
bid.id = "bid";
bid.setAttribute("aria-haspopup", "dialog");
bid.onclick = () => openPanel("bid");

function placeBid() {
  const { auction, trump, called_partner_label, partner_seat } = game.view.state;
  const { high_bidder, high_bid } = auction;
  const partner = partner_seat === "You" ? "you" : partner_seat;
  bid.setAttribute("aria-label", `${high_bidder} won the bid for ${high_bid}. Trump is ${trump}. Called ${called_partner_label}. ${partner ? "Partner is " + partner + ". " : ""}Show bidding.`);
  bid.innerHTML = `<span>Bid<b>${high_bid}</b></span>
    <span>Trump<b>${pip(trump)}</b></span>
    ${partner_seat ? `<span class="partner">With<b>${partner_seat}</b></span>`
      : `<span>Call<b>${called_partner_label}</b></span>`}`;
  const chair = seatFor(high_bidder);
  if (bid.parentElement !== chair) chair.append(bid);
}

function showBacks(seat, n) {
  const fan = seatFor(seat).querySelector(".backs");
  const out = game.view.state.out_hands.some(hand => hand.seat === seat);
  fan.setAttribute("aria-label", `${seat} has ${n} ${n === 1 ? "card" : "cards"} left` + (out ? ", out" : ""));
  if (out) {
    fan.textContent = "Out";
    return;
  }
  if (fan.childElementCount === n && n > 0) return;
  fan.innerHTML = back.repeat(n);
  for (const [i, card] of [...fan.children].entries()) {
    const offset = i - (n - 1) / 2;
    card.style.setProperty("--offset", offset);
    card.style.setProperty("--angle", offset * 9 + "deg");
  }
}

let game, cards, selected, showing, timer, drag;
let legal = [];
const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
const panels = { menu: "Pitch", score: "Scores", end: "Scores", bid: "Winning bid" };

function start(chosen = false, fromLead = false) {
  clearTimeout(timer);
  showing = selected = drag = null;
  game.reset({ seed: 12356, trumpOnly: true });
  game.move({ action: "bid", amount: 7 }, "Grandpa");
  for (const s of ["May", "Frank", "Jo", "You"]) game.move({ action: "pass" }, s);
  game.move({ action: "choose_trump", suit: "hearts", call_partner_rank: "queen" }, "Grandpa");
  if (!fromLead) for (let i = 0; i < 4; i++) game.advance();
  if (chosen && !fromLead) selected = game.view.state.your_hand.find(c => caption(c) === "3♥").id;
  paint();
}

function layout() {
  if (!cards || table.hidden) return;
  const style = getComputedStyle(table);
  const fitHeight = table.clientHeight - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom);
  const d = dimensions(table.clientWidth, fitHeight);
  const slots = spread(d, cards.length);
  table.classList.toggle("banks", d.rows === 2);
  table.classList.toggle("short", d.short);
  table.style.setProperty("--w", d.size + "px");
  table.style.setProperty("--label", d.label + "px");
  table.style.setProperty("--pitch", (d.rows === 2 ? d.rowPitch : 0) + "px");
  table.classList.toggle("one-row", cards.length <= 3);
  for (const [i, slot] of slots.entries()) {
    const card = cards[i], btn = hand.children[i];
    const chosen = selected === card.id;
    btn.classList.toggle("chosen", chosen);
    btn.setAttribute("aria-label", (chosen ? "Play " : "Select ") + nameOf(card));
    btn.style.left = `calc(50% + ${slot.x}px)`;
    btn.style.bottom = slot.y + "px";
  }
}

function select(id) {
  if (id !== null && !legal.includes(id)) return;
  selected = id;
  layout();
  $("#announcement").textContent = id == null ? "Selection cleared" :
    `${nameOf(cards.find(c => c.id === id))} selected. Activate again to play.`;
}

function play(id, origin) {
  if (drag || !legal.includes(id) || dialog.open) return;
  selected = null;
  const keyboard = document.activeElement?.matches(".held:focus-visible");
  const before = game.view.state;
  game.move({ action: "play_card", card_id: id });
  afterMove(before, origin ?? hand.querySelector(`[data-id="${id}"] .stock`).getBoundingClientRect());
  if (keyboard) hand.querySelector(":enabled")?.focus({ preventScroll: true });
}

function dealHand() {
  const { state } = game.view;
  cards = game.sorted(state.your_hand, state.trump);
  legal = showing ? [] : (allowed(game.view, "play_card")?.playable_card_ids ?? []);
  hand.innerHTML = cards.map(c => `<button class="held" data-id="${c.id}" ${legal.includes(c.id) ? "" : "disabled"}>
    <span class="stock">${paper(c)}</span>
    <span class="action" aria-hidden="true">Play <b>${mark(c)}</b></span>
  </button>`).join("");
  layout();
}

function paint() {
  const { state, active_seats, phase } = game.view;
  const done = phase === "hand_summary";
  const active = showing || done ? null : active_seats[0];
  turn.remove();
  placeBid();
  for (const s of seats) {
    showBacks(s, state.hand_counts[s]);
  }
  if (active) {
    turn.textContent = active === "You" ? "Your play" : active + "’s play";
    const chair = seatFor(active);
    (chair.querySelector(".camera") ?? chair).append(turn);
  }
  const plays = showing?.plays ?? state.current_trick;
  $("#plays").innerHTML = plays.map(({ card, seat }, i) =>
    `<div class="played ${seat}" role="img" aria-label="${seat} ${i ? "played" : "led"} ${nameOf(card)}">
       ${paper(card)}${i ? "" : '<span class="lead">Led</span>'}
     </div>`).join("");
  $("#self").hidden = !!showing || done;
  const result = $("#outcome");
  result.hidden = !showing && !done;
  result.textContent = showing ? `${showing.winner} won the trick` : "";
  if (done && !showing) {
    result.innerHTML = '<button id="results">See the score</button>';
    $("#results").onclick = () => openPanel("end");
  }
  dealHand();
  $("#announcement").textContent = active ? (active === "You" ? "Your turn" : active + "’s turn") : "";
  schedule();
}

function travel(node, rect, gather) {
  if (!node || reduceMotion.matches) return;
  const r = node.getBoundingClientRect();
  const x = rect.left + rect.width / 2 - r.left - r.width / 2;
  const y = rect.top + rect.height / 2 - r.top - r.height / 2;
  const there = { transform: `translate(${x}px,${y}px) scale(${gather ? .35 : Math.min(1.7, rect.width / r.width)})`, opacity: gather ? 0 : .7 };
  const here = { transform: "none", opacity: 1 };
  node.animate(gather ? [here, there] : [there, here], {
    duration: gather ? 410 : 320, easing: gather ? "ease-in" : "ease-out",
    fill: gather ? "forwards" : "none",
  });
}

function afterMove(before, origin) {
  const { state } = game.view;
  const out = state.out_hands.length > before.out_hands.length;
  const laid = state.laid_hands.length > 0;
  if (!laid && state.completed_tricks.length > before.completed_tricks.length) showing = state.last_trick;
  paint();
  if (out) {
    const seat = state.out_hands.at(-1).seat;
    $("#announcement").textContent = seat + " is out. " + $("#announcement").textContent;
    travel(seatFor(seat).querySelector(".backs"), origin, false);
  } else travel($("#plays .played:last-child"), origin, false);
}

function schedule() {
  clearTimeout(timer);
  if (!game || table.hidden) return;
  for (const a of $("#plays").getAnimations({ subtree: true })) a.cancel();
  if (document.hidden || dialog.open) return;
  if (showing) {
    timer = setTimeout(() => {
      const target = seatFor(showing.winner);
      const destination = target.hidden ? hand : target;
      for (const el of $("#plays").children) travel(el, destination.getBoundingClientRect(), true);
      timer = setTimeout(() => {
        showing = null;
        paint();
        if (game.view.phase === "hand_summary") openPanel("end");
      }, reduceMotion.matches ? 0 : 430);
    }, 2500);
  } else if (game.view.phase === "play" && !game.view.active_seats.includes("You")) {
    timer = setTimeout(() => {
      const origin = seatFor(game.view.active_seats[0]).querySelector(".back:last-child").getBoundingClientRect();
      const before = game.view.state;
      game.advance();
      afterMove(before, origin);
    }, 1050);
  }
}
document.addEventListener("visibilitychange", schedule);

function scoreSheet() {
  const { state, scores } = game.view;
  const { seats, ledger_history: history, last_ledger: ledger } = state;
  const rows = history.length ? history.map(record => record.cumulative_scores) : [scores];
  const headings = seats.map(s => `<th scope="col">${s}</th>`).join("");
  const totals = rows.map(row => `<tr>${seats.map(s => `<td>${row[s]}</td>`).join("")}</tr>`).join("");
  const note = ledger
    ? `You and ${state.auction.high_bidder} ${ledger.bid_made ? "made" : "missed"} the bid of ${ledger.bid_amount} with ${ledger.bidding_team_points} points.`
    : "";
  return `<table aria-label="Running totals"><thead><tr>${headings}</tr></thead><tbody>${totals}</tbody></table>
    ${note ? `<p>${note}</p>` : ""}`;
}

function bidDetails() {
  const { auction, called_partner_label: call, trump, partner_revealed, you_are_partner } = game.view.state;
  const entries = auction.history.map(({ seat, bid }) =>
    `<li><span>${seat}</span><b>${bid.kind === "pass" ? "Pass" : bid.amount}</b></li>`).join("");
  const partner = !you_are_partner ? "" : partner_revealed
    ? `The table knows you’re ${auction.high_bidder}’s partner.`
    : `You hold the ${call}. Only you know you’re ${auction.high_bidder}’s partner.`;
  return `<p>${auction.high_bidder} took the bid for ${auction.high_bid}, chose ${trump} and called the ${call}.</p>
    <ol>${entries}</ol><p>${partner}</p>`;
}

function leave(resumable) {
  table.hidden = true;
  $("#lobby").hidden = false;
  $("#resume").hidden = !resumable || (game.view.phase === "hand_summary" && !showing);
  dialog.close();
  schedule();
  $("#lobby button:not([hidden])").focus();
}

function enter(again) {
  table.hidden = false;
  $("#lobby").hidden = true;
  if (again) start(false, true);
  else { layout(); schedule(); }
  $("#menu").focus();
}
$("#resume").onclick = () => enter(false);
$("#solo").onclick = () => enter(true);

function openPanel(which) {
  if (!game || dialog.open) return;
  $("#title").textContent = panels[which];
  const detail = $("#detail");
  dialog.classList.toggle("sheet", which === "score" || which === "end");
  detail.innerHTML = which === "menu" ? `<button id="return">Back to the table</button>
    <button id="bid-history">Winning bid</button><button id="leave">Leave table</button>`
    : which === "bid" ? bidDetails() : scoreSheet();
  if (which === "end") {
    detail.insertAdjacentHTML("beforeend", '<button id="restart">Play again</button><button id="leave">Leave table</button>');
    $("#restart").onclick = () => { dialog.close(); start(false, true); };
  }
  if (which === "menu") {
    $("#return").onclick = () => dialog.close();
    $("#bid-history").onclick = () => { dialog.close(); openPanel("bid"); };
  }
  if ($("#leave")) $("#leave").onclick = () => leave(true);
  dialog.showModal();
  schedule();
}
$("#menu").onclick = () => openPanel("menu");
$("#score").onclick = () => openPanel("score");
$("#close").onclick = () => dialog.close();
dialog.onclose = schedule;
dialog.onclick = (e) => {
  if (e.target !== dialog) return;
  const r = dialog.getBoundingClientRect();
  if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) dialog.close();
};

function updateDrag(e) {
  const d = drag;
  if (!d || e.pointerId !== d.pointer) return;
  const up = d.y - e.clientY;
  const across = Math.abs(e.clientX - d.x);
  if (!d.moved && Math.max(across, Math.abs(up)) < 12) return;
  d.moved = true;
  d.btn.classList.add("dragging");
  d.btn.style.translate = `0 -${Math.max(0, up)}px`;
  d.btn.classList.toggle("ready", up >= 44 && up > across);
}

function stopDrag(e) {
  if (!drag || (e?.pointerId != null && e.pointerId !== drag.pointer)) return;
  const d = drag;
  drag = null;
  const ready = d.btn.classList.contains("ready");
  const origin = d.btn.querySelector(".stock").getBoundingClientRect();
  d.btn.classList.remove("dragging", "ready");
  d.btn.style.translate = "";
  if (d.btn.hasPointerCapture(d.pointer)) d.btn.releasePointerCapture(d.pointer);
  if (e?.type !== "pointerup") return;
  if (ready) play(d.id, origin);
  else if (!d.moved) d.id === selected ? play(d.id) : select(d.id);
}

hand.onpointerdown = e => {
  const btn = e.target.closest(".held:enabled");
  if (!btn || e.button !== 0 || !e.isPrimary || drag) return;
  drag = { btn, id: +btn.dataset.id, x: e.clientX, y: e.clientY, pointer: e.pointerId };
  btn.setPointerCapture(e.pointerId);
};
hand.onpointermove = updateDrag;
hand.onpointerup = e => { updateDrag(e); stopDrag(e); };
hand.onpointercancel = hand.onlostpointercapture = stopDrag;
hand.onclick = e => {
  const btn = e.target.closest(".held:enabled");
  if (!btn || e.detail !== 0) return;
  const id = +btn.dataset.id;
  id === selected ? play(id) : select(id);
};
hand.onkeydown = e => {
  if (e.repeat && ["Enter", " "].includes(e.key)) e.preventDefault();
};
window.addEventListener("blur", () => stopDrag());
window.addEventListener("keydown", e => {
  if (e.key === "Escape" && !dialog.open && !table.hidden) { stopDrag(); select(null); }
});
table.addEventListener("click", e => {
  if (selected != null && !e.target.closest("button")) select(null);
});
new ResizeObserver(() => { stopDrag(); layout(); }).observe(table);
try {
  const response = await fetch("./target/pitch_study.wasm");
  game = await practice(await response.arrayBuffer());
  const params = new URLSearchParams(location.search);
  if (params.has("home")) leave(false);
  else start(params.has("selected") || params.has("raised"), params.has("lead"));
} catch (error) {
  $("#error").textContent = "The Pitch study couldn’t load. Build the practice engine and reload.";
  $("#error").hidden = false;
  console.error(error);
}
