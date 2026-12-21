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
      if (allowed(view, 'announce_out')) return { action: 'announce_out' };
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

function bridgePartners(state, seatA, seatB) {
  if (!seatA || !seatB) return false;
  if (seatA === seatB) return true;
  const ns = state.partnerships?.NS;
  const ew = state.partnerships?.EW;
  if (Array.isArray(ns) && Array.isArray(ew)) {
    return (ns.includes(seatA) && ns.includes(seatB)) || (ew.includes(seatA) && ew.includes(seatB));
  }
  const seats = state.seats || [];
  const ia = seats.indexOf(seatA);
  const ib = seats.indexOf(seatB);
  return ia >= 0 && ib >= 0 && ia % 2 === ib % 2;
}

function bridge(view) {
  const st = view.state;
  const { your_hand: hand = [], auction, current_trick: trick = [], dummy_hand = [], contract, pending_claim } = st;

  // Handle pending claims cleanly: accept provable claims, reject fraudulent ones
  if (pending_claim) {
    const canAccept = Boolean(allowed(view, 'accept_claim'));
    const canReject = Boolean(allowed(view, 'reject_claim'));
    if (canAccept || canReject) {
      const rem = pending_claim.remaining_tricks ?? 0;
      const claimed = pending_claim.tricks_claimed ?? 0;
      const conceded = rem - claimed;
      const trump = contract?.strain && contract.strain !== 'notrump' ? contract.strain : null;
      const myTrumps = trump ? hand.filter(c => c.face.suit === trump) : [];
      const dummyTrumps = trump ? (dummy_hand || []).filter(c => c.face.suit === trump) : [];
      const highestDummyTrump = dummyTrumps.length ? Math.max(...dummyTrumps.map(rank)) : 0;
      const sureWinners = hand.filter(c => rank(c) === 14).length
        + (trump && myTrumps.some(c => rank(c) === 14) ? 1 : 0)
        + (trump && myTrumps.some(c => rank(c) > highestDummyTrump && rank(c) >= 12) ? 1 : 0);
      const plausibleWinners = hand.filter(c => rank(c) >= 13 || (trump && c.face.suit === trump)).length;

      let provable = false;
      if (claimed === 0) {
        provable = true;
      } else if (rem === 1 && trick.length > 0 && trick.some(p => p.seat === view.seat)) {
        // We already played to the last trick; check if proposer side already leads it
        const led = trick[0].card.face.suit;
        const pwr = c => rank(c) + (c.face.suit === trump ? 40 : c.face.suit === led ? 20 : 0);
        const top = [...trick].sort(by(p => pwr(p.card))).at(-1);
        provable = Boolean(top && bridgePartners(st, top.seat, pending_claim.proposer));
      } else if (claimed === rem) {
        // Accepting a claim of ALL remaining tricks only when we hold zero Aces/Kings/trumps
        provable = sureWinners === 0 && plausibleWinners === 0 && hand.every(c => rank(c) <= 10);
      } else {
        // Partial claim: accept only if conceded tricks cover our plausible defensive tricks
        provable = conceded >= Math.max(sureWinners, Math.ceil(plausibleWinners * 0.75));
      }
      if (provable && canAccept) return { action: 'accept_claim' };
      if (canReject) return { action: 'reject_claim' };
      if (canAccept) return { action: 'accept_claim' };
    }
  }

  if (view.phase === 'auction') {
    const bid = allowed(view, 'bid');
    if (!bid) return pass;
    const options = bid.options || [];
    const canBid = (level, strain) => options.some(o => o.level === level && o.strain === strain);
    const cheapest = (strain, maxLvl = 4) => options
      .filter(o => o.strain === strain && o.level <= maxLvl)
      .sort(by(o => o.level))[0] || null;
    const hcp = total(hand, c => Math.max(rank(c) - 10, 0));
    const len = suit => hand.filter(c => c.face.suit === suit).length;
    const suitHcp = suit => total(hand.filter(c => c.face.suit === suit), c => Math.max(rank(c) - 10, 0));
    const distPts = total(suits, s => (len(s) === 0 ? 3 : len(s) === 1 ? 2 : len(s) === 2 ? 1 : 0));
    const longest = [...suits].sort((a, b) => (len(b) - len(a)) || (suitHcp(b) - suitHcp(a)))[0];
    const balanced = suits.every(s => len(s) >= 2) && suits.filter(s => len(s) === 2).length <= 1;
    const hb = auction.high_bid;

    // 1. Opening bid
    if (!hb) {
      // With three passes, open the longest suit so a practice deal reaches the play.
      if (hcp < 12 && auction.consecutive_passes < 3) return pass;
      if (balanced && hcp >= 20 && hcp <= 21 && canBid(2, 'notrump')) {
        return { action: 'bid', level: 2, strain: 'notrump' };
      }
      if (balanced && hcp >= 15 && hcp <= 17 && len(longest) <= 5 && canBid(1, 'notrump')) {
        return { action: 'bid', level: 1, strain: 'notrump' };
      }
      return canBid(1, longest) ? { action: 'bid', level: 1, strain: longest } : pass;
    }

    const myBidCount = (auction.history || []).filter(h => h.seat === view.seat && h.call?.call === 'bid').length;
    const partnerLeads = bridgePartners(st, hb.seat, view.seat);

    // 2. Responding / raising partner's bid
    if (partnerLeads) {
      const isMajor = hb.strain === 'hearts' || hb.strain === 'spades';
      if (myBidCount === 0) {
        if (hb.strain === 'notrump') {
          if (hcp >= 10 && len(longest) >= 6 && (longest === 'hearts' || longest === 'spades') && canBid(4, longest)) {
            return { action: 'bid', level: 4, strain: longest };
          }
          if (hcp >= 10 && canBid(3, 'notrump')) return { action: 'bid', level: 3, strain: 'notrump' };
          if (hcp >= 8 && canBid(2, 'notrump')) return { action: 'bid', level: 2, strain: 'notrump' };
          return pass;
        }
        const fit = len(hb.strain) >= (isMajor ? 3 : 4);
        if (fit) {
          const pts = hcp + distPts;
          if (pts >= 13 && isMajor && canBid(4, hb.strain)) return { action: 'bid', level: 4, strain: hb.strain };
          if (pts >= 13 && !isMajor && balanced && canBid(3, 'notrump')) return { action: 'bid', level: 3, strain: 'notrump' };
          if (pts >= 10 && hb.level <= 2 && canBid(3, hb.strain)) return { action: 'bid', level: 3, strain: hb.strain };
          if (pts >= 6 && hb.level === 1 && canBid(2, hb.strain)) return { action: 'bid', level: 2, strain: hb.strain };
          return pass;
        }
        // New suit or NT response without fit
        if (hcp >= 6) {
          const bestOther = suits
            .filter(s => s !== hb.strain && len(s) >= 4)
            .sort((a, b) => (len(b) - len(a)) || (suitHcp(b) - suitHcp(a)))[0];
          if (bestOther) {
            const opt = cheapest(bestOther, len(bestOther) >= 5 && hcp >= 10 ? 2 : 1);
            if (opt) return { action: 'bid', level: opt.level, strain: opt.strain };
          }
          if (hcp >= 13 && balanced && canBid(3, 'notrump')) return { action: 'bid', level: 3, strain: 'notrump' };
          if (hcp >= 11 && balanced && canBid(2, 'notrump')) return { action: 'bid', level: 2, strain: 'notrump' };
          if (hcp <= 10 && canBid(1, 'notrump')) return { action: 'bid', level: 1, strain: 'notrump' };
        }
        return pass;
      }
      // Opener / responder rebid cap (at most 1 rebid so auctions never ping-pong)
      if (myBidCount === 1) {
        if (hb.level === 2 && isMajor && hcp >= 17 && canBid(4, hb.strain)) {
          return { action: 'bid', level: 4, strain: hb.strain };
        }
        if (hb.level === 3 && isMajor && hcp >= 15 && canBid(4, hb.strain)) {
          return { action: 'bid', level: 4, strain: hb.strain };
        }
        if (hb.strain === 'notrump' && hb.level === 2 && hcp >= 16 && canBid(3, 'notrump')) {
          return { action: 'bid', level: 3, strain: 'notrump' };
        }
      }
      return pass;
    }

    // 3. Overcalling / competing against opponent's bid
    if (myBidCount === 0) {
      if (hb.level === 1 && balanced && hcp >= 15 && hcp <= 18 && suitHcp(hb.strain) >= 3 && canBid(1, 'notrump')) {
        return { action: 'bid', level: 1, strain: 'notrump' };
      }
      const overcallSuit = suits
        .filter(s => s !== hb.strain && len(s) >= 5 && suitHcp(s) >= 3)
        .sort((a, b) => (len(b) - len(a)) || (suitHcp(b) - suitHcp(a)))[0];
      if (overcallSuit) {
        const opt = cheapest(overcallSuit, hcp >= 13 ? 2 : 1);
        if (opt && (opt.level === 1 ? hcp >= 10 : hcp >= 13)) {
          return { action: 'bid', level: opt.level, strain: opt.strain };
        }
      }
      if (hcp >= 16 && hb.level >= 3 && allowed(view, 'double') && len(hb.strain) >= 3 && suitHcp(hb.strain) >= 4) {
        return { action: 'double' };
      }
    }
    return pass;
  }

  const play = allowed(view, 'play_card');
  if (!play) return;
  const cards = play.from_seat === view.seat ? hand : dummy_hand;
  const trump = contract?.strain && contract.strain !== 'notrump' ? contract.strain : null;
  const ledSuit = trick[0]?.card.face.suit || null;
  const value = c => rank(c) + (c.face.suit === trump ? 40 : c.face.suit === ledSuit ? 20 : 0);
  const legal = cards.filter(c => play.playable_card_ids.includes(c.id)).sort(by(value));

  // Leading a trick: prefer side-suit winners / 4th-best from longest non-trump suit instead of blindly leading trump!
  if (!trick.length) {
    const nonTrumps = trump ? legal.filter(c => c.face.suit !== trump) : legal;
    const pool = nonTrumps.length ? nonTrumps : legal;
    const bySuit = new Map();
    for (const c of pool) {
      const s = c.face.suit;
      if (!bySuit.has(s)) bySuit.set(s, []);
      bySuit.get(s).push(c);
    }
    // Cash an Ace or top of touching K-Q sequence in a side suit
    for (const list of bySuit.values()) {
      list.sort(by(rank));
      const top = list.at(-1);
      if (rank(top) === 14) return { action: 'play_card', card_id: top.id };
      if (list.length >= 2 && rank(top) === 13 && rank(list.at(-2)) === 12) {
        return { action: 'play_card', card_id: top.id };
      }
    }
    // Lead 4th-highest (or low card) from longest non-trump suit
    const longestList = [...bySuit.values()].sort((a, b) => b.length - a.length)[0];
    longestList.sort((a, b) => rank(b) - rank(a));
    const leadCard = longestList.length >= 4 ? longestList[3] : longestList.at(-1);
    return { action: 'play_card', card_id: leadCard.id };
  }

  const winning = [...trick].sort(by(p => value(p.card))).at(-1);
  const partnerHigh = winning && bridgePartners(st, winning.seat, play.from_seat);
  if (partnerHigh) {
    // Duck cheaply (avoid throwing high non-trumps or trumps when partner already holds the trick)
    const cheap = [...legal].sort(by(c => (c.face.suit === trump ? 30 : 0) + rank(c)))[0];
    return { action: 'play_card', card_id: cheap.id };
  }
  const winner = legal.find(c => value(c) > value(winning.card));
  if (winner) return { action: 'play_card', card_id: winner.id };
  const discard = [...legal].sort(by(c => (c.face.suit === trump ? 30 : 0) + rank(c)))[0];
  return { action: 'play_card', card_id: discard.id };
}

function cribbage({ phase, state, legal_actions: legal, seat }, ask) {
  const { my_hand: hand = [], running_count, pegging_pile = [] } = state;
  const ordinal = c => rank(c) === 14 ? 1 : rank(c);
  const value = c => Math.min(10, ordinal(c));

  const scoreSubset = (cards) => {
    let pts = 0;
    const n = cards.length;
    // 15s
    for (let m = 1; m < (1 << n); m++) {
      let sum = 0;
      let cnt = 0;
      for (let i = 0; i < n; i++) if (m & (1 << i)) { sum += value(cards[i]); cnt++; }
      if (cnt >= 2 && sum === 15) pts += 2;
    }
    // Pairs
    for (let i = 0; i < n; i++) {
      for (let j = i + 1; j < n; j++) {
        if (ordinal(cards[i]) === ordinal(cards[j])) pts += 2;
      }
    }
    // Runs of 3+
    let bestRun = 0;
    let runCount = 0;
    for (let m = 1; m < (1 << n); m++) {
      const sub = [];
      for (let i = 0; i < n; i++) if (m & (1 << i)) sub.push(ordinal(cards[i]));
      if (sub.length < 3) continue;
      sub.sort((a, b) => a - b);
      let ok = true;
      for (let i = 1; i < sub.length; i++) if (sub[i] !== sub[i - 1] + 1) { ok = false; break; }
      if (ok) {
        if (sub.length > bestRun) { bestRun = sub.length; runCount = 1; }
        else if (sub.length === bestRun) runCount++;
      }
    }
    pts += bestRun * runCount;
    // 4-card flush
    if (n === 4 && cards.every(c => c.face.suit === cards[0].face.suit)) pts += 4;
    return pts;
  };

  const cribValue = (discards) => {
    let v = 0;
    for (const c of discards) {
      if (value(c) === 5) v += 2.2;
      else if (c.face.rank === 'jack') v += 0.6;
      else if (ordinal(c) === 2 || ordinal(c) === 3 || ordinal(c) === 7 || ordinal(c) === 8) v += 0.4;
    }
    if (discards.length === 2) {
      const [a, b] = discards;
      if (value(a) + value(b) === 15) v += 2.4;
      if (ordinal(a) === ordinal(b)) v += 2.2;
      if (Math.abs(ordinal(a) - ordinal(b)) === 1) v += 1.0;
      if (a.face.suit === b.face.suit) v += 0.4;
    }
    return v;
  };

  const pegGain = (card) => {
    const nextCount = running_count + value(card);
    let pts = 0;
    if (nextCount === 15 || nextCount === 31) pts += 2;
    const seq = [...pegging_pile.map(p => ordinal(p.card)), ordinal(card)];
    // Trailing pairs / 3-of-a-kind / 4-of-a-kind
    let same = 1;
    for (let i = seq.length - 2; i >= 0 && seq[i] === seq[seq.length - 1]; i--) same++;
    if (same === 2) pts += 2;
    else if (same === 3) pts += 6;
    else if (same >= 4) pts += 12;
    // Longest trailing run (length 3..7)
    for (let len = Math.min(7, seq.length); len >= 3; len--) {
      const tail = seq.slice(seq.length - len);
      const unique = new Set(tail);
      if (unique.size !== len) continue;
      const mn = Math.min(...tail);
      const mx = Math.max(...tail);
      if (mx - mn === len - 1) {
        pts += len;
        break;
      }
    }
    // Slight tiebreaker: avoid leaving 5 or 21 for easy 15 / 31
    const risk = (nextCount === 5 || nextCount === 21) ? -0.35 : 0;
    return pts + risk + (ordinal(card) * 0.01);
  };

  switch (phase) {
    case 'cut_for_dealer':
    case 'cut_starter':
      return { action: phase };
    case 'discard_to_crib': {
      const need = legal.required_discards || 1;
      const myTrack = (state.tracks || []).find(t => (t.members || []).includes(seat));
      const myCrib = myTrack ? myTrack.members.includes(state.dealer) : state.dealer === seat;
      const cribSign = myCrib ? 1 : -1;
      let bestDiscard = hand.slice(0, need);
      let bestScore = -Infinity;

      if (need === 2 && hand.length >= 2) {
        for (let i = 0; i < hand.length; i++) {
          for (let j = i + 1; j < hand.length; j++) {
            const disc = [hand[i], hand[j]];
            const kept = hand.filter((_, idx) => idx !== i && idx !== j);
            const s = scoreSubset(kept) + cribSign * cribValue(disc);
            if (s > bestScore) { bestScore = s; bestDiscard = disc; }
          }
        }
      } else {
        for (let i = 0; i < hand.length; i++) {
          const disc = [hand[i]];
          const kept = hand.filter((_, idx) => idx !== i);
          const s = scoreSubset(kept) + cribSign * cribValue(disc);
          if (s > bestScore) { bestScore = s; bestDiscard = disc; }
        }
      }
      return { action: phase, card_ids: bestDiscard.map(c => c.id) };
    }
    case 'pegging': {
      if (legal.can_go) return { action: 'go' };
      const card = hand.filter(c => legal.playable_card_ids.includes(c.id)).sort(by(pegGain)).at(-1);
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

const nertsBotMemory = new Map();

function nerts({ legal_actions: legal, state, seat, version }) {
  const me = state.players.find(p => p.seat_id === seat);
  const roundKey = `${state.round || 1}`;
  let mem = nertsBotMemory.get(seat);
  if (!mem || mem.roundKey !== roundKey || (version != null && version < mem.lastVersion)) {
    mem = { roundKey, flips: 0, movedWorkCardIds: new Set(), lastVersion: version ?? 0 };
    nertsBotMemory.set(seat, mem);
  } else if (version != null) {
    mem.lastVersion = version;
  }

  if (legal.can_call_nerts) {
    mem.flips = 0;
    mem.movedWorkCardIds.clear();
    return { action: 'call_nerts' };
  }
  if (legal.foundation_plays?.length) {
    mem.flips = 0;
    mem.movedWorkCardIds.clear();
    // Prioritize Nerts pile, then waste, then work columns
    const play = legal.foundation_plays.find(m => m.source === 'nerts')
      || legal.foundation_plays.find(m => m.source === 'waste')
      || legal.foundation_plays[0];
    return { action: 'play_to_foundation', ...play };
  }
  const nertsWork = legal.work_moves?.find(m => m.source === 'nerts');
  if (nertsWork) {
    mem.flips = 0;
    mem.movedWorkCardIds.clear();
    return { action: 'move_work', ...nertsWork };
  }
  const wasteWork = legal.work_moves?.find(m => m.source === 'waste');
  if (wasteWork) {
    mem.flips = 0;
    mem.movedWorkCardIds.clear();
    return { action: 'move_work', ...wasteWork };
  }
  // Free an empty work column by moving a full column onto a non-empty column,
  // tracking moved card IDs so columns never bounce back and forth infinitely!
  const workFree = legal.work_moves?.find(m => {
    if (typeof m.source !== 'object') return false;
    const srcPile = me.work_piles[m.source.work] || [];
    const dstPile = me.work_piles[m.dest_col] || [];
    if (!dstPile.length || m.source.count !== srcPile.length) return false;
    const topCard = srcPile[0];
    return topCard && !mem.movedWorkCardIds.has(topCard.id);
  });
  if (workFree) {
    const topCard = me.work_piles[workFree.source.work]?.[0];
    if (topCard) mem.movedWorkCardIds.add(topCard.id);
    mem.flips = 0;
    return { action: 'move_work', ...workFree };
  }

  // Never cancel our own stuck vote by flipping stock!
  if (me?.stuck_voted) return null;

  const cycleThreshold = Math.max(4, Math.ceil(((me?.stock_count || 0) + (me?.waste_count || 0)) / (state.rules?.flip_count || 3)) + 1);
  if (legal.can_vote_stuck && (!legal.can_flip_stock || state.players.some(p => p.stuck_voted) || mem.flips >= cycleThreshold)) {
    mem.flips = 0;
    return { action: 'vote_stuck' };
  }
  if (legal.can_flip_stock) {
    mem.flips += 1;
    return { action: 'flip_stock' };
  }
  return null;
}

function rollingGreen({ state: { your_hand: hand = [] }, legal_actions: legal = {} }) {
  const byRank = new Map();
  for (const c of hand) {
    const key = c.face?.rank || 'joker';
    if (!byRank.has(key)) byRank.set(key, []);
    byRank.get(key).push(c);
  }
  const groups = [...byRank.values()].sort(by(g => g.length));
  if (legal.play_meld && groups.at(-1)?.length >= 3) {
    return { action: 'play_meld', card_ids: groups.at(-1).map(c => c.id), shared: false };
  }
  if (legal.draw_from_circle && hand.length < 8) {
    return { action: 'draw_from_circle', card_id: null };
  }
  if (legal.discard && groups[0]?.length) {
    return { action: 'discard', card_id: groups[0][0].id };
  }
  if (legal.play_to_center && groups[0]?.length) {
    return { action: 'play_to_center', card_id: groups[0][0].id };
  }
  if (legal.claim_center) return { action: 'claim_center' };
  if (legal.draw_from_discard) return { action: 'draw_from_discard' };
  return null;
}

const tilesExchangeStreak = new Map();

function tiles(view, dictionary, ask) {
  const { legal_actions: legal = {}, state = {}, seat } = view;
  if (legal.can_challenge) {
    const words = state.pending_challenge.words.map(w => w.word);
    const valid = ask({ check_words: words });
    return { action: valid ? 'accept' : 'challenge' };
  }
  if ((state.move_number || 0) <= 1) tilesExchangeStreak.delete(seat);
  const move = tileMove(view, dictionary);
  if (move.action === 'play_tiles') {
    tilesExchangeStreak.set(seat, 0);
    return move;
  }
  // When stuck with a bag, swap awkward non-blank tiles (capped to prevent exchange loops)
  const streak = tilesExchangeStreak.get(seat) || 0;
  if (legal.can_exchange && (state.bag_count ?? 0) >= 7 && streak < 2) {
    const rack = state.my_rack || [];
    const nonBlanks = rack.filter(t => Boolean(t.letter));
    if (nonBlanks.length) {
      const counts = new Map();
      for (const t of nonBlanks) {
        const ch = t.letter.toUpperCase();
        counts.set(ch, (counts.get(ch) || 0) + 1);
      }
      const awkward = new Set(['Q', 'V', 'W', 'X', 'Z', 'J', 'K']);
      const sorted = [...nonBlanks].sort((a, b) => {
        const ca = a.letter.toUpperCase();
        const cb = b.letter.toUpperCase();
        const pa = (counts.get(ca) > 1 ? 3 : 0) + (awkward.has(ca) ? 2 : 0) + (a.points || 0) * 0.1;
        const pb = (counts.get(cb) > 1 ? 3 : 0) + (awkward.has(cb) ? 2 : 0) + (b.points || 0) * 0.1;
        return pb - pa;
      });
      const pick = sorted.slice(0, Math.min(4, sorted.length)).map(t => t.id);
      tilesExchangeStreak.set(seat, streak + 1);
      return { action: 'exchange', tile_ids: pick };
    }
  }
  return { action: 'pass' };
}

export function choose(view, dictionary, ask) {
  switch (view.kind) {
    case 'pitch': return pitch(view);
    case 'bridge': return bridge(view);
    case 'cribbage': return cribbage(view, ask);
    case 'tiles': return tiles(view, dictionary, ask);
    case 'rolling_green': return rollingGreen(view);
    case 'nerts': return nerts(view);
  }
}
