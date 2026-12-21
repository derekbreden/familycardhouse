import { renderPitch } from "../../../web/games/pitch.js";
import { pitchDelay } from "../../../web/solo/session.mjs";
import { deal42, recording } from "./deal42.mjs";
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

function styleSeats() {
  for (const pod of felt.querySelectorAll(".fch-seat-pod")) {
    const inner = pod.querySelector(".fch-seat-video-inner");
    inner.innerHTML = portrait(pod.dataset.seat);
    inner.lastElementChild.setAttribute("preserveAspectRatio", "xMidYMid slice");
  }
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
  $("frame").textContent = index === end() ? "Score" : `${index} / ${end()}`;
  $("seek").setAttribute("aria-valuetext", $("frame").textContent);
  $("play").textContent = game ? "Watch replay" : "Play this hand";
  $("transport").hidden = !!game;
  for (const id of ["three", "nine"]) $(id).disabled = !!game;
}

const end = () => movies[0].length - 1;

function draw(seek = false) {
  clearTimeout(timer);
  const frames = movies[Number(nine)];
  let view = game ? game.game.view : frames[index];
  const s = view.state;
  const closed = !!s.last_trick && s.current_trick.length === 0;
  const frozen = !game && !watching && index !== end() && closed;
  const done = view.phase === "hand_summary";
  if (frozen) view = { ...view, active_seats: [] };
  if (!game) view = { ...view, legal_actions: { allowed: [] } };
  updateControls();
  felt.classList.toggle("by-seat", !row);
  renderPitch(felt, view, {
    seats: s.seats.map((id) => ({ id, name: id })),
    mySeatId: "You",
    prefs: {},
    onlineSeatIds: s.seats,
    holdResult: frozen,
    seek,
    newGame: seek,
    onCardLand: land,
    nextHandLabel: "Replay this deal",
    sendAction(action) {
      if (!game) return;
      if (action.action === "next_hand") return start();
      if (view.active_seats[0] !== "You" || game.game.view !== view) return;
      if (action.action === "play_card") game.play(action.card_id);
      else if (["announce_out", "show_off_card"].includes(action.action)) game.game.move(action);
      else return;
      draw();
    },
    rerender: () => draw(),
  });
  if (!stock) styleSeats();
  const tick = () => {
    if (document.hidden || document.querySelector("dialog[open]")) {
      timer = setTimeout(tick, 250);
      return;
    }
    if (game) game.play();
    else if (++index === end()) watching = false;
    draw();
  };
  if (watching || (game && !done && view.active_seats[0] !== "You"))
    timer = setTimeout(tick, pitchDelay(view, game ? null : frames[index - 1]?.state));
}

function jump(i) {
  if (game || !movies) return;
  index = Math.min(end(), Math.max(0, i));
  watching = false;
  draw(true);
}

async function start(step = 0) {
  clearTimeout(timer);
  watching = false;
  game = await deal42(bytes, nine);
  for (let i = 0; i < Math.min(step, end()); ++i) game.play();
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
    document.querySelector("dialog[open]") ||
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
  if (params.has("play")) await start(Number(params.get("step")));
  else {
    jump(Number.isInteger(index) ? index : 5);
    if (index === end() && params.has("focus")) {
      const award = movies[Number(nine)]
        .at(-1)
        .state.last_ledger.awards.find((a) => a.category === params.get("focus"));
      if (award?.card) {
        felt.querySelector('button.pitch-point-chip[data-card="' + award.card.id + '"]')?.click();
      }
    }
  }
} catch (error) {
  felt.textContent = "Run docs/studies/pitch/build.sh to prepare the local practice table, then reload.";
  throw error;
}
