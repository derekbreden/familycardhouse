import { allowed, caption, cardName, practice } from "./deal.mjs";
import { deckDefs, face, jesterHatSvg } from "./deck.mjs";
import { portrait } from "./portraits.mjs";
import { dimensions, spread } from "./spread.mjs";

const $ = (q) => document.querySelector(q);
const table = $("#table"), hand = $("#hand"), dialog = $("dialog");
const seats = ["Grandpa", "May", "Frank", "Jo"];
const nameOf = (c) => c.face.joker ? "Joker" : cardName(c);
const paper = (c) => face(c.face.joker ? { face: { joker: "high" } } : c);
const mark = (c) => c.face.joker ? jesterHatSvg(true) : caption(c);
const seatFor = (seat) => seat === "You" ? $("#self") : document.getElementById(seat);
const turn = document.createElement("span");
turn.className = "turn";
document.body.insertAdjacentHTML("afterbegin", deckDefs);
$("#seats").innerHTML = seats.map(s => `<div class="seat" id="${s}">
  <div class="portrait">${portrait(s)}</div><div class="identity"><b>${s}</b><span class="count"></span></div>
</div>`).join("");

let game, cards, selected, showing, timer, drag;
let legal = [];
const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
const panels = { menu: "Table menu", score: "Scorecard", end: "Hand 1" };

function start(raised = false) {
  clearTimeout(timer);
  showing = selected = drag = null;
  game.reset({ seed: 12356, trumpOnly: true });
  game.move({ action: "bid", amount: 7 }, "Grandpa");
  for (const s of ["May", "Frank", "Jo", "You"]) game.move({ action: "pass" }, s);
  game.move({ action: "choose_trump", suit: "hearts", call_partner_rank: "king" }, "Grandpa");
  for (let i = 0; i < 4; i++) game.advance();
  if (raised) selected = game.view.state.your_hand.find(c => caption(c) === "3♥").id;
  paint();
}

function layout(animate = false) {
  if (!cards) return;
  const inset = parseFloat(getComputedStyle(table).paddingTop) + parseFloat(getComputedStyle(table).paddingBottom);
  const d = dimensions(table.clientWidth, table.clientHeight - inset);
  const slots = spread(d, cards.length, cards.findIndex(c => c.id === selected));
  table.classList.toggle("banks", d.rowPitch > 0);
  table.style.setProperty("--pitch", (cards.length > 3 ? d.rowPitch : 0) + "px");
  table.style.setProperty("--w", d.size + "px");
  table.style.setProperty("--edge", d.edge + "px");
  table.style.setProperty("--lift", d.lift + "px");
  for (const [i, slot] of slots.entries()) {
    const card = cards[i], btn = hand.children[i];
    const active = selected === card.id;
    const old = btn.querySelector(".stock").getBoundingClientRect();
    const next = slots[i + 1];
    const reveal = next && Math.abs(next.y - slot.y) < 20 ? next.x - slot.x - (cards[i + 1].id === selected ? d.edge : 0) : d.size;
    btn.classList.toggle("raised", active);
    btn.classList.toggle("covered", !active && reveal < d.size * .68);
    btn.classList.toggle("overlapped", !active && reveal < d.size * .97);
    btn.setAttribute("aria-label", (active ? "Play " : "Select ") + nameOf(card));
    btn.style.left = `calc(50% + ${slot.x}px)`;
    btn.style.setProperty("--tilt", slot.tilt + "deg");
    btn.style.setProperty("--dy", slot.y + "px");
    if (animate && !reduceMotion.matches) {
      const item = btn.querySelector(".stock");
      const pos = item.getBoundingClientRect();
      item.animate([
        { translate: `${old.x - pos.x}px ${old.y - pos.y}px` },
        { translate: "0 0" },
      ], { duration: 180, easing: "ease-out" });
    }
  }
}

function select(id) {
  if (id !== null && !legal.includes(id)) return;
  selected = id;
  layout(true);
  $("#announcement").textContent = id == null ? "Selection cleared" :
    `${nameOf(cards.find(c => c.id === id))} selected. Activate again to play.`;
}

function play(id, origin) {
  if (drag || !legal.includes(id) || dialog.open) return;
  selected = null;
  const keyboard = document.activeElement?.matches(".held:focus-visible");
  game.move({ action: "play_card", card_id: id });
  afterMove(origin ?? hand.querySelector(`[data-id="${id}"] .stock`).getBoundingClientRect());
  if (keyboard) hand.querySelector(":enabled")?.focus({ preventScroll: true });
}

function dealHand() {
  const { state } = game.view;
  cards = game.sorted(state.your_hand, "hearts");
  legal = showing ? [] : (allowed(game.view, "play_card")?.playable_card_ids ?? []);
  hand.innerHTML = cards.map(c => `<button class="held" data-id="${c.id}" ${legal.includes(c.id) ? "" : "disabled"}>
    <span class="stock">${paper(c)}</span>
    <span class="action" aria-hidden="true">Play <b>${mark(c)}</b></span>
  </button>`).join("");
  layout();
}

function paint() {
  const { state, scores, active_seats, phase } = game.view;
  const done = phase === "hand_summary";
  const active = showing || done ? null : active_seats[0];
  turn.remove();
  for (const s of seats) {
    const n = state.hand_counts[s];
    seatFor(s).querySelector(".count").textContent = n === 0 ? "Out" : n === 1 ? "1 card" : n + " cards";
  }
  if (active) {
    turn.textContent = active === "You" ? "Your turn" : "Turn";
    seatFor(active).append(turn);
  }
  $("#trick").textContent = "Trick " + (showing?.number ?? state.trick_number);
  $("#score b").textContent = scores.You;
  const plays = showing?.plays ?? state.current_trick;
  $("#plays").innerHTML = plays.map(({ card, seat }, i) =>
    `<div class="played ${seat}" role="img" aria-label="${seat} ${i ? "played" : "led"} ${nameOf(card)}">
       ${paper(card)}${i ? "" : '<span class="lead">Led</span>'}
     </div>`).join("");
  $("#self").hidden = !!showing || done;
  const result = $("#outcome");
  result.hidden = !showing && !done;
  result.textContent = showing ? `${showing.winner} won trick ${showing.number}` : "";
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

function afterMove(origin) {
  if (!game.view.state.current_trick.length) showing = game.view.state.last_trick;
  paint();
  travel($("#plays .played:last-child"), origin, false);
}

function schedule() {
  clearTimeout(timer);
  if (!game) return;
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
      const origin = seatFor(game.view.active_seats[0]).getBoundingClientRect();
      game.advance();
      afterMove(origin);
    }, 1050);
  }
}
document.addEventListener("visibilitychange", schedule);

function openPanel(which) {
  if (!game || dialog.open) return;
  const { scores, state } = game.view;
  const ledger = state.last_ledger;
  $("#title").textContent = panels[which];
  const names = ["You", ...seats];
  const lines = names.map(s => `<li>${s}<b>${scores[s]}</b></li>`).join("");
  const summary = ledger ? `<p>You and Grandpa ${ledger.bid_made ? "made" : "missed"} the bid of 7 with ${ledger.bidding_team_points} points.</p>` : "";
  const detail = $("#detail");
  detail.innerHTML = which === "menu"
    ? `<p>Solo Pitch · 13 points</p><button id="resume">Back to the table</button>`
    : `${summary}<ul>${lines}</ul>`;
  if (which !== "score") {
    detail.insertAdjacentHTML("beforeend", '<button id="restart">Play this hand again</button>');
    $("#restart").onclick = () => { dialog.close(); start(); };
  }
  if ($("#resume")) $("#resume").onclick = () => dialog.close();
  dialog.showModal();
  schedule();
}
$("#menu").onclick = () => openPanel("menu");
$("#score").onclick = () => openPanel("score");
$("#close").onclick = () => dialog.close();
dialog.onclose = schedule;
dialog.onclick = (e) => {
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
  if (e.key === "Escape" && !dialog.open) { stopDrag(); select(null); }
});
table.addEventListener("click", e => {
  if (selected != null && !e.target.closest("button, #hand")) select(null);
});
new ResizeObserver(() => { stopDrag(); layout(); }).observe(table);
try {
  const response = await fetch("./target/pitch_study.wasm");
  game = await practice(await response.arrayBuffer());
  start(new URLSearchParams(location.search).has("raised"));
} catch (error) {
  $("#error").textContent = "The Pitch study couldn’t load. Build the practice engine and reload.";
  $("#error").hidden = false;
  console.error(error);
}
