import { renderPitch } from "../../../web/games/pitch.js";
import { orderPitchHand } from "../../../web/games/common.js";
import { deal42, recording } from "./deal42.mjs";
import { face } from "./deck.mjs";
import { portrait } from "./portraits.mjs";

const $ = (id) => document.getElementById(id);
const felt = $("felt");
const params = new URLSearchParams(location.search);
let row = params.get("layout") === "row";
let nine = params.get("jo") === "9";
let timer,
  sound,
  audio,
  movies,
  bytes,
  game,
  watching = false;
let index = Number(params.get("step") ?? 5);
const pressed = (id, yes) => $(id).setAttribute("aria-pressed", String(yes));
const stock = params.has("stock");

function paper(card) {
  const el = document.createElement("div");
  el.className = "stock";
  el.innerHTML = face(card);
  return el;
}

// A short paper brush and a quieter low tap. No recording or network access.
function land() {
  if (!sound || audio.state !== "running") return;
  const buffer = audio.createBuffer(1, Math.ceil(audio.sampleRate * 0.15), audio.sampleRate);
  const data = buffer.getChannelData(0);
  let low = 0;
  for (let i = 0; i < data.length; i++) {
    const t = i / audio.sampleRate;
    low = low * 0.77 + 0.23 * (Math.random() * 2 - 1);
    data[i] = (0.48 * low + 0.09 * Math.sin(2 * Math.PI * 158 * t)) * Math.exp(-34 * t);
  }
  const brush = audio.createBufferSource();
  brush.buffer = buffer;
  brush.connect(audio.destination);
  brush.start(audio.currentTime + (matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : 0.17));
}

function styleSeats(view) {
  for (const pod of felt.querySelectorAll(".fch-seat-pod")) {
    const seat = pod.dataset.seat;
    const inner = pod.querySelector(".fch-seat-video-inner");
    if (seat !== "You") inner.innerHTML = portrait(seat);
    else {
      inner.textContent = "You";
      const name = pod.querySelector(".fch-seat-name");
      name.lastChild.textContent = "Dealer";
    }
  }
  const cards = orderPitchHand(view.state.your_hand, { trumpSuit: view.state.trump });
  felt.querySelectorAll(".fch-fan-slot button").forEach((el, i) => {
    el.innerHTML = face(cards[i].card);
    el.disabled = view.active_seats[0] !== "You";
  });
}

function updateControls() {
  pressed("three", !nine);
  pressed("nine", nine);
  pressed("seats", !row);
  pressed("row", row);
  $("back").disabled = index === 0;
  $("next").disabled = index === end();
  $("watch").setAttribute(
    "aria-label",
    watching ? "Pause" : index === end() ? "Play again" : "Play recording",
  );
  $("symbol").setAttribute("d", watching ? "M7 5v14h3V5zM14 5v14h3V5z" : "M6 4 19 12 6 20z");
  $("seek").max = end();
  $("seek").value = index;
  $("frame").textContent = index === end() ? "Score" : `${index} / ${end() - 1}`;
  $("seek").setAttribute("aria-valuetext", $("frame").textContent);
  $("play").textContent = game ? "Watch replay" : "Play this hand";
  $("transport").hidden = !!game;
  for (const id of ["three", "nine"]) $(id).disabled = !!game;
}

const end = () => movies[0].length;

function draw(seek = false) {
  clearTimeout(timer);
  const frames = movies[Number(nine)];
  let view = game ? game.game.view : frames[Math.min(index, end() - 1)];
  const s = view.state;
  const closed = !!s.last_trick && s.current_trick.length === 0;
  const frozen = !game && !watching && index !== end() && closed;
  const done = view.phase === "hand_summary";
  // The last card and the score use the same authoritative engine snapshot.
  // Pause on the card before advancing the recording to the score.
  if (frozen) view = { ...view, active_seats: [], phase: "play", state: { ...s, last_ledger: null } };
  if (!game) view = { ...view, legal_actions: { allowed: [] } };
  updateControls();
  renderPitch(felt, view, {
    seats: s.seats.map((id) => ({ id, name: id })),
    mySeatId: "You",
    prefs: {},
    onlineSeatIds: s.seats,
    trickLayout: row ? "row" : "seats",
    trickFace: stock ? undefined : paper,
    holdResult: frozen,
    seek,
    onCardLand: land,
    nextHandLabel: "Replay this deal",
    sendAction(action) {
      if (!game) return;
      if (action.action === "next_hand") return start();
      if (action.action === "play_card" && view.active_seats[0] === "You") {
        game.play(action.card_id);
        draw();
      }
    },
    rerender: () => draw(),
  });
  if (!stock) styleSeats(view);
  else {
    const name = felt.querySelector(".is-self .fch-seat-name");
    if (name) name.lastChild.textContent = "You";
  }
  if (!game) {
    for (const card of felt.querySelectorAll(".fch-fan button")) card.disabled = true;
  }
  const tick = () => {
    if (felt.querySelector("dialog[open]")) {
      timer = setTimeout(tick, 250);
      return;
    }
    if (game) game.play();
    else if (++index === end()) watching = false;
    draw();
  };
  if (watching || (game && !done && view.active_seats[0] !== "You"))
    timer = setTimeout(tick, closed ? 2950 : 1070);
}

function jump(i) {
  if (game || !movies) return;
  index = Math.min(end(), Math.max(0, i));
  watching = false;
  draw(true);
}

async function start() {
  clearTimeout(timer);
  watching = false;
  game = await deal42(bytes, nine);
  draw(true);
}

$("sound").onclick = async () => {
  audio ??= new AudioContext();
  await audio.resume();
  sound = !sound;
  pressed("sound", sound);
  land();
};
$("back").onclick = () => jump(index - 1);
$("next").onclick = () => jump(index + 1);
$("seek").oninput = (e) => jump(Number(e.target.value));
$("watch").onclick = () => {
  if (index === end()) index = 0;
  watching = !watching;
  draw(!watching || index === 0);
};
$("play").onclick = () => {
  if (!game) return start();
  game = null;
  jump(0);
};
for (const id of ["seats", "row", "three", "nine"])
  $(id).onclick = () => {
    if (id === "seats" || id === "row") {
      row = id === "row";
      draw();
    } else {
      nine = id === "nine";
      jump(index);
    }
  };

document.addEventListener("keydown", (e) => {
  if (
    game ||
    felt.querySelector("dialog[open]") ||
    e.target.matches("input") ||
    e.metaKey ||
    e.altKey ||
    e.ctrlKey
  )
    return;
  if (e.key === "ArrowLeft") jump(index - 1);
  if (e.key === "ArrowRight") jump(index + 1);
  if (e.key === " " && !e.target.matches("button")) {
    e.preventDefault();
    $("watch").click();
  }
});

try {
  const response = await fetch("./target/pitch_study.wasm", { cache: "no-store" });
  if (!response.ok) throw new Error("Study engine unavailable");
  bytes = await response.arrayBuffer();
  movies = await Promise.all([recording(bytes, false), recording(bytes, true)]);
  if (params.has("play")) await start();
  else {
    jump(Number.isInteger(index) ? index : 5);
    if (index === end() && params.has("focus")) {
      const award = movies[Number(nine)]
        .at(-1)
        .state.last_ledger.awards.find((a) => a.category === params.get("focus"));
      if (award?.card) {
        felt.querySelector(".pt-open").click();
        felt.querySelector('.pt-award[value="' + award.card.id + '"]')?.click();
      }
    }
  }
} catch (error) {
  felt.textContent = "Run docs/studies/pitch/build.sh to prepare the local practice table, then reload.";
  throw error;
}
