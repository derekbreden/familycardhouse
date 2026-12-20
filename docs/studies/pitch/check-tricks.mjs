// Run on demand from a fresh, paused tricks.html tab. No app hooks or test server.
import { deal42, recording } from "./deal42.mjs";
import { renderPitch } from "../../../web/games/pitch.js";

const check = (ok, problem) => {
  if (!ok) throw new Error(problem);
};
const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const center = (el) => {
  const b = el.getBoundingClientRect();
  return [b.left + b.width / 2, b.top + b.height / 2];
};

export function compare() {
  const control = (id) => document.getElementById(id);
  check(
    !control("transport").hidden && !document.querySelector("dialog[open]"),
    "Start from a paused recording",
  );
  const start = control("seek").value;
  const layout = document.querySelector("header button[aria-pressed=true]").id;
  const result = [];
  function seek(i) {
    control("seek").value = i;
    control("seek").dispatchEvent(new Event("input"));
  }
  try {
    for (const option of ["seats", "row"]) {
      control(option).click();
      const positions = new Map(),
        changes = [];
      const cards = new Map();
      for (let i = 0; i <= 18; i++) {
        seek(i);
        const field = document.querySelector(".pt-field");
        check(i === 18 ? !field : !!field, `Missing or stale trick at ${i}`);
        const beacons = document.querySelectorAll(".is-turn");
        check(beacons.length === ([5, 10, 14, 17, 18].includes(i) ? 0 : 1), `Turn at ${i}`);
        if (!field) break;
        for (const spot of field.querySelectorAll(".pt-spot")) {
          const { card, player } = spot.dataset;
          const pos = center(spot.firstElementChild);
          const movement = (old) => Math.round(Math.hypot(old[0] - pos[0], old[1] - pos[1]));
          if (cards.has(card)) {
            check(movement(cards.get(card)) <= 1, `A played card moved at ${i}`);
          } else {
            if (positions.has(player)) {
              changes.push({ player, play: i, distance: movement(positions.get(player)) });
            }
            cards.set(card, pos);
            positions.set(player, pos);
          }
        }
        check(cards.size === i, `Play ${i} disappeared`);
      }
      result.push({ layout: option, plays: cards.size, changes });
    }
  } finally {
    control(layout).click();
    seek(start);
  }
  return result;
}

// Check the ordinary hand first, before opening any replay or score views.
async function returnToHand(bytes, handedness) {
  const { game, play, exchange } = await deal42(bytes, true);
  const table = document.createElement("section");
  table.className = "game-root";
  table.style.cssText = "position:fixed;inset:0;z-index:1000;background:#143d32";
  document.body.append(table);
  const one = (selector) => table.querySelector(selector);
  const sent = [];
  function draw(view = game.look("Grandpa")) {
    renderPitch(table, view, {
      seats: view.state.seats.map((id) => ({ id, name: id === "You" ? "Sam" : id })),
      mySeatId: view.seat,
      prefs: { handedness },
      rerender: draw,
      sendAction(action) {
        sent.push(action);
        game.move(action, "Grandpa");
      },
    });
  }
  const jack = () => one('[aria-label="J of Diamonds"]');
  const confirm = () => one(".fch-play-card");
  function checkHand() {
    check(table.querySelectorAll(".fch-fan .rk").length === 2, "Missing held card");
    for (const index of table.querySelectorAll(".fch-fan .rk, .fch-fan .sp")) {
      const hit = document.elementFromPoint(...center(index));
      check(hit?.closest("button") === index.closest("button"), "A corner is covered or off screen");
    }
  }
  try {
    draw(exchange);
    const marks = table.querySelectorAll(".discard-x");
    check(marks.length === 14, "Wrong discard count");
    for (const mark of marks) {
      const hit = document.elementFromPoint(...center(mark));
      check(hit?.closest("button") === mark.closest("button"), "A discard mark is covered");
    }
    draw();
    checkHand();
    const eight = center(one('.fch-fan [aria-label="8 of Hearts"] .rk'));
    jack().click();
    draw();
    checkHand();
    check(!confirm() && one(".is-turn")?.dataset.seat === "You", "Sam is leading");
    play();
    draw();
    checkHand();
    check(document.elementFromPoint(...eight)?.closest("button")?.ariaLabel === "8 of Hearts", "Eight moved");
    check(one(".is-turn")?.dataset.seat === "Grandpa", "Missing handoff");
    const stale = confirm();
    check(stale?.textContent === "Play J♦", "Wrong play offered");
    jack().click();
    stale.click();
    check(sent.length === 0 && confirm().disabled, "Lowering a card played it");
    jack().click();
    const commit = confirm();
    commit.click();
    commit.click();
    check(sent.length === 1 && sent[0].action === "play_card", "Duplicate or absent play");
    check(game.look("Grandpa").state.your_hand[0].face.rank === "eight", "Played the wrong card");
  } finally {
    table.remove();
  }
}

export async function interruptions() {
  const bytes = await (await fetch("./target/pitch_study.wasm")).arrayBuffer();
  for (const side of ["right", "left"]) await returnToHand(bytes, side);
  const table = document.createElement("section");
  table.className = "game-root";
  document.body.append(table);
  const one = (selector) => table.querySelector(selector);
  let landings = 0,
    credits = 0;
  function draw(view) {
    renderPitch(table, view, {
      seats: view.state.seats.map((id) => ({ id, name: id })),
      mySeatId: "You",
      prefs: {},
      sendAction() {},
      rerender() {},
      onCardLand() {
        ++landings;
      },
    });
  }
  try {
    for (const nine of [false, true]) {
      const frames = await recording(bytes, nine);
      const play = (i) => draw(frames[i]);
      const winner = () => one(".pt-field .pt-won")?.dataset.player;
      play(0);
      check(one(".is-turn")?.dataset.seat === "You", "Missing opening lead");
      const count = landings;
      for (let i = 1; i <= 5; i++) play(i);
      play(5);
      check(landings === count + 5, "Repeated snapshot played a card twice");
      check(winner() === "You", "Missing trick one");
      one(".pt-open").click();
      play(6);
      check(one(".pt-book[open] .pt-won")?.dataset.player === "You", "Review closed on next lead");
      check(one(".pt-field .pt-spot")?.dataset.player === "You" && !winner(), "Lead hidden");
      one("dialog").close();
      await delay(20);
      for (let i = 7; i <= 17; i++) {
        play(i);
        const result = frames[i].state;
        if (!result.current_trick.length) check(winner() === result.last_trick.winner, `Last play ${i}`);
      }
      check(!one(".is-turn"), "Score is calling a turn");
      await delay(2400);
      check(!one(".pt-stage") && one(".pt-open"), "Collection failed");
      check(!table.innerText.includes("undefined"), "Missing rank or suit");
      const s = frames[17].state;
      for (const a of s.last_ledger.awards) {
        const source = one(`button.pitch-point-chip[data-card="${a.card.id}"]`);
        check(!!source, "No scoring button for " + a.label);
        source.click();
        const picked = one(".pt-picked");
        check(picked?.dataset.card === String(a.card.id) && picked.dataset.player === a.played_by, a.label);
        const winner = one(".pt-book .pt-won");
        check(winner.dataset.player === a.won_by, "Wrong winner for " + a.label);
        const outlined = Array.from(table.querySelectorAll(".pt-book .pt-spot")).filter(
          (spot) => getComputedStyle(spot.firstElementChild).outlineStyle !== "none",
        );
        check(outlined.length === 1 && outlined[0] === winner, "Two meanings for a winner outline");
        check(picked.querySelector(".pt-credit").textContent.startsWith("+" + a.points + " pt"), "Missing point units");
        credits++;
        one("dialog").close();
        await delay(20);
      }
      // Return with only a new seat snapshot. No animation history survives.
      draw({ ...frames[0], phase: "auction" });
      play(12);
      check(
        !winner() && table.querySelectorAll(".pt-field .pt-spot").length === 2,
        "Stale result on return",
      );
      one(".pt-open").click();
      one('.pt-pages [value="1"]').click();
      check(
        one('.pt-book [data-player="Jo"]')
          .getAttribute("aria-label")
          .includes(nine ? "9♥" : "3♥"),
        "Jo on return",
      );
      one("dialog").close();
      await delay(20);
    }
    return { credits, landings };
  } finally {
    table.remove();
  }
}
