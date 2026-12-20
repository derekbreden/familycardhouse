import '../app.css';
import './solo.css';
import { engine, games } from './engine.mjs';
import { soloTable } from './session.mjs';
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
$('menu').onclick = () => menu.showModal();
$('retry').onclick = () => location.reload();

async function start() {
  const { name, seats } = games[kind];
  $('title').textContent = name;
  document.title = `${name} · Solo · Family Card House`;
  const response = await fetch('solo.wasm');
  if (!response.ok) throw new Error('Game download failed');
  const game = soloTable(kind, await engine(await response.arrayBuffer()));
  const players = seats.map(id => ({ id, name: id }));
  const actions = $('game-actions'), feedback = $('table-feedback');
  let clock;

  function draw(newGame = false) {
    const { view } = game;
    $('summary').textContent = view.summary;
    $('again').hidden = !view.finished;
    actions.replaceChildren();
    renderers[kind](root, view, {
      newGame, seats: players, mySeatId: 'You', onlineSeatIds: seats, video: null,
      prefs: { handedness: 'right', index_size: 'large' },
      rerender: () => { if (game.view === view) draw(); },
      sendAction: action => {
        if (game.view !== view) return;
        // Let the originating control finish clearing its local choices.
        queueMicrotask(() => { if (game.view === view) update(() => game.play(action)); });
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
    if (game.delay == null || document.hidden) return;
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
  function restart(replay) {
    menu.close();
    update(() => game.deal(replay), true);
  }
  $('new').hidden = false;
  $('new').onclick = $('again').onclick = () => restart(false);
  $('replay').hidden = !['pitch', 'bridge'].includes(kind);
  $('replay').onclick = () => restart(true);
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
