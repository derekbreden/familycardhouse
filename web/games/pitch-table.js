import { actionCardHtml, cardName, cardParts, pitchCardRole } from './cards.js';
import { bindRootClear, prefersReducedMotion } from './hand.js';
import { cleanSeatLabel, element, lockActionButtons, possessive, renderSeatPod, seatsClockwiseFrom, showTableToast } from './table.js';
import { applyPlayerNameSizing } from '../player-name.js';
import { back, face, pip } from './pitch-deck.js';
import { MEDALLION_EASE, mountParlorMedallion } from './medallion.js';

export const pitchPace = {
  deal: 2400, bid: 1800, winner: 2400, drop: 1000, pass: 700, flip: 850, settle: 1800, land: 1500, read: 2850, sweep: 700, linger: 6000,
  get nextLead() { return this.land + this.read + this.sweep + this.linger; },
};

export function pitchFace(card, equal) {
  const p = cardParts(card);
  const paper = element('span', 'pc-paper');
  paper.innerHTML = face({ face: p.isJoker
    ? { joker: equal || p.isHighJoker ? 'high' : 'low' }
    : { suit: p.suitKey, rank: p.rankKey } });
  return paper;
}

// The tab occupies reserved space above the paper. Both presses hit one button,
// even when a native double click arrives before the next frame.
const selections = new WeakMap();
function heldCards(root, view, ctx, ordered, legal, trump) {
  const hand = element('div', 'pc-hand');
  const s = view.state;
  const turn = JSON.stringify([view.seat, s.hand_number, s.dealer, s.trick_number, view.phase,
    s.current_trick?.map(p => p.card.id), [...legal]]);
  const last = selections.get(root);
  const selection = !ctx.newGame && last?.turn === turn ? last : { turn, id: null };
  selections.set(root, selection);
  const equal = s.rules?.first_joker_high ?? true;
  const showing = view.legal_actions?.allowed?.some(a => a.action === 'show_off_card');
  const verb = showing ? 'Show' : 'Play';
  const buttons = [];
  const live = element('span', 'pc-announce');
  live.setAttribute('role', 'status');
  hand.append(live);
  const arrived = new Set(opening(view) && !s.current_trick?.some(p => p.seat === view.seat)
    ? s.your_exchange?.drawn_card_ids : []);
  const aside = new Set(s.your_exchange?.set_aside_card_ids);
  const leaving = ordered.filter(({card}) => aside.has(card.id)).map(({card}) => cardName(card, equal));
  function indicate(id) {
    for (const { button, card, label } of buttons) {
      const picked = card.id === id;
      button.classList.toggle('chosen', picked);
      button.setAttribute('aria-label', (button.disabled ? '' : picked ? verb + ' ' : 'Select ') + label);
      if (picked) live.textContent = label + ' selected. ' +
        (leaving.length ? 'Burns ' + leaving.join(', ') + '. ' : '') + 'Activate again to ' + verb.toLowerCase() + '.';
    }
    if (id == null) live.textContent = '';
  }
  function select(id) {
    selection.id = id;
    indicate(id);
  }
  function play(id, lifted) {
    if (hand.inert || hand.dataset.submitting === 'true' || !legal.has(id) || !hand.isConnected) return;
    hand.dataset.submitting = 'true';
    select(null);
    // A rejected live submission leaves this view mounted. Unlock immediately on feedback or after 1.5s.
    lockActionButtons(hand, {
      timeout: 1500,
      onUnlock: () => {
        if (!hand.isConnected) return;
        delete hand.dataset.submitting;
        if (lifted?.isConnected) {
          lifted.style.translate = '';
          lifted.classList.remove('pulling', 'ready');
        }
      },
    });
    ctx.sendAction({action:showing ? 'show_off_card' : 'play_card', card_id:id});
  }
  const makeCardLabel = (card, trumpSuit) => {
    const p = cardParts(card);
    const role = pitchCardRole(card, trumpSuit, s.rules?.points_mode);
    const name = p.isJoker ? (equal ? 'Joker' : p.label + ' joker') : p.rankKey + ' of ' + p.suitKey;
    return name + (role.kind === 'off_jack' ? ', off-jack' : role.kind === 'off_three' ? ', off-three' : '')
      + (arrived.has(card.id) ? ', drawn from kitty' : '')
      + (aside.has(card.id) ? ', set aside to burn' : '');
  };
  for (const { card } of ordered) {
    const p = cardParts(card);
    const button = element('button', 'pc-held');
    button.type = 'button';
    button.draggable = false;
    button.ondragstart = (e) => e.preventDefault();
    const label = makeCardLabel(card, trump);
    button.disabled = !legal.has(card.id) || aside.has(card.id);
    if (arrived.has(card.id)) button.classList.add('pc-arrived');
    if (aside.has(card.id)) button.classList.add('pc-burning');
    button.dataset.card = card.id;
    const tab = element('span', 'pc-play' + (p.isJoker ? ' is-joker' : ''));
    const verb = showing && legal.has(card.id) ? 'Show' : 'Play';
    tab.innerHTML = actionCardHtml(verb, card, { equalJokers: equal, compactJoker: p.isJoker });
    if (s.showing_off?.card.id === card.id) button.classList.add('pc-showing');
    button.append(tab, pitchFace(card, equal));
    buttons.push({button, card, label});
    hand.append(button);
    if (button.disabled) {
      continue;
    }
    let drag, dragged, lifted, resetDraggedTimer = null;
    const clearDraggedTimer = () => {
      if (resetDraggedTimer != null) {
        clearTimeout(resetDraggedTimer);
        resetDraggedTimer = null;
      }
    };
    const scheduleDraggedReset = () => {
      clearDraggedTimer();
      resetDraggedTimer = setTimeout(() => {
        dragged = false;
        resetDraggedTimer = null;
      }, 0);
    };
    const unbindWindow = () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', onPointerUp);
      window.removeEventListener('pointercancel', release);
    };
    function move(e) {
      if (drag?.id !== e.pointerId) return;
      if (!button.isConnected) {
        release();
        return;
      }
      const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
      if (-dy > drag.maxUp) drag.maxUp = -dy;
      // Upward-only jitter gate (18px lift threshold): horizontal or downward hand tremor never swallows clicks.
      if (!lifted && dy < -18 && -dy > Math.abs(dx) * 0.6) {
        lifted = true;
        if (!drag.captured) {
          try {
            button.setPointerCapture(e.pointerId);
            drag.captured = true;
          } catch {}
        }
        button.classList.add('pulling');
        indicate(card.id);
      }
      if (lifted) {
        drag.ready = dy < -44 && -dy > Math.abs(dx);
        button.classList.toggle('ready', drag.ready);
        button.style.translate = `0 ${Math.min(0,dy)}px`;
      }
    }
    function release() {
      if (!drag) return;
      const d = drag;
      drag = null;
      unbindWindow();
      const wasLifted = lifted;
      const heldMs = performance.now() - d.t;
      if (wasLifted && (d.maxUp >= 28 || heldMs > 300)) {
        dragged = true;
        scheduleDraggedReset();
      } else {
        dragged = false;
      }
      lifted = false;
      button.classList.remove('ready','pulling');
      button.style.translate = '';
      if (wasLifted) indicate(selection.id);
    }
    function onPointerUp(e) {
      if (drag?.id !== e.pointerId) return;
      if (!button.isConnected) {
        release();
        return;
      }
      move(e);
      if (!drag.ready) return release();
      // Keep the card at the release point until the dealer accepts it.
      drag = null;
      unbindWindow();
      lifted = false;
      dragged = true;
      scheduleDraggedReset();
      button.classList.remove('ready');
      play(card.id, button);
    }
    button.onpointerdown = e => {
      if (hand.inert || hand.dataset.submitting === 'true' || !e.isPrimary || e.button !== 0) return;
      clearDraggedTimer();
      drag = {id:e.pointerId, x:e.clientX, y:e.clientY, t:performance.now(), maxUp:0, ready:false, captured:false};
      dragged = lifted = false;
      window.addEventListener('pointermove', move);
      window.addEventListener('pointerup', onPointerUp);
      window.addEventListener('pointercancel', release);
    };
    button.onlostpointercapture = release;
    button.onclick = e => {
      if (hand.inert || hand.dataset.submitting === 'true' || !hand.isConnected) return;
      if (dragged && e.detail) {
        dragged = false;
        clearDraggedTimer();
        return;
      }
      dragged = false;
      clearDraggedTimer();
      if (selection.id === card.id) play(card.id);
      else select(card.id);
    };
  }
  select(selection.id);
  return {
    hand,
    clear: () => {
      if (selection.id == null) return false;
      select(null);
      return true;
    },
    reorder: (nextOrdered, nextTrump) => {
      const byId = new Map(buttons.map((entry) => [entry.card.id, entry]));
      const nextButtons = [];
      for (const { card } of nextOrdered) {
        const entry = byId.get(card.id);
        if (!entry) continue;
        entry.label = makeCardLabel(card, nextTrump);
        nextButtons.push(entry);
        hand.append(entry.button);
      }
      buttons.length = 0;
      buttons.push(...nextButtons);
      indicate(selection.id);
    },
  };
}

function seatScoreInfo(view, seatId) {
  const s = view.state || {};
  const seats = s.seats || [];
  const scores = view.scores || {};
  const value = scores[seatId] ?? s.last_ledger?.cumulative_scores?.[seatId] ?? 0;
  let isWinner = false;
  if (s.winner) {
    const fixed = seats.length === 4 || seats.length === 6;
    const pairs = seats.length === 6 && s.rules?.six_player_teams === '2v2v2';
    const wIdx = seats.indexOf(s.winner);
    const sIdx = seats.indexOf(seatId);
    if (fixed && wIdx >= 0 && sIdx >= 0) {
      isWinner = sIdx % (pairs ? 3 : 2) === wIdx % (pairs ? 3 : 2);
    } else {
      isWinner = s.winner === seatId;
    }
  }
  return { value, isWinner };
}

function createChairScoreBadge(view, seatId) {
  const { value, isWinner } = seatScoreInfo(view, seatId);
  const badge = element('span', 'pc-chair-score' + (isWinner ? ' is-winner' : ''), String(value));
  badge.dataset.scoreSeat = seatId;
  badge.setAttribute('aria-label', 'Score ' + value);
  return badge;
}

function fitDecision(well, available) {
  const choices = well.querySelector('.pc-options, .pc-suits');
  if (!choices || !choices.children.length) return;
  const gap = parseFloat(getComputedStyle(choices).rowGap) || 4;
  const width = well.clientWidth;
  const call = choices.classList.contains('pc-options');
  const hasAlone = call && [...choices.children].some(b => b.value === 'alone');
  const slots = choices.children.length + (hasAlone ? 1 : 0); // Alone occupies two card widths when present.
  const canFit = min => Math.max(1, Math.floor((width + gap) / (min + gap)));
  const minimumRows = slots > 8 ? 2 : 1;
  const tightRows = call ? Math.max(minimumRows, Math.ceil(slots / canFit(37))) : 1;
  const inline = available < (tightRows + 2) * (44 + gap) - gap;
  well.classList.toggle('pc-inline', inline);
  const header = well.querySelector('.pc-decision-head')?.offsetHeight || 0;
  const action = well.querySelector('.pc-commit')?.offsetHeight || 0;
  const fixed = inline ? Math.max(header, action) + gap : header + action + 2 * gap;
  const room = Math.max(1, Math.floor((available - fixed + gap) / (44 + gap)));
  let rows = call ? Math.max(minimumRows, Math.ceil(slots / canFit(42))) : 1;
  if (rows > room) rows = Math.max(tightRows, room);
  const columns = call ? Math.ceil(slots / rows) : 4;
  const optionWidth = (width + gap) / columns - gap;
  const desired = call ? Math.min(79, optionWidth * 1.28) : 74;
  const height = Math.max(inline ? 36 : 44, Math.floor(Math.min(desired, (available - fixed + gap) / rows - gap)));
  choices.style.setProperty('--choice-height', height + 'px');
  if (call) {
    choices.style.gridTemplateColumns = 'repeat(' + 2 * columns + ', minmax(0,1fr))';
    // Half-column tracks keep the short rows centered without changing target sizes.
    let index = 0;
    for (let row = 0; row < rows && index < choices.children.length; row++) {
      const count = Math.floor(slots / rows) + (row < slots % rows ? 1 : 0);
      let start = columns - count + 1;
      for (let i = 0; i < count && index < choices.children.length;) {
        const button = choices.children[index++];
        if (!button) break;
        const span = button.value === 'alone' ? 2 : 1;
        const clampedSpan = Math.min(span, Math.max(1, columns - Math.floor((start - 1) / 2)));
        button.style.gridColumn = start + ' / span ' + 2 * clampedSpan;
        start += 2 * clampedSpan;
        i += span;
      }
    }
  }
}

const histories = new WeakMap();

function opening({ phase, state }) {
  return phase === 'kitty' || phase === 'play' && state.trick_number === 1 && !state.last_trick;
}

// Count only the cards handled by this action. A pass can refill a teammate,
// or return an unchanged pack to a teammate who already has six.
export function pitchActivity(before, view) {
  const s = view.state;
  const initial = Boolean(before && !before.trump && s.trump && s.rules?.points_mode !== 'three');
  const changes = [];
  if (before && s.trump && s.rules?.points_mode !== 'three') {
    for (const [seat, stats] of Object.entries(s.seat_exchange || {})) {
      const prev = before.seat_exchange?.[seat];
      const turned = stats.kitty_cards_looked - (prev?.kitty_cards_looked || 0);
      const kept = stats.drew_from_kitty - (prev?.drew_from_kitty || 0);
      const burned = stats.burned_trumps - (prev?.burned_trumps || 0);
      const drops = initial ? Math.max(0, (before.hand_counts?.[seat] || 0) - stats.kept_initial) : 0;
      if (turned || burned || drops) changes.push({seat, turned, kept, burned, drops});
    }
  }
  const pass = before?.kitty?.holder && s.exchange_log?.slice(before.exchange_log?.length || 0)
    .findLast(e => e.kind === 'kitty_pass');
  return { initial, pass, changes, turned: changes.reduce((n, c) => n + c.turned, 0),
    burned: changes.some(c => c.burned) };
}

function remember(root, view, me, reset) {
  const { state: s, phase } = view;
  const id = JSON.stringify([me, view.seat, s.hand_number, s.dealer, s.seats]);
  const previous = histories.get(root);
  const fresh = reset || previous?.id !== id || view.version < previous.version;
  const h = fresh ? { id, poses:new Map() } : previous;
  const now = performance.now();
  if (phase === 'auction' && !s.auction?.history?.length && (fresh || previous?.phase !== phase))
    h.dealt = now;
  if (h.phase === 'auction' && s.auction?.history?.length > h.bids)
    h.bid = { seat: s.auction.history.at(-1).seat, time: now };
  h.bids = s.auction?.history?.length || 0;
  if (h.phase === 'auction' && phase.startsWith('choose_trump')) h.won = now;
  if (h.version !== view.version) {
    const batch = pitchActivity(h.before, view);
    const own = s.your_exchange;
    const seen = h.before?.your_exchange;
    // A late join has no prior hand to animate. Never reconstruct anyone
    // else's faces from public counts or the discard log.
    if (batch.initial && own) {
      const retained = new Set(s.your_hand.map(c => c.id));
      h.discards = h.before.your_hand.filter(c => !retained.has(c.id));
    }
    h.batch = h.before && opening(view) ? {
      ...batch, start: now, from: h.poses, fromStock: h.stock,
      closing: h.phase === 'kitty' && phase === 'play' ? h.pocket : null,
      flips: (own?.kitty_cards || []).slice(seen?.kitty_cards?.length || 0),
    } : null;
    h.poses = new Map();
    h.before = phase === 'auction' || phase.startsWith('choose_trump') || opening(view) || phase === 'exchange' ? s : null;
    if (phase === 'play' && s.current_trick?.length || !h.before) h.discards = null;
    if (phase !== 'play' && phase !== 'kitty' || (s.current_trick?.length || 0) > 1) h.lastWaste = null;
  }
  h.phase = phase;
  h.version = view.version;
  histories.set(root, h);
  return h;
}

function backPose(index, n) {
  const offset = index - (n - 1) / 2;
  return { left: `${50 + offset * Math.min(18, 66 / Math.max(n - 1, 1))}%`,
    rotate: `${offset * Math.min(8, 32 / n)}deg` };
}

function faceAt(from, to) {
  return 'translate(' + (from.left - to.left) + 'px,' + (from.top - to.top) + 'px) scale(' + from.width / to.width + ')';
}

function turnMarker(name, verb) {
  const who = name == null ? 'Your' : possessive(name);
  const beacon = element('span', 'pc-turn');
  const actorEl = element('span', 'pc-actor', who);
  applyPlayerNameSizing(actorEl, name == null ? 'You' : name);
  beacon.append(actorEl, ' ', element('span', 'pc-verb', verb));
  beacon.setAttribute('role', 'status');
  return beacon;
}

function backsFor(name, n) {
  const cards = element('div', 'pc-backs');
  cards.dataset.cards = String(n);
  cards.setAttribute('role', 'img');
  cards.setAttribute('aria-label', name + (name === 'You' ? ' have ' : ' has ') + n + (n === 1 ? ' card' : ' cards') + ' left');
  cards.innerHTML = back.repeat(n);
  [...cards.children].forEach((node, j) => Object.assign(node.style, backPose(j, n)));
  return cards;
}

function handAt(field, seat, s, me) {
  const seatIdx = s.seats.indexOf(seat);
  if (seatIdx < 0) return null;
  const myIdx = s.seats.indexOf(me);
  const place = myIdx >= 0
    ? (seatIdx - myIdx + s.seats.length) % s.seats.length
    : seatIdx + 1;
  return field.querySelector('[data-place="' + place + '"] .pc-backs');
}

function placeKitty(field, deck, panel, holder, s, me) {
  deck.style.translate = '';
  const area = field.getBoundingClientRect();
  const near = holder && holder !== me && handAt(field, holder, s, me);
  if (near) {
    const rawRect = near.getBoundingClientRect();
    const anchor = rawRect.width > 0 ? near : (near.closest('.pc-chair')?.querySelector('.fch-seat-video-frame') || near);
    const backs = anchor.getBoundingClientRect();
    const box = deck.getBoundingClientRect();
    // A partner can empty the pack while filling. The first trick's field
    // already spans the videos, so use the felt below the hands for that pass.
    if (!panel) {
      const x = backs.left + backs.width / 2 - area.left;
      const center = Math.max(.32 * area.width, Math.min(.68 * area.width, x));
      deck.style.left = center - box.width/2 + 'px';
      deck.style.top = 'calc(var(--tray-top) + min(28px, 4cqh))';
      deck.style.bottom = 'auto';
      return deck.getBoundingClientRect();
    }
    const room = panel.closest('.pc-center').getBoundingClientRect();
    const waste = deck.parentElement?.querySelector('.pc-waste');
    const hasWaste = Boolean(waste && waste.childElementCount > 0);
    let maxRight = room.right - box.width - 4;
    if (hasWaste) {
      const wasteRect = waste.getBoundingClientRect();
      if (wasteRect.width > 0 && wasteRect.left >= box.left) {
        maxRight = Math.min(maxRight, Math.max(box.left, wasteRect.left - box.width - 6));
      }
    }
    const left = Math.max(room.left + 4, Math.min(backs.left + backs.width / 2 - box.width / 2, maxRight));
    const top = Math.min(box.top, room.top + 11);
    deck.style.translate = (left - box.left) + 'px ' + (top - box.top) + 'px';
  }
  return deck.getBoundingClientRect();
}

function kittyTable(root, field, hand, view, h, ctx, me, motion, waitingForCards) {
  const s = view.state, batch = h.batch;
  const mine = s.your_exchange || {};
  const equal = s.rules?.first_joker_high ?? true;
  const drawn = new Set(mine.drawn_card_ids);
  const look = mine.kitty_cards || [];
  const elapsed = batch ? performance.now() - batch.start : Infinity;
  const rolling = motion && batch && !batch.done;
  const begin = batch?.initial ? pitchPace.drop : batch?.pass ? pitchPace.pass : 0;
  const end = begin + (batch?.turned || 0) * pitchPace.flip;
  const animations = [], moving = [];
  function run(node, frames, start, duration, easing = 'ease-in-out') {
    if (!rolling || !node || elapsed >= start + duration) return;
    const fx = node.animate(frames, {delay:start - elapsed, duration, fill:'backwards', easing});
    animations.push(fx);
  }
  function reveal(node, at) {
    run(node, [{visibility:'hidden',opacity:0}, {visibility:'visible',opacity:1}], at, 90);
  }
  const area = field.getBoundingClientRect();
  const occupied = s.current_trick?.length;
  const seenBefore = look.length - (batch?.flips.length || 0);
  const finalDiscards = [...(h.discards || []), ...look.filter(c => !drawn.has(c.id))];
  const stock = s.kitty?.remaining ?? s.stock_count ?? 0;
  const waiting = !occupied && (view.phase === 'kitty' || rolling && elapsed < end);
  const pocket = element('div', 'pc-pocket');
  let deck, waste;
  if (waiting || !occupied && finalDiscards.length) {
    if (stock || batch?.turned || batch?.pass) {
      deck = element('span','pc-stock');
      deck.innerHTML = back;
      deck.setAttribute('role', 'img');
      deck.setAttribute('aria-label', 'Kitty');
      if (!waiting) deck.style.visibility = 'hidden';
      pocket.append(deck);
    }
    waste = element('span','pc-waste');
    const top = finalDiscards.at(-1);
    if (top) {
      waste.append(pitchFace(top, equal));
      waste.dataset.label = view.phase === 'kitty' && s.kitty.holder !== me ? 'Your discard' : 'Discard';
      waste.setAttribute('role','img');
      waste.setAttribute('aria-label','Discard pile, ' + cardName(top, equal) + ' on top');
    }
    pocket.append(waste);
    if (view.phase === 'kitty') field.querySelector('.pc-kitty')?.prepend(pocket);
    else field.append(pocket);
    h.lastWaste = top && waste ? { card: top, label: waste.dataset.label, rect: waste.getBoundingClientRect(), equal } : null;
  } else {
    h.lastWaste = null;
  }
  const filled = !stock && !occupied && batch?.changes.find(c => c.seat !== me && c.turned);
  if (view.phase !== 'kitty' && filled) {
    const actorName = cleanSeatLabel(ctx.seats, filled.seat, me);
    const traceMsg = filled.kept
      ? `${actorName} drew ${filled.kept} ${filled.kept === 1 ? 'card' : 'cards'} from the kitty`
      : `${actorName} kept none from the kitty`;
    const fireTrace = () => {
      if (field.isConnected) {
        showTableToast(field.closest('#game-root') || field, traceMsg, {
          key: `pitch:trace:${s.hand_number || 1}:${filled.seat}:${filled.kept || 0}`,
          duration: 3200,
        });
      }
    };
    if (rolling && end > 0) setTimeout(fireTrace, end);
    else fireTrace();
  }
  const panel = field.querySelector('.pc-kitty');
  let label = panel?.querySelector('.pc-remaining');
  const holder = s.kitty?.holder || batch?.pass?.to || filled?.seat;
  const deckRect = deck && placeKitty(field, deck, panel, holder, s, me);
  h.stock = stock ? deckRect : null;
  if (!rolling) return;

  // Use a single small landing spot. Only the latest face is visible,
  // regardless of the number of misses or how many times a pack is passed.
  const wasteRect = waste?.getBoundingClientRect();
  const timers = [];
  function settle(node, from) {
    if (!node || !from?.width) return;
    const to = node.getBoundingClientRect();
    if (!to.width) return;
    node.style.transformOrigin = 'top left';
    run(node, [{transform:faceAt(from,to)}, {transform:'none'}], 0, 580);
  }
  if (batch.closing) {
    settle(field.closest('.pitch-surface')?.querySelector('.pc-medallion') || field.querySelector('.pc-slip'), batch.closing.slip);
    if (!batch.pass) settle(deck, batch.fromStock);
    if (!batch.flips.length) settle(waste, batch.closing.waste);
  }
  if (batch.pass && batch.fromStock && deckRect) {
    // A transfer can leave the count unchanged. Carry the entire face-down pack,
    // even when both hands are already full.
    const pack = deck.cloneNode(true);
    pack.setAttribute('aria-hidden', 'true');
    pack.classList.add('pc-flight');
    Object.assign(pack.style, {translate:'none', left:deckRect.left-area.left+'px',
      top:deckRect.top-area.top+'px', width:deckRect.width+'px', visibility:'hidden'});
    field.append(pack);
    moving.push(pack);
    const from = batch.fromStock;
    const mid = { left:(from.left + deckRect.left)/2 - 18,
      top:(from.top + deckRect.top)/2, width:deckRect.width*1.1 };
    run(pack, [from,mid,deckRect].map((at,i) => ({visibility:'visible',
      transform:faceAt(at,deckRect) + (i === 1 ? ' rotate(-7deg)' : '')})),0,begin);
    reveal(deck,begin-60);
  }
  let restoreTurn;
  if (filled && !batch?.initial && deck && elapsed < end) {
    const next = field.querySelector('.pc-turn');
    const caption = handAt(field, filled.seat, s, me)?.closest('.pc-chair')?.querySelector('.pc-caption');
    if (next && caption) {
      const slot = document.createComment('lead');
      next.replaceWith(slot);
      const marker = turnMarker(cleanSeatLabel(ctx.seats, filled.seat, me), 'kitty');
      const nameNode = caption.querySelector('.pc-name');
      if (nameNode) nameNode.after(marker);
      else caption.prepend(marker);
      restoreTurn = () => { marker.remove(); slot.replaceWith(next); };
    }
    const count = element('span','pc-last-count');
    label = element('span','pc-remaining');
    count.append(label, ' left');
    deck.append(count);
  } else if (!panel && elapsed < end) {
    const lead = field.querySelector('.pc-seats .pc-turn');
    if (lead) {
      const caption = lead.parentElement;
      lead.remove();
      restoreTurn = () => {
        const nameNode = caption.querySelector('.pc-name');
        if (nameNode) nameNode.after(lead);
        else caption.prepend(lead);
      };
    }
  }
  if (label && batch.turned) {
    for (let i=0; i<=batch.turned; i++) {
      const time = (i ? begin + i*pitchPace.flip - 120 : 0) - elapsed;
      const show = () => { label.textContent = stock + batch.turned - i; };
      if (time <= 0) show();
      else timers.push(setTimeout(show,time));
    }
  }
  const targets = new Map([...(hand?.querySelectorAll('.pc-held') || [])].map(b => [Number(b.dataset.card),b]));
  function flight(card, from, to, start, ms, turn = false, stays = false) {
    if (!from || !to || !from.width || !to.width || elapsed >= start + ms && !stays) return;
    const piece = element('span', 'pc-flight');
    piece.setAttribute('aria-hidden','true');
    const paper = pitchFace(card, equal);
    piece.append(paper);
    Object.assign(piece.style, { left:to.left-area.left+'px',top:to.top-area.top+'px',width:to.width+'px' });
    field.append(piece);
    moving.push(piece);
    const small = Math.min(from.width,to.width);
    const inHand = turn ? to : from;
    const atHand = {left:inHand.left, top:inHand.top, width:small};
    const edge = {left:(turn ? from : to).left, top:atHand.top - small * 1.47, width:small};
    const lifted = {left:from.left + (stays ? Math.sign(to.left - from.left) : 1) * small, top:from.top-small*.33, width:small};
    const near = {left:to.left,top:atHand.top-small*.9,width:small};
    const frame = (pos, offset, opacity = 1) => ({transform:faceAt(pos,to), offset, opacity});
    if (turn) {
      piece.insertAdjacentHTML('beforeend',back);
      run(piece.lastChild,[{opacity:1},{opacity:1,offset:.46},{opacity:0,offset:.52},{opacity:0}], start, 360);
      piece.lastChild.style.opacity = 0;
    }
    // Only expand a keeper as it enters the hand. Outgoing paper folds
    // down at the hand edge before crossing the table.
    const travel = turn ? [
      frame(from,0,0),frame(from,.07),
      {...frame(lifted,.23),transform:faceAt(lifted,to)+' rotateY(90deg)'},
      frame(lifted,.32),
      ...(!stays ? [frame(edge,.47),frame(near,.79),frame(atHand,.84)] : []),
    ] : [
      frame(from,0),frame(atHand,.27),
      ...(stays ? [frame(edge,.54)] : []),
    ];
    run(piece, [...travel,frame(to,.95),frame(to,1,stays ? 1 : 0)],start,ms,'linear');
    piece.style.opacity = stays ? 1 : 0;
    return piece;
  }
  const outgoing = batch.initial ? h.discards || [] : [];
  // Close the gaps in each row as it fills. No empty slot should give
  // away the rank of the next keeper.
  const arrivals = new Map();
  const incoming = batch.flips.flatMap((card,i) =>
    drawn.has(card.id) ? [{id:card.id, at:begin+i*pitchPace.flip+645}] : []);
  const mirror = [...field.querySelectorAll('.pc-home .back')];
  incoming.forEach((c, i) => reveal(mirror[mirror.length - incoming.length + i], c.at));
  if (incoming.length || batch.initial) {
    for (const upper of [true,false]) {
      const row = [...targets].filter(([,btn]) => btn.classList.contains('pc-upper') === upper);
      const line = row.map(([id,btn]) => ({id,btn,box:btn.getBoundingClientRect()}))
        .sort((a,b) => a.box.left - b.box.left);
      const order = incoming.filter(c => row.some(([id]) => id === c.id));
      if (!line.length) continue;
      const finish = end || pitchPace.drop;
      const frames = new Map();
      const visible = line.filter(p => !order.some(c => c.id === p.id));
      const place = (at, ms) => {
        const step = line.length < 2 ? 0 : line[1].box.left - line[0].box.left;
        const center = (line[0].box.left + line.at(-1).box.left) / 2;
        visible.sort((a,b) => a.box.left - b.box.left);
        visible.forEach(({id,box},i) => {
          const left = center + step*(i-(visible.length-1)/2);
          const pos = {width:box.width,top:box.top,left};
          const key = {transform:faceAt(pos,box),offset:at/finish,easing:'ease-in-out'};
          const list = frames.get(id) || [];
          const old = batch.from.get(id);
          if (list.length) list.push({...list.at(-1),offset:(at-ms)/finish});
          else if (old) list.push({...key,transform:faceAt(old,box),offset:0});
          else arrivals.set(id,pos);
          list.push(key);
          frames.set(id,list);
        });
      };
      place(batch.initial ? 875 : batch.pass ? 560 : 280,0);
      for (const c of order) {
        visible.push(line.find(p => p.id === c.id));
        place(c.at,320);
      }
      for (const [id,keys] of frames)
        run(targets.get(id),[...keys,{transform:'none',offset:1}],0,finish,'linear');
    }
  }
  if (wasteRect) {
    const earlier = look.slice(0,seenBefore).filter(c => !drawn.has(c.id)).at(-1) || (!batch.initial && h.discards?.at(-1));
    if (earlier && batch.flips.length) {
      const top = flight(earlier,wasteRect,wasteRect,-1,1,false,true);
      settle(top, batch.closing?.waste);
    }
    outgoing.forEach((c, i) => flight(c,batch.from.get(c.id),wasteRect,50+i*55,505,false,true));
    batch.flips.forEach((card,i)=>{
      const kept = drawn.has(card.id);
      const btn = targets.get(card.id);
      const start = begin+i*pitchPace.flip;
      if (kept) reveal(btn, start+720);
      flight(card,deckRect,kept ? arrivals.get(card.id) : wasteRect,start,780,true,!kept);
    });
    if (batch.flips.length || outgoing.length) reveal(waste.firstChild, end);
    if (outgoing.length) run(waste, [{opacity:0},{opacity:1}],400,160);
  }
  if (batch.turned || batch.pass || batch.initial) {
    if (batch.initial || batch.pass || !panel) {
      reveal(field.querySelector('.pc-self .pc-turn'),end);
      reveal(panel?.querySelector('.pc-kitty-actions'),end);
    }
    if (ctx.summary && elapsed < end && !panel) {
      ctx.summary.textContent = batch.turned ? 'Going through the kitty.' : 'Discarding off-suit cards.';
    }
  }
  // Only a discard leaves the table here. Burns travel with the lead.
  for (const change of batch.changes) {
    if (change.seat === me) continue;
    const cards = handAt(field, change.seat, s, me);
    if (!cards) continue;
    const last = [...cards.children];
    const base = last.length - change.kept;
    const excess = change.drops;
    const source = element('span', '');
    source.innerHTML = back.repeat(excess);
    const fan = cards.getBoundingClientRect();
    const chairEl = cards.closest('.pc-chair');
    const inDock = cards.classList.contains('pc-dock-fan');
    const hostEl = inDock && chairEl ? chairEl : cards;
    const hostRect = hostEl.getBoundingClientRect();
    const start = 35 * Number(chairEl?.dataset.place || 0);
    for (const [i, node] of [...source.children].entries()) {
      if (!wasteRect || elapsed >= start + 810) break;
      hostEl.append(node);
      moving.push(node);
      const pose = backPose(i+base,excess+base);
      const x = wasteRect.left + wasteRect.width/2 - (inDock ? hostRect.left + hostRect.width/2 : fan.left + fan.width/2);
      const y = wasteRect.top + wasteRect.height/2 - (inDock ? fan.top : fan.top);
      if (inDock) {
        Object.assign(node.style, {
          position: 'absolute',
          left: (fan.left + fan.width / 2 - hostRect.left) + 'px',
          top: (fan.top - hostRect.top) + 'px',
          width: (parseFloat(cards.style.getPropertyValue('--dock-card-w')) || 22) + 'px',
          height: 'auto',
          pointerEvents: 'none',
          translate: '-50% 0',
          zIndex: '6',
          opacity: '0',
        });
        const stacked = { transform:`translate(${wasteRect.left + wasteRect.width/2 - (fan.left + fan.width/2)}px,calc(${y}px - 50%))`, rotate:'0deg', opacity:1 };
        run(node, [
          { transform:'none', opacity:1 },
          { transform:'translateY(80%)', opacity:1, offset:.37 },
          { ...stacked, offset:.91 }, { ...stacked, opacity:0 },
        ], start, 810);
      } else {
        Object.assign(node.style,pose,{opacity:0});
        const packet = { left:'50%', rotate:'0deg', opacity:1 };
        const stacked = { ...packet, transform:`translate(${x}px,calc(${y}px - 50%))` };
        run(node, [
          {...pose, opacity:1, transform:'none'},
          {...packet, transform:'translateY(80%)', offset:.37},
          {...stacked, offset:.91}, {...stacked, opacity:0},
        ], start, 810);
      }
    }
    last.forEach((node,i)=>{
      if (i<base && base+excess) {
        if (inDock) {
          const prevCount = base + excess;
          const prevFanW = parseFloat(cards.style.width) || 82;
          const cardW = parseFloat(cards.style.getPropertyValue('--dock-card-w')) || 21;
          const span0 = Math.max(0, prevFanW - cardW - 4);
          const x0 = prevCount === 1 ? prevFanW / 2 : (cardW / 2 + 2 + (i / (prevCount - 1)) * span0);
          const off0 = i - (prevCount - 1) / 2;
          const rot0 = `${off0 * Math.min(5, 18 / Math.max(prevCount, 1))}deg`;
          run(node, [{ left: x0 + 'px', rotate: rot0 }, { left: node.style.left, rotate: node.style.rotate }], 190, 660);
        } else {
          run(node,[backPose(i,base+excess),backPose(i,last.length)],190,660);
        }
      }
      if (i>=base) {
        const time = begin + (end - begin)*(i-base+1)/change.kept - 510;
        const dest = node.getBoundingClientRect();
        const source = deckRect ? faceAt(deckRect,dest) : 'translateY(94%)';
        run(node,[{transform:source,opacity:0},{opacity:1,offset:.2},{transform:'none',opacity:1}],time,510);
      }
    });
  }
  function finish() {
    if (!field.isConnected) return;
    batch.done = true;
    restoreTurn?.();
    for (const control of waitingForCards) control.disabled = false;
    if (hand && !field.closest('.pc-landing')) hand.inert = false;
    if (ctx.summary && (batch.turned || outgoing.length)) ctx.summary.textContent = view.summary;
    for (const a of animations) a.cancel();
    for (const p of moving) p.remove();
    if (!stock && deck) deck.style.visibility = 'hidden';
    if (!stock && !waste?.firstChild) pocket.remove();
  }
  const left = end + 110 - elapsed;
  if (left <= 0) return finish();
  const timer = window.setTimeout(finish,left);
  return () => { clearTimeout(timer); timers.forEach(clearTimeout); };
}


function dealAndBid(table, view, me, h, hand, seats, center, myself, medallion, relayout) {
  const s = view.state;
  const now = performance.now();
  const chairs = new Map();
  const players = s.seats || [];
  const start = players.indexOf(me);
  for (const chair of seats.querySelectorAll('[data-place]')) {
    const place = Number(chair.dataset.place);
    const pIdx = start >= 0 ? (start + place) % players.length : place - 1;
    if (players[pIdx] != null) chairs.set(players[pIdx], chair);
  }
  if (start >= 0) chairs.set(me, myself);
  const current = table.querySelector('.pc-turn');
  const spot = current?.getBoundingClientRect();
  const previous = h.lastSpot;
  h.lastSpot = spot;
  const elapsed = now - h.dealt;
  const dealing = view.phase === 'auction' && !h.bids && Number.isFinite(elapsed) && elapsed < pitchPace.deal;
  let dealTimer = null;
  const wait = (node, delay) => {
    if (!node || delay <= 0) return null;
    return node.animate([{ opacity: 0, visibility: 'hidden' }, { opacity: 0, visibility: 'hidden' }],
      { duration: delay });
  };
  if (dealing) {
    const dealer = players.indexOf(s.dealer);
    const pause = Math.max(0, pitchPace.deal - elapsed);
    // Stage 1: Center Brass Dealer Ring framing the live riffling House Deck
    medallion?.startDealing(players.length, pause);
    const origin = medallion
      ? medallion.getDeckCenter()
      : (() => {
          const area = table.getBoundingClientRect();
          return { x: area.left + area.width / 2, y: area.top + area.height * 0.48 };
        })();
    const count = Math.max(1, players.length * (s.your_hand?.length || s.rules?.deal_cards || 9) - 1);
    const flights = [];
    const leadIn = Math.min(360, pause * 0.16);
    const span = Math.max(240, pitchPace.deal - 560 - leadIn);
    for (const [id, chair] of chairs) {
      const held = id === me;
      const cards = held ? (hand?.querySelectorAll('.pc-held') || []) : chair.querySelectorAll('.pc-backs .back');
      const place = (players.indexOf(id) - dealer - 1 + players.length) % players.length;
      cards.forEach((card, i) => {
        const index = i * players.length + place;
        const delay = leadIn + (index / count) * span - elapsed;
        if (delay < -520) return;
        const end = card.getBoundingClientRect();
        const x = origin.x - (end.left + end.width / 2);
        const y = origin.y - (end.top + end.height / 2);
        flights.push([card, held, delay, x, y]);
      });
    }
    for (const [card, held, delay, x, y] of flights) {
      if (held) {
        card.animate(
          [
            { transform: `translate(${x.toFixed(1)}px,${y.toFixed(1)}px) scale(0.42) rotate(-6deg)`, opacity: 0 },
            { transform: `translate(${(x * 0.45).toFixed(1)}px,${(y * 0.45 - 14).toFixed(1)}px) scale(0.84) rotate(1.5deg)`, opacity: 1, offset: 0.44 },
            { transform: 'translate(0px,0px) scale(1) rotate(0deg)', opacity: 1 },
          ],
          { delay, duration: 540, fill: 'backwards', easing: MEDALLION_EASE.reveal },
        );
      } else {
        card.animate(
          [
            { transform: `translate(${x.toFixed(1)}px,${y.toFixed(1)}px) scale(0.85)`, opacity: 0 },
            { opacity: 1, offset: 0.22 },
            { transform: 'none', opacity: 1 },
          ],
          { delay, duration: 500, fill: 'backwards', easing: MEDALLION_EASE.reveal },
        );
      }
    }
    const dealStartedAt = performance.now();
    const centerWait = wait(center, pause);
    wait(table.querySelector('.pitch-preview-bar'), pause);
    let settledDeal = false;
    const settleDeal = (finishedEarly = false) => {
      if (settledDeal) return;
      settledDeal = true;
      if (dealTimer != null) {
        clearTimeout(dealTimer);
        dealTimer = null;
      }
      if (!table.isConnected) return;
      table.classList.remove('pc-dealing');
      medallion?.finishDealing(() => relayout?.(), { instant: finishedEarly });
    };
    if (pause > 0) {
      table.classList.add('pc-dealing');
      if (centerWait) {
        centerWait.onfinish = () => {
          const early = (performance.now() - dealStartedAt) < (pause - 90);
          settleDeal(early);
        };
      }
      dealTimer = window.setTimeout(() => settleDeal(false), pause + 20);
    }
  }
  const bid = h.bid;
  const note = chairs.get(bid?.seat)?.querySelector('.pc-bid');
  if (note && now - bid.time < 380)
    note.animate([{opacity:0,transform:'translateY(-11px)'},{opacity:1,transform:'none'}],
      {delay:bid.time-now,duration:380,easing:MEDALLION_EASE.cardPlay});
  if (s.auction?.high_bidder && view.phase === 'auction') {
    h.high = table.querySelector('.pc-bid.leading')?.getBoundingClientRect();
    h.highBidder = s.auction.high_bidder;
  }
  if (spot && previous && !dealing && (note || now - h.won < 500) &&
      Math.hypot(spot.left - previous.left, spot.top - previous.top) > 20) {
    // Move only the turn pip. Names, video and bid slips stay at their chairs.
    const pipNode = element('span','pc-travel');
    const area = table.getBoundingClientRect();
    table.append(pipNode);
    const point = box => 'translate(' + (box.left-area.left) + 'px,' + (box.bottom-area.top-13) + 'px)';
    const travel = pipNode.animate([{transform:point(previous)}, {transform:point(spot)}],
      {duration:370, easing:MEDALLION_EASE.glide});
    current.classList.add('pc-arriving');
    travel.onfinish = () => { pipNode.remove(); current.classList.remove('pc-arriving'); };
  }
  return () => { if (dealTimer != null) clearTimeout(dealTimer); };
}


export function mountPitch(root, view, ctx, { center, ordered, legal, trump, bids, partnerStep, chosenSuit, extra, openScore, holding }) {
  const { state:s, phase, active_seats:active = [] } = view;
  const me = view.seat || ctx.mySeatId;
  const { opponents } = seatsClockwiseFrom(ctx.seats, s.seats, me);
  const online = new Set(ctx.onlineSeatIds || []);
  const a = s.auction || {};
  const isSeated = s.seats.includes(me);
  const scoring = phase === 'hand_summary' || phase === 'game_over';
  const playing = phase === 'play' || holding;
  const table = element('div', 'pitch-surface');
  table.classList.toggle('pc-holding', !!holding);
  table.dataset.phase = scoring ? 'score' : phase;
  table.dataset.count = isSeated ? opponents.length + 1 : opponents.length;
  const field = element('div', 'pc-field');
  const myself = element('div', 'pc-self');
  const seats = element('div', 'pc-seats');
  const score = element('button', 'pc-scores', 'Scores');
  score.insertAdjacentHTML('afterbegin', '<svg aria-hidden="true" width="17" height="18" viewBox="0 0 18 19" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><rect x="2.5" y="2" width="13" height="15" rx="2"/><path d="M6 1v3m6-3v3M6 8h6m-6 4h6"/></svg>');
  score.type = 'button';
  score.onclick = openScore;
  score.setAttribute('aria-haspopup', 'dialog');
  const turn = { auction:'bid', cut:'cut', play:s.showing_off ? 'turn' : s.current_trick?.length ? 'play' : 'lead', exchange:'discard', kitty:'kitty',
    choose_trump:'trump', choose_trump_and_partner:partnerStep ? 'call' : 'trump' }[phase] || 'turn';
  const acting = active.includes(me) ? me : active[0];
  function details(id, chair, camera, name) {
    if (!scoring && acting === id) {
      camera.append(turnMarker(id === me ? null : name, turn));
    }
    if (phase === 'auction' && bids.has(id)) {
      const bid = bids.get(id);
      chair.append(element('span', 'pc-bid' + (a.high_bidder === id ? ' leading' : ''), bid.text));
    } else if ((!scoring || holding) && a.high_bidder === id && phase !== 'cut' && phase !== 'auction') {
      chair.classList.add('pc-bidder');
    }
  }
  if (a.high_bidder && !['cut','auction'].includes(phase)) {
    table.dataset.bidder = String(opponents.findIndex(seat => seat.id === a.high_bidder) + 1);
  }
  const history = remember(root, view, me, ctx.newGame);
  const motion = !prefersReducedMotion();
  let cleanUp, dealCleanUp;
  function mountCamera(chair, id, name) {
    const pod = renderSeatPod({ id, name }, {
      isSelf: id === me,
      isOnline: id === me || online.has(id),
      mediaState: ctx.video?.getSeatMediaState?.(id),
    });
    const caption = pod.querySelector('.fch-seat-name');
    caption.classList.add('pc-caption');
    caption.querySelector('.fch-seat-name-text').classList.add('pc-name');
    chair.append(pod);
    return caption;
  }
  opponents.forEach((seat, i) => {
    const chair = element('div','pc-chair');
    chair.dataset.place = i + 1;
    chair.dataset.seat = seat.id;
    const name = cleanSeatLabel(ctx.seats, seat.id, me);
    const caption = mountCamera(chair, seat.id, name);
    const n = phase === 'cut' ? 0 : s.hand_counts?.[seat.id] ?? 0;
    chair.append(backsFor(name, n));
    if (!scoring && s.out_hands?.some(p => p.seat === seat.id)) {
      const fan = chair.querySelector('.pc-backs');
      fan.classList.add('is-out');
      fan.append(element('span','pc-out','Out'));
      fan.setAttribute('aria-label', name + ' is out, 0 cards left');
    }
    details(seat.id, chair, caption, name);
    caption.append(createChairScoreBadge(view, seat.id));
    seats.append(chair);
  });
  const decision = center.querySelector('.pc-decision');
  if (decision) {
    const beacon = element('span','pc-turn', partnerStep ? 'Your call' : 'Your trump');
    beacon.setAttribute('role', 'status');
    const amount = element('span','pc-amount', a.high_bid_moon ? 'Moon' : 'Bid ' + a.high_bid);
    decision.querySelector('.pc-decision-head').prepend(beacon, amount);
    table.classList.add('pc-choosing');
  } else details(me, myself, myself, 'You');
  const ownSeat = playing && isSeated ? element('div','pc-home') : null;
  if (ownSeat) {
    const fan = backsFor('You', ordered.length);
    fan.setAttribute('aria-hidden', 'true');
    const ownName = element('b', 'pc-name', 'You');
    applyPlayerNameSizing(ownName, 'You');
    ownSeat.append(ownName, fan);
    field.append(ownSeat);
  }
  const canDeclare = phase === 'play' && view.legal_actions?.allowed?.some(a => a.action === 'announce_out');
  if (canDeclare) {
    const declare = element('button','pc-declare', 'I’m out');
    declare.type = 'button';
    declare.onclick = () => {
      if (declare.disabled || declare.dataset.pending === 'true' || !declare.isConnected || hand?.inert || hand?.dataset.submitting === 'true') return;
      lockActionButtons(declare);
      ctx.sendAction({action: 'announce_out'});
    };
    myself.replaceChildren(declare);
  }
  const latestOut = s.out_hands?.at(-1);
  const dealer = s.seats[(s.seats.indexOf(s.dealer) + 1) % s.seats.length];
  const resting = latestOut?.cards?.length && playing ? element('div','pc-resting') : null;
  if (resting) {
    const outName = cleanSeatLabel(ctx.seats,latestOut.seat,me);
    resting.setAttribute('role','img');
    resting.setAttribute('aria-label', outName + (latestOut.seat === me ? ' are' : ' is') +
      ' out. Discarded ' + latestOut.cards.map(c => cardName(c, true)).join(', '));
    for (const card of latestOut.cards) {
      const paper = pitchFace(card,true);
      paper.dataset.exposed = card.id;
      resting.append(paper);
    }
    field.append(resting);
  }
  if (playing && s.showing_off) {
    const { seat, card } = s.showing_off;
    const tease = element('div','pc-off-ace');
    tease.setAttribute('role','img');
    tease.setAttribute('aria-label', cleanSeatLabel(ctx.seats,seat,me) + ' showing ' + cardName(card,true));
    const paper = pitchFace(card,true);
    paper.dataset.exposed = card.id;
    const shownName = cleanSeatLabel(ctx.seats, seat, me);
    const shownEl = element('strong', 'pc-shown-by', shownName);
    applyPlayerNameSizing(shownEl, shownName);
    tease.append(paper, shownEl);
    field.append(tease);
  }
  const live = Boolean(ctx.video);
  if (isSeated) {
    const local = element('div', 'pc-chair pc-video-self');
    local.dataset.place = String(opponents.length + 1);
    local.dataset.seat = me;
    const selfCap = mountCamera(local, me, 'You');
    selfCap.append(createChairScoreBadge(view, me));
    if ((!scoring || holding) && a.high_bidder === me && phase !== 'cut' && phase !== 'auction') {
      local.classList.add('pc-bidder');
    }
    seats.append(local);
  }
  if (live) {
    table.classList.add('pc-live');
  }
  center.className = 'pc-center';
  field.append(seats, center, myself);
  table.append(field);
  const bar = live && root.closest('.app-shell')?.querySelector('.topbar-left');
  (bar || table).append(score);
  const isManualExchange = Boolean(extra?.classList.contains('pitch-two-tier'));
  const mountHand = !scoring && !isManualExchange && (isSeated || ordered.length > 0);
  let currentOrdered = ordered;
  const { hand, clear, reorder } = mountHand
    ? heldCards(root, view, ctx, currentOrdered, legal, trump)
    : { hand: null, clear: () => false, reorder: null };
  // A first click must still land on the same card after a long pause.
  // The final hand already exists in the view while the kitty is turning.
  const batch = history.batch;
  const hasTrickPlays = (s.current_trick?.length || 0) > 0;
  const waitingForCards = [];
  if (motion && !hasTrickPlays && batch && !batch.done && (batch.initial || batch.turned || batch.pass)) {
    if (hand) {
      hand.inert = true;
      waitingForCards.push(...hand.querySelectorAll('button:enabled'));
    }
    waitingForCards.push(...center.querySelectorAll('.pc-kitty-actions button:enabled'));
    for (const control of waitingForCards) control.disabled = true;
  }
  let entered = false;
  if (!scoring) {
    if (isManualExchange) table.append(extra);
    else if (hand) table.append(hand);
    if (extra?.classList.contains('pitch-preview-bar')) table.append(extra);
  }
  bindRootClear(root, !scoring && hand ? clear : () => false);
  root.append(table);

  // Mount persistent Heirloom Brushed Antique Brass Parlor Medallion
  const medallion = mountParlorMedallion(root, table, {
    view, ctx, me, holding, partnerStep, chosenSuit, motion, newGame: Boolean(ctx.newGame),
  });
  table._medallion = medallion;

  const bidder = seats.querySelector('.pc-bidder');
  const hasContractCoin = Boolean((!scoring || holding) && a.high_bidder && !['cut', 'auction', 'choose_trump', 'choose_trump_and_partner'].includes(phase));
  function layout() {
    if (!table.isConnected) return;
    const isHolding = table.classList.contains('pc-holding');
    const isPlaying = phase === 'play' || isHolding;
    const w = table.clientWidth, h = table.clientHeight;
    const count = seats.childElementCount;
    const short = h < 490 && w > h;
    const sixRails = !short && count >= 6 && w >= 960 && h >= 640;
    const stacked = !short && !sixRails && (w < 740 || w < 965 && h > w * 1.24);
    const columns = stacked ? 3 : 6;
    const railLane = sixRails ? Math.max(420, w - 2 * Math.floor(Math.min(248, w * 0.194)) - 36) : w;
    const fit = (railLane - (stacked ? 20 : 28) - (columns - 1) * 8) / columns;
    const size = Math.floor(Math.min(
      fit,
      stacked ? Math.min(w < 620 ? 116 : 150, h * (h < 710 ? .14 : .165))
        : sixRails ? Math.min(118, h * .165)
        : short ? Math.min(108, h * .25, w * .1)
        : Math.min(150, Math.max(h * .17, w * .13), h * .19),
    ));
    const label = Math.max(44, Math.round(size * .35));
    const first = (stacked && currentOrdered.length > 6 || w < 990 && !short && !sixRails && currentOrdered.length > 10) ?
      Math.floor(currentOrdered.length / 2) : 0;
    table.classList.toggle('pc-short',short);
    table.classList.toggle('pc-stacked',stacked);
    table.style.setProperty('--width', size+'px');
    table.style.setProperty('--label', label+'px');
    // Base camera geometry on the viewport, independent of the phase, hand
    // count, media tracks and whose name occupies the caption.
    const rails = short || sixRails;
    const twoRowSeats = !rails && stacked && count >= 5;
    const row = !rails && (stacked || isSeated || live || opponents.length > 4);
    const leftCount = Math.floor(count / 2);
    const rightCount = count - leftCount;
    const maxRailCol = Math.max(leftCount, rightCount);
    const threeDeep = rails && maxRailCol >= 3;
    table.classList.toggle('pc-rails', rails);
    const baseCameraW = Math.floor(
      sixRails ? Math.min(248, w * 0.194)
        : short ? Math.min(w * .17, h * .35)
        : twoRowSeats ? Math.floor((w - 24) / 3)
        : row ? Math.min((w - (count + 1) * 4) / count, h * .31, 340)
        : Math.min(w * .222, h * .308, 352),
    );
    const head = row && !live ? 52 : 6;
    const baseBackGap = Math.min(16, Math.max(4, Math.round(baseCameraW * (sixRails || twoRowSeats ? .03 : .06))));
    const baseBackW = Math.min(
      baseCameraW * (sixRails ? .16 : .235),
      h * (twoRowSeats ? .021 : stacked ? .026 : sixRails ? .028 : threeDeep ? .034 : short ? .043 : .044),
      sixRails ? 24 : 46,
    );
    const baseBelowH = baseBackGap + baseBackW * 1.55;
    const isNarrowSeat = twoRowSeats || stacked || short;
    const useDock = baseCameraW >= 210 || (row && !isNarrowSeat && (w - (count + 1) * 4) / count >= 210);
    const tuckMult = isNarrowSeat ? 0.56 : 0.70;
    const belowH = useDock ? 0 : Math.max(12, baseBackW * (1.55 - tuckMult));
    const saved = Math.max(0, baseBelowH - belowH);
    table.dataset.cardDock = useDock ? 'dock' : 'tuck';

    const cameraW = (row && !isNarrowSeat && !sixRails)
      ? Math.floor(Math.min((w - (count + 1) * 4) / count, h * .31 + saved * 0.85, 340))
      : baseCameraW;
    const backGap = 0;
    const backW = baseBackW;
    const railTop = sixRails ? (live ? 6 : 52) : 2;
    const railSpan = sixRails ? (h - railTop - 6) : h;
    const baseRailFilm = Math.max(28, (threeDeep ? railSpan / maxRailCol - (sixRails ? 10 : 5) : h / 2 - 40) - baseBelowH);
    const railFilm = Math.max(28, (threeDeep ? railSpan / maxRailCol - (sixRails ? (useDock ? 26 : 10) : 5) : h / 2 - 40) - belowH);
    const lift = Math.min(14, Math.round(size * .1));
    const tab = label + lift + 6;
    const twoRows = Math.round(size * .96) + Math.ceil(size * .60 + tab) + tab;
    const baseFilmRoom = h - head - baseBelowH - twoRows - Math.min(26, h * .03) - 43 - 36 - 76;
    const baseCameraH = Math.round(
      sixRails ? Math.min(baseCameraW * 0.75, baseRailFilm, 186)
        : twoRowSeats ? Math.min(baseCameraW * 0.85, h * 0.125, Math.max(66, (baseFilmRoom - 34) / 2))
        : stacked ? Math.min(baseCameraW * 1.6, h * (live ? .20 : .19), Math.max(68, baseFilmRoom))
        : short ? Math.min(baseCameraW * .64, h * .21, baseRailFilm)
        : Math.min(baseCameraW * .78, h * .235),
    );
    const cameraH = Math.round(
      sixRails ? Math.min(cameraW * 0.90, railFilm, 224)
        : twoRowSeats ? Math.min(cameraW * 1.04, baseCameraH + saved)
        : stacked ? Math.min(cameraW * 1.72, baseCameraH + saved)
        : short ? Math.min(cameraW * 0.82, h * 0.27, railFilm)
        : Math.min(cameraW * 0.95, baseCameraH + saved),
    );
    const rowPitch = cameraH + belowH + (twoRowSeats ? (h >= 720 ? 22 : 10) : 0);
    const bottom = head + (twoRowSeats ? rowPitch * 2 - 6 : cameraH + belowH);
    const low = decision ? 0 : rails ? 36 : stacked ? 43 : phase === 'auction' ? 41 : 54;
    const lane = rails ? Math.max(320, w - 2 * cameraW - 28) : w * (row ? .95 : .51);
    const caption = w < 740 || rails ? 36 : 28;
    const maxTrick = Math.min(lane * .35,160);
    const headroom = phase === 'kitty' ? 30 : isPlaying ? tab : extra ? 54 : 8;
    const fullHeight = bottom + low + caption + headroom + size * (1.4 + 1.46) + 14 + Math.min(26,h*.03);
    const bidRoom = h - bottom - 42 - 41 - 48 - size*1.4 - Math.min(26,h*.03);
    const crop = stacked || short || bidRoom < 100 || isPlaying && h < 950 && h < fullHeight ||
      phase === 'kitty' && h - bottom - size * 1.4 < 280;
    table.classList.toggle('pc-cropped',crop);
    const lowerHeight = crop ? Math.round(size * .96) : size * 1.4;
    const upperHeight = !first ? 0 : phase === 'play'
      ? Math.ceil(size * .60 + tab) : Math.round(size * .74);
    const height = lowerHeight + upperHeight;
    const space = phase === 'cut' || (!currentOrdered.length && !isSeated) ? 0 : height + headroom;
    table.style.setProperty('--space', (scoring && !isHolding ? 0 : space)+'px');
    const reserve = phase === 'kitty' && !first && stacked ? Math.round(size * .74) : 0;
    const collectedShown = !s.current_trick?.length && Boolean(table.querySelector('.pc-trick.pc-collected'));
    const lead = (isHolding || collectedShown ? s.last_trick?.plays : s.current_trick)?.[0]?.card.id;
    const layoutKey = [lead,w,h].join('/');
    const fixed = lead != null && history.trick?.key === layoutKey ? history.trick : null;
    const bidderSeatIdx = bidder ? [...seats.children].indexOf(bidder) : -1;
    const bidderInTopTwoRow = twoRowSeats && bidderSeatIdx >= 0 && bidderSeatIdx < 3;
    const tight = fixed ? fixed.tight : threeDeep || short || bidderInTopTwoRow
      || phase === 'kitty' && row && hasContractCoin && field.clientHeight - bottom - reserve < 235
      || isPlaying && row && hasContractCoin && field.clientHeight - bottom < 220;
    const flyout = hasContractCoin && !tight && Boolean(bidder);
    table.dataset.medallionDock = (hasContractCoin && tight) ? 'tight' : (hasContractCoin ? 'chair' : '');
    const captionSpace = phase === 'auction' ? (stacked ? 30 : 39) : flyout && row ? (stacked ? 42 : 46) : 0;
    const centerTop = rails ? (live ? 6 : 55) : bottom + captionSpace + 3;
    const tray = phase === 'kitty' ? Math.max(low, myself.offsetHeight + 14) + reserve : low;
    const vars = {cam:cameraW, film:cameraH, name:Math.max(16,Math.min(21,cameraW*.16)), 'back-gap':backGap, back:backW,
      'below-h':Math.round(belowH), 'tuck-px':Math.round(backW * tuckMult),
      'tray-top':centerTop,'tray-bottom':tray};
    for (const [key,value] of Object.entries(vars)) table.style.setProperty('--'+key,value+'px');
    // Mount opponent hand fans inside the bottom dock on wide tiles (before .pc-chair-score!), or tucked behind video on narrow tiles.
    for (const chair of seats.querySelectorAll('.pc-chair:not(.pc-video-self)')) {
      const cap = chair.querySelector('.pc-caption');
      const fan = chair.querySelector('.pc-backs');
      if (!cap || !fan) continue;
      const scoreEl = cap.querySelector('.pc-chair-score');
      const nCards = Number(fan.dataset.cards || 0);
      const isOut = fan.classList.contains('is-out');
      cap.querySelector('.pc-dock-out')?.remove();
      if (useDock) {
        if (isOut) {
          fan.style.display = 'none';
          const outTag = element('span', 'pc-dock-out', 'Out');
          if (scoreEl) cap.insertBefore(outTag, scoreEl);
          else cap.append(outTag);
        } else if (nCards === 0) {
          fan.style.display = 'none';
        } else {
          fan.style.display = '';
          fan.classList.add('pc-dock-fan');
          const cardW = cameraW < 236 ? 19 : 21;
          const maxFanW = Math.max(44, cameraW - 176);
          const idealW = Math.round(cardW + Math.max(0, nCards - 1) * (nCards > 6 ? 10 : 12));
          const fanW = Math.min(maxFanW, Math.max(cardW + 4, idealW));
          fan.style.width = fanW + 'px';
          fan.style.setProperty('--dock-card-w', cardW + 'px');
          const kids = [...fan.querySelectorAll(':scope > .back')];
          kids.forEach((svg, idx) => {
            const span = Math.max(0, fanW - cardW - 4);
            const x = kids.length === 1 ? fanW / 2 : (cardW / 2 + 2 + (idx / (kids.length - 1)) * span);
            const off = idx - (kids.length - 1) / 2;
            svg.style.left = x + 'px';
            svg.style.rotate = `${off * Math.min(5, 18 / Math.max(kids.length, 1))}deg`;
          });
          if (fan.parentElement !== cap) {
            if (scoreEl) cap.insertBefore(fan, scoreEl);
            else cap.append(fan);
          }
        }
      } else {
        fan.style.display = '';
        if (fan.classList.contains('pc-dock-fan')) {
          fan.classList.remove('pc-dock-fan');
          fan.style.width = '';
          fan.style.removeProperty('--dock-card-w');
          const kids = [...fan.querySelectorAll(':scope > .back')];
          kids.forEach((svg, idx) => Object.assign(svg.style, backPose(idx, kids.length)));
        }
        if (fan.parentElement !== chair) {
          const bid = chair.querySelector('.pc-bid');
          if (bid) chair.insertBefore(fan, bid);
          else chair.append(fan);
        }
      }
    }
    table.classList.toggle('pc-row',row);
    table.classList.toggle('pc-narrow',cameraW < 102 && stacked);
    if (isManualExchange) {
      const needed = centerTop + Math.max(tray, myself.offsetHeight + 10) + (center.firstElementChild?.offsetHeight || 0) + 7;
      extra.style.setProperty('--controls', Math.ceil(needed)+'px');
      extra.style.setProperty('--fan-inset', (rails ? cameraW + 12 : 0)+'px');
      table.style.setProperty('--space', extra.offsetHeight+'px');
    }
    if (phase === 'kitty') {
      const kit = center.querySelector('.pc-kitty');
      if (kit) {
        const room = center.clientHeight;
        kit.classList.toggle('pc-side',room < 190);
        kit.classList.toggle('pc-slim',room < 132);
        kit.classList.toggle('pc-flat',room < 99);
        const allowance = room < 99 ? 12 : room < 132 ? 62 : room < 190 ? 85 : 118;
        kit.style.setProperty('--pack-size', Math.max(22,Math.min(50,(room-allowance)/1.4)) + 'px');
      }
    }
    const pack = center.querySelector('.pc-deck .back');
    if (pack) pack.style.maxWidth = Math.max(20, (center.clientHeight - 39)/1.4) + 'px';
    const medSlot = center.querySelector('.pc-medallion-slot');
    const offers = center.querySelector('.pc-offers');
    if (medSlot && medSlot.dataset.slot === 'bidding') {
      const room = center.clientHeight;
      const needCompact = offers ? room < 214 : room < 138;
      const needMedium = !needCompact && (offers ? room < 264 : room < 186);
      medSlot.classList.toggle('is-compact', needCompact);
      medSlot.classList.toggle('is-medium', needMedium);
    }
    if (offers) {
      const slots = offers.querySelectorAll('.bid-btn').length;
      const width = Math.min(548,Math.floor(center.getBoundingClientRect().width));
      const slotH = medSlot ? (medSlot.offsetHeight + (medSlot.classList.contains('is-compact') ? 6 : 10)) : 0;
      const room = Math.max(66, center.clientHeight - slotH);
      const rows = slots > Math.floor((width + 5) / 49) && room >= 139 ? 2 : 1;
      const columns = Math.max(1,Math.ceil(slots/rows));
      offers.style.setProperty('--number', Math.min(85,Math.floor((width+4)/columns)-4)+'px');
      offers.style.setProperty('--choice', Math.max(32, Math.min(56, Math.floor((room+2)/(rows+1))-4))+'px');
    }
    if (decision) {
      const slotReserve = medSlot ? (medSlot.offsetHeight + 10) : 0;
      fitDecision(decision, Math.max(120, field.getBoundingClientRect().height - centerTop - slotReserve - 1));
    }
    const area = field.clientHeight;
    [...seats.children].forEach((chair,i) => {
      const edge = i === 0 || i === count-1;
      const place = Number(chair.dataset.place);
      const left = place <= leftCount;
      const colCount = left ? leftCount : rightCount;
      const colIdx = left ? place - 1 : place - leftCount - 1;
      const gridCol = i % 3;
      const gridRow = Math.floor(i / 3);
      const rowCount = gridRow === 0 ? Math.min(3, count) : count - 3;
      const x = rails ? (left ? cameraW / 2 + (sixRails ? 10 : 4) : w - cameraW / 2 - (sixRails ? 10 : 4))
        : twoRowSeats ? (gridCol + .5 + (3 - rowCount) / 2) * w / 3
        : row ? (i + .5) * w / count : edge ? (i === 0 ? .125 : .875) * w : (.5 + (i - (count - 1) / 2) * .25) * w;
      chair.style.left = x + 'px';
      const railY = colCount >= 3
        ? railTop + colIdx * (railSpan / colCount)
        : (colCount === 2 ? (colIdx === 0 ? railTop : railTop + railSpan * .5) : railTop + railSpan * .25);
      const sideTop = Math.max(118, h * .19);
      chair.style.top = (rails ? railY : twoRowSeats ? head + gridRow * rowPitch : row || !edge ? head : sideTop) + 'px';
    });
    const top = rails ? centerTop : bottom + (row && flyout ? captionSpace : 0) + 5;
    const rail = rails ? cameraW + (sixRails ? 18 : 9) : 6;
    table.style.setProperty('--result-left',rail+'px');
    let base = low;
    const contractSize = hasContractCoin ? medallion.measureContractSize(Math.min(252, w - 16)) : null;
    const edge = rails ? cameraW + (sixRails ? 18 : 9) : Math.min(32, Math.max(9, w * .024));
    const tightLeft = hasContractCoin && tight && contractSize ? rail + contractSize.width + 8 : rail;
    if (ownSeat) {
      const room = area - top - caption - 6;
      const side = !row && !rails;
      ownSeat.classList.toggle('pc-small-home', stacked && w < 560 && h < 660);
      const compact = (stacked || room < size * 1.28 + backW * 1.55 + 62 || rails) && w - (rails ? cameraW * 2 : 0) >= 560;
      ownSeat.classList.toggle('pc-inline-home', compact || side && w > 1020);
      ownSeat.style.right = edge+'px';
      const right = edge + ownSeat.offsetWidth + 8;
      table.style.setProperty('--turn-center',(tightLeft + (w - right - tightLeft) / 2) + 'px');
      table.style.setProperty('--result-right', (w / 2 - right < 166 ? right : rail) + 'px');
      if (!side) base = Math.max(base, ownSeat.offsetHeight + 5);
    } else {
      table.style.setProperty('--turn-center', (tightLeft + (w - edge - tightLeft) / 2) + 'px');
    }
    const available = Math.max(64, area-top-base);
    const trickW = Math.max(36, Math.floor(Math.min(maxTrick, (available-caption-6)/1.46)));
    const geometry = {
      'trick-w':trickW, 'trick-lane':lane, 'trick-y':top + Math.max(trickW*.7+4, (available-caption)/2),
      'trick-top':top+6, 'trick-bottom':top+available-caption-5,
      'trick-mini': Math.min(trickW * .62, w < 740 ? 47 : 63),
    };
    history.trick = fixed || {key:layoutKey, geometry, tight};
    for (const [key,value] of Object.entries(history.trick.geometry)) table.style.setProperty('--'+key,value+'px');
    if (resting) {
      const other = opponents.findIndex(o => o.id === dealer) + 1;
      const chair = seats.querySelector('[data-place="' + other + '"]');
      const leftSide = chair && parseFloat(chair.style.left) <= w/2;
      const edge = row || rails ? rail + 14 : 18;
      const x = leftSide ? edge : w - edge - resting.offsetWidth;
      const dealerHere = dealer === me;
      const together = !s.current_trick?.length && s.last_trick && s.last_trick.winner !== me &&
        (opponents.findIndex(o => o.id === s.last_trick.winner) < leftCount) === !!leftSide;
      const high = row || rails ? top + 4 : Math.max(top, Math.max(118,h*.19) + cameraH + belowH) + 8;
      const lowPos = area - base - resting.offsetHeight - 8;
      resting.style.left = x + 'px';
      resting.style.top = (dealerHere || together ? Math.max(high, lowPos) : high) + 'px';
      if (entered && motion) resting.classList.add('is-placed');
    }
    if (hand) {
      hand.style.height = height+'px';
      const handWidth = rails ? w - 2 * cameraW - (sixRails ? 32 : 16) : w;
      hand.querySelectorAll('.pc-held').forEach((btn,i) => {
        const topRow = i < first, total = topRow ? first : currentOrdered.length-first;
        const inset = stacked ? Math.max(3, Math.min(10,(handWidth - size - (total-1)*44)/2)) : 10;
        const step = Math.min(size*1.16,(handWidth - 2*inset - size)/Math.max(total-1,1));
        const offset = i - (topRow ? 0 : first);
        const index = ctx.prefs?.handedness === 'left' ? total - 1 - offset : offset;
        const exposed = Math.min(size, index === total - 1 ? size : step);
        btn.classList.toggle('pc-upper',topRow);
        btn.style.setProperty('--depth', String((topRow ? 0 : first) + index));
        btn.classList.toggle('pc-tight-tab', exposed < 70);
        btn.style.setProperty('--exposed', exposed + 'px');
        const rise = btn.classList.contains('pc-arrived') ? lift : 0;
        btn.style.height = (rise + (topRow ? upperHeight : lowerHeight))+'px';
        btn.style.left = (w-size)/2 + (index - (total-1)/2)*step + 'px';
        btn.style.bottom = topRow ? lowerHeight+'px' : '0';
      });
      if ((!s.trump || opening(view)) && (!entered || !batch || batch.done)) {
        for (const btn of hand.querySelectorAll('.pc-held')) {
          history.poses.set(Number(btn.dataset.card), btn.getBoundingClientRect());
        }
      }
    }

    // Position the persistent Parlor Medallion across every stage!
    const tr = table.getBoundingClientRect();
    if (!medallion.isDealing && tr.width > 0) {
      if (medSlot && medSlot.offsetWidth > 0 && (!scoring || !isHolding)) {
        const sr = medSlot.getBoundingClientRect();
        const isCompactSlot = medSlot.classList.contains('is-compact') || medSlot.dataset.slot === 'choosing-me';
        const radius = medSlot.dataset.slot === 'scoring' || isCompactSlot
          ? '999px'
          : `${Math.min(48, Math.round(sr.height / 2))}px`;
        medallion.placeRect({
          left: sr.left - tr.left,
          top: sr.top - tr.top,
          width: sr.width,
          height: sr.height,
          radius,
        }, { pose: medSlot.dataset.slot === 'scoring' ? 'scoring' : medallion.pose, compact: isCompactSlot });
      } else if (hasContractCoin && contractSize) {
        const mh = contractSize.height;
        const mw = contractSize.width;
        if (!tight && bidder) {
          const frameEl = bidder.querySelector('.fch-seat-video-frame') || bidder;
          const fr = frameEl.getBoundingClientRect();
          const hasHangingBacks = !useDock && !bidder.classList.contains('pc-video-self')
            && Boolean(bidder.querySelector('.pc-backs:not(.pc-dock-fan)'));
          const clearBelow = hasHangingBacks ? (belowH + 4) : 5;
          const rawLeft = (fr.left - tr.left) + (fr.width - mw) / 2;
          const clampedLeft = Math.max(6, Math.min(w - mw - 6, rawLeft));
          const dockTop = Math.min(field.clientHeight - mh - 4, (fr.bottom - tr.top) + clearBelow);
          medallion.placeRect({
            left: clampedLeft,
            top: dockTop,
            width: mw,
            height: mh,
            radius: '999px',
          }, { pose: 'playing' });
        } else {
          // Tight / mobile 2-row / short landscape: dock cleanly at bottom-left of .pc-field (never overlapping videos or trick!)
          const fieldR = field.getBoundingClientRect();
          const dockLeft = Math.max(6, rail + 2);
          const dockTop = Math.max(bottom + 4, (fieldR.bottom - tr.top) - mh - 2);
          medallion.placeRect({
            left: Math.min(w - mw - 6, dockLeft),
            top: dockTop,
            width: mw,
            height: mh,
            radius: '999px',
          }, { pose: 'playing' });
        }
      }
    }

    if (entered && (phase === 'kitty' || phase === 'play')) {
      const deck = field.querySelector('.pc-stock');
      if (deck && deck.style.visibility !== 'hidden') {
        const kitPanel = center.querySelector('.pc-kitty');
        const holder = s.kitty?.holder || batch?.pass?.to || batch?.changes?.find(c => c.seat !== me && c.turned)?.seat;
        history.stock = placeKitty(field, deck, kitPanel, holder, s, me);
      }
    }
    if (!entered && w && h) {
      entered = true;
      if (motion) dealCleanUp = dealAndBid(table,view,me,history,hand,seats,center,myself,medallion,layout);
      if (!medallion.isDealing) medallion.runPendingGlide();
      if (opening(view) && !hasTrickPlays && s.rules?.points_mode !== 'three') {
        cleanUp = kittyTable(root,field,hand,view,history,ctx,me,motion,waitingForCards);
      } else if (phase === 'play' && s.current_trick?.length === 1 && motion && history.lastWaste?.rect?.width) {
        const ghost = history.lastWaste;
        history.lastWaste = null;
        const fieldBox = field.getBoundingClientRect();
        const fading = element('span', 'pc-waste pc-waste-fade');
        fading.setAttribute('aria-hidden', 'true');
        fading.append(pitchFace(ghost.card, ghost.equal));
        if (ghost.label) fading.dataset.label = ghost.label;
        Object.assign(fading.style, {
          position: 'absolute',
          left: (ghost.rect.left - fieldBox.left) + 'px',
          top: (ghost.rect.top - fieldBox.top) + 'px',
          width: ghost.rect.width + 'px',
          height: ghost.rect.height + 'px',
          pointerEvents: 'none',
          zIndex: '1',
        });
        field.append(fading);
        const fx = fading.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 360, easing: 'ease-out', fill: 'forwards' });
        fx.onfinish = () => fading.remove();
      }
    }
    if (phase === 'kitty') {
      history.pocket = {
        waste:field.querySelector('.pc-waste')?.getBoundingClientRect(),
        slip:medallion.el.getBoundingClientRect(),
      };
    }
  }
  table._relayout = layout;
  table._reorderHand = (nextOrdered, nextTrump) => {
    if (!reorder || !hand?.isConnected) return false;
    const before = new Map();
    if (motion) {
      for (const btn of hand.querySelectorAll('.pc-held')) {
        before.set(btn.dataset.card, btn.getBoundingClientRect());
      }
    }
    currentOrdered = nextOrdered;
    reorder(nextOrdered, nextTrump);
    layout();
    if (before.size) {
      for (const btn of hand.querySelectorAll('.pc-held')) {
        const from = before.get(btn.dataset.card);
        if (!from) continue;
        const to = btn.getBoundingClientRect();
        const dx = from.left - to.left;
        const dy = from.top - to.top;
        if (Math.hypot(dx, dy) > 1) {
          btn.animate(
            [{ transform: `translate(${dx}px, ${dy}px)` }, { transform: 'translate(0px, 0px)' }],
            { duration: 240, easing: 'cubic-bezier(.22,.64,.27,1)' },
          );
        }
      }
    }
    return true;
  };
  // Position synchronously across all phases so the first paint is settled.
  layout();
  const observer = new ResizeObserver(layout);
  observer.observe(table);
  if (extra) observer.observe(extra);
  return () => { dealCleanUp?.(); cleanUp?.(); observer.disconnect(); score.remove(); };
}
