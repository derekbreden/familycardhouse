// Run from a paused Deal 42 recording, without a test server or app hooks.
import { deal42, recording } from "./deal42.mjs";
import { renderPitch } from "../../../web/games/pitch.js";

function check(ok, problem) {
  if (!ok) throw new Error(problem);
}
const center = (el) => {
  const b = el.getBoundingClientRect();
  return [b.left + b.width / 2, b.top + b.height / 2];
};

export function compare() {
  const control = (id) => document.getElementById(id);
  check(!control("transport").hidden && !document.querySelector("dialog[open]"), "Start from a paused recording");
  const start = control("seek").value;
  const layout = document.querySelector("header .choice button[aria-pressed=true]").id;
  const result = [];
  function seek(i) {
    control("seek").value = i;
    control("seek").dispatchEvent(new Event("input"));
  }
  try {
    for (const option of ["seats", "row"]) {
      control(option).click();
      const positions = new Map(), cards = new Map(), changes = [];
      const end = Number(control("seek").max);
      for (let i = 0; i <= end; i++) {
        seek(i);
        const field = document.querySelector(".pc-trick");
        check(i === end ? !field : !!field, "Missing or stale trick at " + i);
        const beacons = document.querySelectorAll(".pc-turn");
        check(beacons.length === ([5, 10, 15, 19, 20].includes(i) ? 0 : 1), "Turn at " + i);
        if (!field) break;
        for (const spot of field.querySelectorAll(".pt-spot")) {
          const { card, player } = spot.dataset;
          const pos = center(spot.firstElementChild);
          const movement = (old) => Math.round(Math.hypot(old[0] - pos[0], old[1] - pos[1]));
          if (!cards.has(card) && positions.has(player)) {
            changes.push({ player, play: i, distance: movement(positions.get(player)) });
          }
          if (option === "seats" && cards.has(card)) {
            check(movement(cards.get(card)) <= 1, "A played card moved at " + i);
          }
          cards.set(card, pos);
          positions.set(player, pos);
        }
        const declarations = document.querySelectorAll(".pc-out").length;
        check(cards.size + declarations === i, "Play or declaration disappeared at " + i);
      }
      result.push({ layout: option, plays: cards.size, changes });
    }
  } finally {
    control(layout).click();
    seek(start);
  }
  return result;
}

function round(table, view, options) {
  renderPitch(table, view, {
    seats: view.state.seats.map((id) => ({ id, name: id === "You" && view.seat !== id ? "Sam" : id })),
    mySeatId: view.seat,
    prefs: {},
    sendAction() {},
    rerender() {},
    ...options,
  });
}

function verifyCounts(table, view) {
  for (const chair of table.querySelectorAll(".pc-chair")) {
    const seat = chair.querySelector(".fch-seat-pod").dataset.seat;
    const count = view.state.hand_counts[seat];
    const backs = chair.querySelector(".pc-backs");
    check(backs.querySelectorAll(".back").length === count, "Wrong physical count for " + seat);
    check(backs.getAttribute("aria-label").includes(count + " card"), "Wrong accessible count for " + seat);
  }
}

// A real holder who looks away, returns and sees the called jack as the
// only legal card. A stale double-click must never play the next card.
async function returnToHand(table, bytes, handedness) {
  const { game, play } = await deal42(bytes, true);
  const sent = [];
  function draw(reset = false) {
    const view = game.look("Grandpa");
    round(table, view, {
      newGame: reset,
      prefs: { handedness },
      rerender: () => draw(),
      sendAction(action) {
        sent.push(action);
        game.move(action, "Grandpa");
        draw();
      },
    });
    verifyCounts(table, view);
  }
  const cards = () => [...table.querySelectorAll(".pc-held")];
  const jack = () => cards().find(c => c.getAttribute("aria-label").includes("jack of diamonds"));
  draw(true);
  check(cards().length === 6 && jack().disabled, "Six cards while the bidder leads");
  play();
  draw(true);
  check(cards().length === 6 && !jack().disabled, "The call was not offered on return");
  check(cards().filter(c => !c.disabled).length === 1, "A second first-trick reply was offered");
  const from = center(jack());
  jack().click();
  draw();
  check(jack().classList.contains("chosen") && !sent.length, "Refresh lost the private selection");
  const commit = jack();
  check(Math.hypot(...center(commit).map((n, i) => n - from[i])) < 1, "Second press moved");
  commit.click();
  commit.click();
  check(sent.length === 1 && sent[0].action === "play_card", "Duplicate or absent play");
  check(!jack() && cards().length === 5, "The wrong card left the hand");
}

export async function interruptions() {
  const bytes = await (await fetch("./target/pitch_study.wasm")).arrayBuffer();
  const table = document.createElement("section");
  table.className = "game-root";
  table.style.cssText = "position:fixed;inset:0;z-index:1000;background:#143d32";
  document.body.append(table);
  const one = (selector) => table.querySelector(selector);
  const book = () => document.querySelector(".pt-book[open]");
  let landings = 0, credits = 0, review;
  try {
    for (const side of ["right", "left"]) await returnToHand(table, bytes, side);
    for (const nine of [false, true]) {
      const frames = await recording(bytes, nine);
      const play = (i, reset = false) => {
        const view = frames[i];
        round(table, view, {
          newGame: reset,
          holdResult: !!view.state.last_trick && !view.state.current_trick.length && view.phase === "play",
          setTableMenuContent(_, [button]) { review = button; },
          onCardLand() { ++landings; },
        });
        verifyCounts(table, view);
      };
      const winner = () => one(".pc-trick .pt-won")?.dataset.player;
      play(0, true);
      check(one(".pc-self .pc-turn"), "Missing opening lead");
      const count = landings;
      for (let i = 1; i <= 5; i++) play(i);
      play(5);
      check(landings === count + 5, "Repeated snapshot played a card twice");
      check(winner() === "You", "Missing trick one");
      review.click();
      play(6);
      check(book()?.querySelector(".pt-won")?.dataset.player === "You", "Review closed on next lead");
      check(one(".pc-trick .pt-spot")?.dataset.player === "You" && !winner(), "Lead hidden");
      book().close();
      await new Promise(resolve => setTimeout(resolve, 20));
      for (let i = 7; i < frames.length; i++) {
        play(i);
        const { state, phase } = frames[i];
        if (phase === "play" && !state.current_trick.length) {
          check(winner() === state.last_trick.winner, "Last play at " + i);
        }
      }
      check(landings === count + 17, "An out entered the trick");
      check(!one(".pc-turn") && !one(".pc-trick"), "A stale turn carried into the score");
      check(one(".pc-away") && table.querySelectorAll(".pc-open-fan").length === 3, "Missing open hands");
      const state = frames.at(-1).state;
      for (const a of state.last_ledger.awards) {
        const source = one('button.pitch-point-chip[data-card="' + a.card.id + '"]');
        check(source, "No scoring button for " + a.label);
        source.click();
        const picked = book()?.querySelector(".pt-picked");
        check(picked?.dataset.card === String(a.card.id) && picked.dataset.player === a.played_by, a.label);
        const trick = state.completed_tricks.find(t => t.plays.some(p => p.card.id === a.card.id));
        check(book().querySelector(".pt-won").dataset.player === trick.winner, "Wrong winner for " + a.label);
        const credit = picked.querySelector(".pt-credit").textContent;
        check(credit.startsWith("+" + a.points + " pt"), "Missing point units");
        if (trick.winner !== a.won_by) check(credit.includes(a.won_by), "Missing Low recipient");
        credits++;
        book().close();
        await new Promise(resolve => setTimeout(resolve, 20));
      }
      play(12, true);
      check(!winner() && table.querySelectorAll(".pc-trick .pt-spot").length === 2, "Stale result on return");
      review.click();
      book().querySelector('.pt-pages [value="1"]').click();
      check(book().querySelector('[data-player="Jo"]').getAttribute("aria-label").includes(nine ? "9♥" : "3♥"), "Jo on return");
      book().close();
      await new Promise(resolve => setTimeout(resolve, 20));
    }
    return { credits, landings };
  } finally {
    book()?.close();
    table.remove();
  }
}
