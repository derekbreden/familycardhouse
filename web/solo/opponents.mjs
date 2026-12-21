// Every choice uses just the acting seat's view, including declarer's view of dummy.
import { pitchPointValue, pitchTrumpStrength } from '../games/common.js';
import { tileMove } from './words.mjs';

const suits = ['spades', 'hearts', 'diamonds', 'clubs'];
const ranks = 'two three four five six seven eight nine ten jack queen king ace'.split(' ');
const rank = card => ranks.indexOf(card.face.rank) + 2;
const allowed = (view, action) => view.legal_actions.allowed.find(a => a.action === action);
const by = value => (a, b) => value(a) - value(b);
const total = (cards, value) => cards.reduce((sum, c) => sum + value(c), 0);
const pass = { action: 'pass' };

function pitch(view) {
  const { your_hand: hand, current_trick: trick, trump, auction, partner_seat, you_are_partner, rules, seats } = view.state;
  const firstJokerHigh = rules?.first_joker_high ?? true;
  const lowToCaptor = rules?.low_to_captor ?? false;
  const classic = rules?.points_mode === 'three';
  const sixThreeVsThree = seats?.length === 6 && rules?.six_player_teams !== '2v2v2';
  const strength = (c, suit = trump) => pitchTrumpStrength(c, suit, rules?.points_mode, firstJokerHigh) || 0;
  const points = c => pitchPointValue(c, trump, rules?.points_mode);
  const suitValue = s => total(hand, c =>
    strength(c, s) ? 1 + strength(c, s) / 12 + pitchPointValue(c, s, rules?.points_mode) / 2 : 0);
  const suit = [...suits].sort(by(suitValue)).at(-1);
  switch (view.phase) {
    case 'cut':
      return { action: 'decline' };
    case 'auction': {
      const bid = allowed(view, 'bid');
      if (!bid) return pass;
      const value = suitValue(suit);
      const base = sixThreeVsThree ? 2.8 : 2.3;
      const target = classic ? (value >= 8 ? 4 : value >= 6 ? 3 : value >= 3 ? 2 : 0)
        : Math.min(10, Math.floor(base + value / 1.65));
      if (target < bid.min_amount && allowed(view, 'pass')) return pass;
      return { action: 'bid', amount: Math.max(bid.min_amount, Math.min(bid.max_amount, target)) };
    }
    case 'choose_trump_and_partner': {
      const chooseAct = allowed(view, 'choose_trump');
      if (chooseAct && !chooseAct.call_partner) {
        return { action: 'choose_trump', suit };
      }
      const call = [...ranks].reverse().find(r => !hand.some(c => c.face.rank === r && c.face.suit === suit));
      return { action: 'choose_trump', suit, call_partner_rank: call || 'alone' };
    }
    case 'kitty': {
      const passAct = allowed(view, 'kitty_pass');
      const drawAct = allowed(view, 'kitty_draw');
      const keep = rules?.keep_cards ?? 6;
      const targets = passAct?.targets?.length
        ? passAct.targets
        : (passAct?.to ? [{ seat: passAct.to, hand_count: passAct.partner_hand_count ?? 0 }] : []);
      const needy = targets
        .filter(t => (t.hand_count ?? 0) < keep)
        .sort((a, b) => (a.hand_count ?? 0) - (b.hand_count ?? 0))[0];
      if (needy) return { action: 'kitty_pass', to: needy.seat };
      // Offer the pack back once, after filling or taking a look. A second
      // handoff to the computer means the player wants it to finish.
      const passes = view.state.exchange_log.filter(e => e.kind === 'kitty_pass');
      if (targets.some(t => t.seat === 'You') && passes.some(p => p.from === 'You') &&
          !passes.some(p => p.to === 'You') && view.state.stock_count < passes.at(-1).kitty_remaining)
        return { action: 'kitty_pass', to: 'You' };
      if (drawAct) return { action: 'kitty_draw' };
      return targets[0] ? { action: 'kitty_pass', to: targets[0].seat } : null;
    }
    case 'exchange': {
      const { min_cards, mandatory_discard_card_ids, discardable_card_ids } = allowed(view, 'discard');
      const cost = c => mandatory_discard_card_ids.includes(c.id) ? -1 : 20 * points(c) + strength(c);
      const discards = hand.filter(c => discardable_card_ids.includes(c.id)).sort(by(cost)).slice(0, min_cards);
      return { action: 'discard', card_ids: discards.map(c => c.id) };
    }
    case 'play': {
      const ids = allowed(view, 'play_card').playable_card_ids;
      const led = trick[0]?.card.face.suit;
      const power = c => !classic ? strength(c) : c.face.suit === trump ? 20 + rank(c)
        : !led || c.face.suit === led ? rank(c) : 0;
      const legal = hand.filter(c => ids.includes(c.id)).sort(by(power));
      const best = trick.reduce((win, p) => (!win || power(p.card) > power(win.card) ? p : win), null);
      const teamOf = seat => {
        const n = seats?.length || 0;
        const idx = seats ? seats.indexOf(seat) : -1;
        if (!rules?.call_partner && idx >= 0) {
          if (n === 4) return idx % 2;
          if (n === 6) return rules?.six_player_teams === '2v2v2' ? idx % 3 : idx % 2;
        }
        if (seat === auction.high_bidder || seat === partner_seat || (seat === view.seat && you_are_partner)) return 'bid';
        return (partner_seat || you_are_partner) ? 'def' : null;
      };
      const myTeam = teamOf(view.seat);
      const partnerWinning = best && myTeam != null && best.seat !== view.seat && teamOf(best.seat) === myTeam;
      // When "two takes itself" (`!lowToCaptor`), sloughing the 2 of trump onto an opponent's trick keeps its point!
      const lossCost = c => (!lowToCaptor && c.face.rank === 'two' && c.face.suit === trump)
        ? -5
        : points(c) * 20 + strength(c);
      const cheap = () => [...legal].sort(by(lossCost))[0];
      const feedScore = c => (!lowToCaptor && c.face.rank === 'two' && c.face.suit === trump) ? 0.5 : points(c);
      const card = !best ? legal.at(-1)
        : partnerWinning ? [...legal].sort(by(feedScore)).at(-1)
        : legal.find(c => power(c) > power(best.card)) || cheap();
      return { action: 'play_card', card_id: card.id };
    }
  }
}

function bridge(view) {
  const { your_hand: hand, auction, current_trick: trick, dummy_hand, contract } = view.state;
  if (view.phase === 'auction') {
    const bid = allowed(view, 'bid');
    if (!bid || auction.high_bid) return pass;
    const hcp = total(hand, c => Math.max(rank(c) - 10, 0));
    // With three passes, open the longest suit so a practice deal reaches the play.
    if (hcp < 12 && auction.consecutive_passes < 3) return pass;
    const length = suit => hand.filter(c => c.face.suit === suit).length;
    const longest = [...suits].sort(by(s => -length(s)))[0];
    const strain = hcp >= 15 && hcp <= 17 && length(longest) <= 5 && suits.every(s => length(s) >= 2)
      ? 'notrump' : longest;
    return { action: 'bid', level: 1, strain };
  }
  const play = allowed(view, 'play_card');
  if (!play) return;
  const cards = play.from_seat === view.seat ? hand : dummy_hand;
  const value = c => rank(c) + (c.face.suit === contract.strain ? 40 : c.face.suit === trick[0]?.card.face.suit ? 20 : 0);
  const legal = cards.filter(c => play.playable_card_ids.includes(c.id)).sort(by(value));
  const winning = [...trick].sort(by(p => value(p.card))).at(-1);
  const partnerHigh = winning && (winning.seat === 'East' || winning.seat === 'West') ===
    (play.from_seat === 'East' || play.from_seat === 'West');
  const card = !winning ? legal.at(-1)
    : !partnerHigh && legal.find(c => value(c) > value(winning.card)) || legal[0];
  return { action: 'play_card', card_id: card.id };
}

function cribbage({ phase, state, legal_actions: legal }, ask) {
  const { my_hand: hand, running_count, pegging_pile } = state;
  const ordinal = c => rank(c) === 14 ? 1 : rank(c);
  const value = c => Math.min(10, ordinal(c));
  switch (phase) {
    case 'cut_for_dealer':
    case 'cut_starter':
      return { action: phase };
    case 'discard_to_crib': {
      const keep = c => (value(c) === 5 ? 3 : 0) + total(hand, d => d === c ? 0 :
        value(c) + value(d) === 15 || rank(c) === rank(d) ? 2 : Math.abs(ordinal(c) - ordinal(d)) === 1 ? 1 : 0);
      return { action: phase, card_ids: [...hand].sort(by(keep)).slice(0, legal.required_discards).map(c => c.id) };
    }
    case 'pegging': {
      if (legal.can_go) return { action: 'go' };
      const gain = c => ([15, 31].includes(running_count + value(c)) ? 2 : 0)
        + (pegging_pile.at(-1)?.card?.face.rank === c.face.rank ? 2 : 0);
      const card = hand.filter(c => legal.playable_card_ids.includes(c.id)).sort(by(gain)).at(-1);
      return { action: 'play_card', card_id: card.id };
    }
    case 'show': {
      if (legal.can_advance_show) return { action: 'advance_show' };
      const { cards, is_crib, claimed_points } = state.current_show;
      const points = ask({ hand: cards, starter: state.starter, is_crib });
      if (legal.can_claim_count) return { action: 'claim_count', points };
      if (legal.can_muggins && claimed_points !== points) return { action: 'muggins' };
      if (legal.can_accept_count) return { action: 'accept_count' };
      break;
    }
  }
}

const nertsIdleFlips = new Map();

function nerts({ legal_actions: legal, state, seat }) {
  const me = state.players.find(p => p.seat_id === seat);
  if (legal.can_call_nerts) {
    nertsIdleFlips.delete(seat);
    return { action: 'call_nerts' };
  }
  if (legal.foundation_plays.length) {
    nertsIdleFlips.delete(seat);
    return { action: 'play_to_foundation', ...legal.foundation_plays[0] };
  }
  const move = legal.work_moves.find(m => m.source === 'nerts')
    || legal.work_moves.find(m => m.source === 'waste')
    || legal.work_moves.find(m => me.work_piles[m.dest_col].length && m.source.count === me.work_piles[m.source.work].length);
  if (move) {
    nertsIdleFlips.delete(seat);
    return { action: 'move_work', ...move };
  }
  const flips = nertsIdleFlips.get(seat) || 0;
  const cycleThreshold = Math.max(4, Math.ceil(((me?.stock_count || 0) + (me?.waste_count || 0)) / (state.rules?.flip_count || 3)) + 1);
  if (legal.can_vote_stuck && (!legal.can_flip_stock || state.players.some(p => p.stuck_voted) || flips >= cycleThreshold)) {
    nertsIdleFlips.set(seat, 0);
    return { action: 'vote_stuck' };
  }
  if (legal.can_flip_stock) {
    nertsIdleFlips.set(seat, flips + 1);
    return { action: 'flip_stock' };
  }
}

function rollingGreen({ state: { your_hand: hand }, legal_actions: legal }) {
  const groups = Object.values(Object.groupBy(hand, c => c.face.rank || 'joker')).sort(by(g => g.length));
  if (groups.at(-1)?.length >= 3) return { action: 'play_meld', card_ids: groups.at(-1).map(c => c.id), shared: false };
  if (legal.draw_from_circle && hand.length < 8) return { action: 'draw_from_circle' };
  if (legal.discard) return { action: 'discard', card_id: groups[0][0].id };
}

export function choose(view, dictionary, ask) {
  switch (view.kind) {
    case 'pitch': return pitch(view);
    case 'bridge': return bridge(view);
    case 'cribbage': return cribbage(view, ask);
    case 'tiles': {
      if (view.legal_actions.can_challenge) {
        const words = view.state.pending_challenge.words.map(w => w.word);
        const valid = ask({ check_words: words });
        return { action: valid ? 'accept' : 'challenge' };
      }
      return tileMove(view, dictionary);
    }
    case 'rolling_green': return rollingGreen(view);
    case 'nerts': return nerts(view);
  }
}
