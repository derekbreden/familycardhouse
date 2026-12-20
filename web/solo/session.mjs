import { games } from './engine.mjs';
import { choose } from './opponents.mjs';

export function soloTable(kind, ask) {
  const { seats } = games[kind];
  const realtime = kind === 'nerts' || kind === 'rolling_green';
  const dictionary = kind === 'tiles' ? ask({ max_len: 5 }).map(w => w.toUpperCase()) : null;
  let view, cursor;
  function move(seat, action) {
    view = ask({ seat, action, version: view.version });
  }
  function computerSeats() {
    if (view.finished || ['wash', 'hand_summary', 'round_summary'].includes(view.phase)) return [];
    return view.active_seats.filter(s => s !== 'You');
  }
  function step() {
    const candidates = computerSeats();
    for (let n = 0; n < candidates.length; n++) {
      const seat = candidates[cursor++ % candidates.length];
      const action = choose(ask({ viewer: seat }), dictionary);
      if (action) {
        move(seat, action);
        return true;
      }
    }
    return false;
  }
  function deal(replay = false) {
    cursor = 0;
    view = ask(replay ? { replay: kind } : { kind, seats });
    if (view.phase === 'cut') step();
  }
  deal();
  return {
    get view() { return view; },
    get delay() {
      if (!computerSeats().length) return null;
      if (realtime) return 850;
      if (view.phase === 'play' && view.state.last_trick && !view.state.current_trick.length) return 2400;
      if (view.phase === 'show') return 1850;
      if (view.phase === 'exchange' || view.phase === 'kitty') return 550;
      return 950;
    },
    play(action) { move('You', action); },
    step, deal,
  };
}
