import { games, seatRoster } from './engine.mjs';
import { chooseForSeat } from './opponents.mjs';
import { pitchPace, pitchActivity } from '../games/pitch-table.js';
import { prefersReducedMotion } from '../games/common.js';

export function pitchDelay(view, previous, elapsed = 0, { reduced = prefersReducedMotion() } = {}) {
  if (view.phase === 'play' && (view.state.out_hands?.length || 0) > (previous?.out_hands?.length || 0)
      && view.state.completed_tricks?.length === previous?.completed_tricks?.length) {
    return Math.max(0, (reduced ? 1150 : 2350) - elapsed);
  }
  if (reduced) {
    if (view.phase === 'auction') return 650;
    if (view.phase.startsWith('choose_trump')) return 650;
    if (view.phase === 'exchange') return 550;
    if (view.phase !== 'play' && view.phase !== 'kitty') return 550;
    const { initial, turned, burned, pass } = pitchActivity(previous, view);
    if (burned && view.state.current_trick?.length) return Math.max(0, 850 - elapsed);
    if (view.phase === 'play' && !view.state.current_trick.length && view.state.last_trick) {
      return Math.max(0, 1100 - elapsed);
    }
    if (initial || turned || pass) return Math.max(0, 850 - elapsed);
    return Math.max(0, 650 - elapsed);
  }
  if (view.phase === 'auction')
    return pitchPace.bid + (view.state.auction?.history?.length ? 0 : pitchPace.deal);
  if (view.phase.startsWith('choose_trump')) return pitchPace.winner;
  if (view.phase === 'exchange') return pitchPace.bid;
  if (view.phase !== 'play' && view.phase !== 'kitty') return 950;
  const { initial, turned, burned, pass } = pitchActivity(previous, view);
  if (burned && view.state.current_trick?.length) return Math.max(0, 2600 - elapsed);
  if (view.phase === 'play' && !view.state.current_trick.length && view.state.last_trick) {
    return Math.max(0, pitchPace.nextLead - elapsed);
  }
  if (initial || turned || pass) {
    const motion = (initial ? pitchPace.drop : pass ? pitchPace.pass : 0) + turned * pitchPace.flip;
    // Returning to the table shouldn't replay time already spent turning cards.
    return Math.max(0, motion - elapsed) + pitchPace.settle;
  }
  return view.phase === 'kitty' ? pitchPace.bid : Math.max(0, 1350 - elapsed);
}

export function soloTable(kind, ask, { rules = {}, seatCount } = {}) {
  // Computer seats cannot consent to a takeback.
  if (kind === 'pitch') rules = { ...rules, allow_rewind: false };
  if (kind === 'bridge') rules = { ...rules, allow_undo_agreement: false };
  const seats = seatRoster(kind, seatCount);
  const realtime = kind === 'nerts';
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
      const action = chooseForSeat(seat, ask);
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
      const elapsed = Math.max(0, performance.now() - movedAt);
      const reduced = prefersReducedMotion();
      if (kind === 'rolling_green') {
        const act = view.state?.last_action?.kind;
        const pace = act === 'knock'
          ? (reduced ? 500 : 1100)
          : (act === 'lay_down' || act === 'discard')
            ? (reduced ? 450 : 850)
            : (act === 'draw_ring' || act === 'draw_discard')
              ? (reduced ? 400 : 700)
              : (reduced ? 450 : 800);
        return Math.max(0, pace - elapsed);
      }
      if (kind === 'pitch') {
        const useElapsed = view.phase === 'kitty' || view.phase === 'play';
        return pitchDelay(view, previous, useElapsed ? elapsed : 0, { reduced });
      }
      // Give Bridge Card 4 and Cribbage 31/Go a readable dwell so AI doesn't wipe transient beats.
      if (view.phase === 'play' && view.state.last_trick && !view.state.current_trick?.length) {
        return Math.max(0, (reduced ? 900 : 1900) - elapsed);
      }
      if (
        kind === 'cribbage'
        && view.phase === 'pegging'
        && view.state.last_pegging_sequence?.plays?.length
        && !view.state.pegging_pile?.length
      ) {
        return Math.max(0, (reduced ? 900 : 1850) - elapsed);
      }
      if (kind === 'tiles' && view.state.last_challenge_lookup?.move_number === view.state.move_number) {
        return Math.max(0, (reduced ? 1550 : 2300) - elapsed);
      }
      if (view.phase === 'show') return Math.max(0, (reduced ? 900 : 1850) - elapsed);
      if (view.phase === 'exchange' || view.phase === 'kitty') return reduced ? 350 : 550;
      return reduced ? 550 : 950;
    },
    play(action) { move('You', action); },
    step, deal,
  };
}
