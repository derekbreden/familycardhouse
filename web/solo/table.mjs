import '../app.css';
import './solo.css';
import { engine, games } from './engine.mjs';
import { soloTable } from './session.mjs';
import { loadSetup, saveSetup, tableSetup } from './setup.mjs';
import { openRules, summarizeRules } from '../rules-ui.js';
import { loadPrefs, applyPrefs, openDeck, confirmChoice } from '../settings.js';
import { renderPitch } from '../games/pitch.js';
import { renderCribbage } from '../games/cribbage.js';
import { renderBridge } from '../games/bridge.js';
import { renderRollingGreen } from '../games/rolling_green.js';
import { renderTiles } from '../games/tiles.js';
import { renderNerts } from '../games/nerts.js';

const renderers = {
  pitch: renderPitch, cribbage: renderCribbage, bridge: renderBridge,
  nerts: renderNerts, rolling_green: renderRollingGreen, tiles: renderTiles,
};
const $ = id => document.getElementById(id);
const menu = $('pause'), root = $('game-root');
const kind = new URLSearchParams(location.search).get('game');
$('retry').onclick = () => location.reload();

async function start() {
  const { name } = games[kind];
  $('title').textContent = $('pause-title').textContent = name;
  document.title = `${name} · Solo · Family Card House`;
  await window.fchNativeReady;
  let prefs = loadPrefs();
  applyPrefs(prefs);
  const response = await fetch('solo.wasm');
  if (!response.ok) throw new Error('Game download failed');
  const ask = await engine(await response.arrayBuffer());
  let game;
  try {
    game = soloTable(kind, ask, loadSetup(kind));
  } catch {
    game = soloTable(kind, ask, tableSetup(kind));
    saveSetup(kind, tableSetup(kind));
  }
  const actions = $('game-actions'), feedback = $('table-feedback');
  let clock, leaving = false;

  function draw(newGame = false) {
    const { view, seats } = game;
    const players = seats.map(id => ({ id, name: id === 'You' && prefs.display_name || id }));
    $('summary').textContent = view.summary;
    const seating = kind === 'pitch' ? `${seats.length}-handed · ` : '';
    $('rule-summary').textContent = seating + summarizeRules(kind, view.state.rules, seats.length);
    $('again').hidden = !view.finished;
    $('new').hidden = view.finished;
    $('score').hidden = true;
    actions.replaceChildren();
    renderers[kind](root, view, {
      newGame, seats: players, mySeatId: 'You', onlineSeatIds: seats, video: null, prefs,
      rerender: () => { if (game.view === view) draw(); },
      sendAction: action => {
        if (game.view !== view) return;
        // Let the originating control finish clearing its local choices.
        queueMicrotask(() => { if (game.view === view) update(() => game.play(action)); });
      },
      setScoreSheet: open => {
        $('score').hidden = false;
        $('score').onclick = () => { menu.close(); open(); };
      },
      setTableMenuContent: (_, nodes) => actions.replaceChildren(...[nodes].flat().filter(Boolean)),
      closeTableMenu: () => menu.close(),
    });
    if (kind === 'pitch') {
      // Keep the hand and the Play control steady when the first trick ends.
      const bar = root.querySelector('.fch-context-bar');
      $('hand-controls').replaceChildren(...root.querySelectorAll('.fch-context-bar > button'));
      if (bar && !bar.childElementCount) bar.remove();
    }
  }
  function schedule() {
    clearTimeout(clock);
    if (game.delay == null || document.hidden || menu.open) return;
    clock = setTimeout(() => {
      if (document.hidden) return;
      if (document.querySelector('dialog[open], .paper-pad-backdrop')) return schedule();
      update(() => game.step());
    }, game.delay);
  }
  function update(move, newGame = false) {
    feedback.textContent = '';
    try {
      if (move() === false) return;
      draw(newGame);
      schedule();
    } catch (error) {
      feedback.textContent = error.message;
      console.error(error);
    }
  }
  function confirmEnd(title, action, message = 'This ends the current game and clears its scores.') {
    return game.view.finished || confirmChoice({ title, action, message, danger: true });
  }
  async function restart(replay) {
    const ok = replay
      ? await confirmEnd('Replay this deal?', 'Replay', 'This puts the cards and scores back where they were at the start of this deal.')
      : await confirmEnd('Start a new game?', 'Start again');
    if (!ok) return;
    menu.close();
    update(() => game.deal(replay), true);
  }

  $('menu').disabled = false;
  $('menu').onclick = () => { menu.showModal(); schedule(); };
  $('deck').onclick = () => openDeck({
    kind, prefs, solo: true,
    onChange: next => { prefs = next; draw(); },
  });
  $('rules').onclick = () => openRules({
    kind, name, rules: game.view.state.rules, seatCount: game.seats.length, solo: true,
    onSave: async (rules, seatCount) => {
      if (!await confirmEnd('Play with these rules?', 'Start a new game')) return false;
      const next = tableSetup(kind, { rules, seatCount });
      game = soloTable(kind, ask, next);
      saveSetup(kind, next);
      menu.close();
      draw(true);
      schedule();
    },
  });
  $('new').onclick = $('again').onclick = () => restart(false);
  $('replay').hidden = !['pitch', 'bridge'].includes(kind);
  $('replay').onclick = () => restart(true);
  async function leaveFor(url) {
    if (!await confirmEnd(`Leave ${name}?`, 'Leave game')) return;
    leaving = true;
    location.assign(url);
  }
  if (window.fchNative) window.addEventListener('fch:join', event => leaveFor(event.detail));
  for (const link of menu.querySelectorAll('a')) {
    link.onclick = async event => {
      event.preventDefault();
      await leaveFor(link.href);
    };
  }
  window.addEventListener('beforeunload', event => {
    if (!leaving && !game.view.finished) {
      event.preventDefault();
      event.returnValue = true;
    }
  });
  document.addEventListener('visibilitychange', schedule);
  menu.addEventListener('close', schedule);
  draw(true);
  schedule();
}

if (!Object.hasOwn(renderers, kind)) {
  location.replace('../index.html#solo');
} else {
  start().catch(error => {
    console.error(error);
    if ($('loading')) {
      $('loading').textContent = 'The game couldn’t load. Check your connection and try again.';
      $('retry').hidden = false;
    } else {
      $('table-feedback').textContent = error.message;
    }
  });
}
