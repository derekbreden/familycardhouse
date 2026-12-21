import { games, seatRoster } from './engine.mjs';
import { choose } from './opponents.mjs';
import { pitchPace, pitchActivity } from '../games/pitch-table.js';

export function pitchDelay(view, previous, elapsed = 0) {
  if (view.phase === 'auction')
    return pitchPace.bid + (view.state.auction?.history?.length ? 0 : pitchPace.deal);
  if (view.phase.startsWith('choose_trump')) return pitchPace.winner;
  if (view.phase === 'exchange') return pitchPace.bid;
  if (view.phase !== 'play' && view.phase !== 'kitty') return 950;
  const { initial, turned, burned, pass } = pitchActivity(previous, view);
  if (burned && view.state.current_trick?.length) return 2600;
  if (view.phase === 'play' && !view.state.current_trick.length && view.state.last_trick) return pitchPace.nextLead;
  if (initial || turned || pass) {
    const motion = (initial ? pitchPace.drop : pass ? pitchPace.pass : 0) + turned * pitchPace.flip;
    // Returning to the table shouldn't replay time already spent turning cards.
    return Math.max(0, motion - elapsed) + pitchPace.settle;
  }
  return view.phase === 'kitty' ? pitchPace.bid : 1350;
}

export function soloTable(kind, ask, { rules = {}, seatCount } = {}) {
  // Computer seats cannot consent to a takeback.
  if (kind === 'pitch') rules = { ...rules, allow_rewind: false };
  if (kind === 'bridge') rules = { ...rules, allow_undo_agreement: false };
  const seats = seatRoster(kind, seatCount);
  const realtime = kind === 'nerts' || kind === 'rolling_green';
  const dictionary = kind === 'tiles' ? ask({ max_len: 5 }).map(w => w.toUpperCase()) : null;
  let view, previous, cursor, movedAt;
  function move(seat, action) {
    const before = view.state;
    view = ask({ seat, action, version: view.version });
    previous = before;
    movedAt = performance.now();
  }
  function computerSeats() {
    if (view.finished || ['wash', 'hand_summary', 'round_summary'].includes(view.phase)) return [];
    return view.active_seats.filter(s => s !== 'You');
  }
  function step() {
    const candidates = computerSeats();
    for (let n = 0; n < candidates.length; n++) {
      const seat = candidates[cursor++ % candidates.length];
      const action = choose(ask({ viewer: seat }), dictionary, ask);
      if (action) {
        move(seat, action);
        return true;
      }
    }
    return false;
  }
  function deal(replay = false) {
    cursor = 0;
    previous = null;
    movedAt = performance.now();
    view = ask(replay ? { replay: kind } : { kind, seats, rules });
    if (view.phase === 'cut') step();
  }
  deal();
  return {
    seats,
    get view() { return view; },
    get delay() {
      if (!computerSeats().length) return null;
      if (realtime) return 850;
      if (kind === 'pitch') return pitchDelay(view, previous, view.phase === 'kitty' ? performance.now() - movedAt : 0);
      if (view.phase === 'play' && view.state.last_trick && !view.state.current_trick.length) return 2400;
      if (view.phase === 'show') return 1850;
      if (view.phase === 'exchange' || view.phase === 'kitty') return 550;
      return 950;
    },
    play(action) { move('You', action); },
    step, deal,
  };
}
