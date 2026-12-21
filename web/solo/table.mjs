import '../app.css';
import './solo.css';
import '../games/deck.css';
import { engine, games } from './engine.mjs';
import { soloTable } from './session.mjs';
import { loadSetup, saveSetup, tableSetup } from './setup.mjs';
import { openRules, summarizeRules, gamePiece } from '../rules-ui.js';
import { loadPrefs, applyPrefs, openDeck, confirmChoice, tableMenu } from '../settings.js';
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
  $('title').textContent = name;
  const tools = tableMenu(menu, { solo: true, gamePiece, summarizeRules });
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
  const feedback = $('table-feedback');
  let clock, leaving = false;

  function draw(newGame = false) {
    const { view, seats } = game;
    const players = seats.map(id => ({ id, name: id === 'You' && prefs.display_name || id }));
    const summary = $('summary');
    if (kind === 'pitch' && view.phase.startsWith('choose_trump')) {
      const winner = view.active_seats[0];
      summary.textContent = winner === 'You' ? 'You won the bid. Choose trump.' : winner + ' won the bid and is choosing trump.';
    } else summary.textContent = view.summary;
    $('again').hidden = !view.finished || kind === 'pitch';
    tools.update(view, name, seats.length, null, newGame);
    renderers[kind](root, view, {
      newGame, summary, seats: players, mySeatId: 'You', onlineSeatIds: seats, video: null, prefs,
      playAgain: () => restart(false),
      rerender: () => { if (game.view === view) draw(); },
      sendAction: action => {
        if (game.view !== view) return;
        // Let the originating control finish clearing its local choices.
        queueMicrotask(() => { if (game.view === view) update(() => game.play(action)); });
      },
      setScoreSheet: tools.setScoreSheet,
      setTableMenuContent: tools.setTableMenuContent,
      closeTableMenu: () => menu.close(),
    });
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
  function confirmEnd(title, action, message) {
    return game.view.finished || confirmChoice({ title, action, message, danger: true });
  }
  async function restart(replay) {
    if (replay && !await confirmEnd('Replay this deal?', 'Replay',
      'Play the same cards again from the score at the start of this deal.')) return;
    menu.close();
    update(() => game.deal(replay), true);
  }

  $('menu').disabled = false;
  $('menu').onclick = () => { tools.open(); schedule(); };
  $('deck').onclick = () => openDeck({
    kind, prefs, solo: true,
    onChange: next => { prefs = next; draw(); },
  });
  const current = () => ({ kind, name, rules: game.view.state.rules, seatCount: game.seats.length });
  $('rules').onclick = () => openRules({
    ...current(), readOnly: true, trump: game.view.state.trump,
  });
  $('new').onclick = () => openRules({
    ...current(), solo: true, newGame: true, saveLabel: ['tiles', 'rolling_green'].includes(kind) ? 'Start' : 'Deal',
    onSave: async (rules, seatCount) => {
      if (!await confirmEnd('Start a new game?', 'Start game',
        'This ends your current game of ' + name + ' and clears the score.')) return false;
      const next = tableSetup(kind, { rules, seatCount });
      game = soloTable(kind, ask, next);
      saveSetup(kind, next);
      menu.close();
      draw(true);
      schedule();
    },
  });
  $('again').onclick = () => restart(false);
  $('replay').onclick = () => restart(true);
  async function leaveFor(url) {
    if (!await confirmEnd('End this solo game?', 'End game',
      'Your ' + name + ' score and current game will be cleared.')) return;
    leaving = true;
    location.assign(url);
  }
  if (window.fchNative) window.addEventListener('fch:join', event => leaveFor(event.detail));
  $('choose-game').onclick = () => leaveFor('../index.html#solo');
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
