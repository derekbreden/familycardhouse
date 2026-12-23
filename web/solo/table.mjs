import '../app.css';
import './solo.css';
import { engine, games } from './engine.mjs';
import { soloTable } from './session.mjs';
import { loadSetup, saveSetup, tableSetup } from './setup.mjs';
import { openRules, summarizeRules, gamePiece } from '../rules-ui.js';
import { loadPrefs, applyPrefs, openSettings, confirmChoice, tableMenu } from '../settings.js';
import { renderPitch } from '../games/pitch.js';
import { renderCribbage } from '../games/cribbage.js';
import { renderBridge } from '../games/bridge.js';
import { renderRollingGreen } from '../games/rolling_green.js';
import { renderTiles } from '../games/tiles.js';
import { renderNerts } from '../games/nerts.js';
import { clearTableToast } from '../games/table.js';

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
  document.body.dataset.game = kind;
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
    if (newGame) clearTableToast(root, { resetKey: true });
    const { view, seats } = game;
    const players = seats.map(id => ({ id, name: id === 'You' && prefs.display_name || id }));
    const summary = $('summary');
    if (kind === 'pitch' && view.phase.startsWith('choose_trump')) {
      const winner = view.active_seats[0];
      const winnerName = players.find(p => p.id === winner)?.name || winner;
      summary.textContent = winner === 'You'
        ? (prefs.display_name ? prefs.display_name + ' won the bid. Choose trump.' : 'You won the bid. Choose trump.')
        : winnerName + ' won the bid and is choosing trump.';
    } else {
      summary.textContent = players.reduce(
        (text, seat) => seat.id === seat.name
          ? text
          : text.replace(new RegExp('\\b' + seat.id.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '\\b', 'g'), () => seat.name),
        view.summary || '',
      );
    }
    $('again').hidden = !view.finished || kind === 'pitch';
    tools.update(view, name, seats.length, null, newGame, prefs);
    renderers[kind](root, view, {
      newGame, summary, seats: players, mySeatId: 'You', onlineSeatIds: seats, video: null, prefs,
      playAgain: () => restart(false),
      rerender: () => { if (game.view === view) draw(); },
      sendAction: action => {
        if (game.view !== view) return;
        // Let the originating control finish clearing its local choices.
        queueMicrotask(() => { if (game.view === view) update(() => game.play(action)); });
      },
      setScoreSheet: (open) => {
        tools.setScoreSheet(open);
        const scoresBtn = $('tiles-scores');
        if (scoresBtn) {
          const showTilesScores = kind === 'tiles' && Boolean(open);
          scoresBtn.hidden = !showTilesScores;
          scoresBtn.onclick = showTilesScores ? open : null;
        }
      },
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
  function restart(replay) {
    if (!game.view.finished) return;
    menu.close();
    update(() => game.deal(replay), true);
  }

  $('menu').disabled = false;
  $('menu').onclick = () => { tools.open(); schedule(); };
  $('settings-btn').onclick = () => openSettings({
    kind, prefs, solo: true,
    onChange: next => { prefs = next; draw(); },
  });
  const current = () => ({ kind, name, rules: game.view.state.rules, seatCount: game.seats.length });
  $('rules').onclick = () => openRules({
    ...current(), readOnly: true, trump: game.view.state.trump,
  });
  $('again').onclick = () => restart(false);
  $('replay').onclick = () => restart(true);
  async function leaveFor(url) {
    if (!game.view.finished && !await confirmChoice({
      title: 'End this game of ' + name + '?', action: 'End game', cancel: 'Keep playing', danger: true,
      message: 'Your current game and score will be cleared.',
    })) return;
    leaving = true;
    location.replace(url);
  }
  if (window.fchNative) window.addEventListener('fch:join', event => leaveFor(event.detail));
  $('menu-exit').onclick = () => leaveFor('../index.html#solo');
  window.addEventListener('beforeunload', event => {
    if (!leaving && !game.view.finished) {
      event.preventDefault();
      event.returnValue = true;
    }
  });
  document.addEventListener('visibilitychange', schedule);
  menu.addEventListener('close', schedule);
  // Resume bots promptly when any modal dialog (Trick Book, Score Sheet, Rolling Green spreads, etc.) closes.
  document.addEventListener('close', (e) => {
    if (e.target?.tagName === 'DIALOG') schedule();
  }, true);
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
