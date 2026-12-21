import { cardParts, cleanSeatLabel, pitchCardRole, renderSeatPod, seatsClockwiseFrom } from './common.js';
import { back, deckDefs, face, pip } from './pitch-deck.js';

export const pitchPace = {
  land: 1500, read: 2850, sweep: 700, linger: 6000,
  get nextLead() { return this.land + this.read + this.sweep + this.linger; },
};

function element(tag, cls, text) {
  const node = document.createElement(tag);
  node.className = cls;
  if (text != null) node.textContent = text;
  return node;
}

export function pitchFace(card, equal, role) {
  const p = cardParts(card);
  const paper = element('span', 'pc-paper');
  paper.innerHTML = face({ face: p.isJoker
    ? { joker: equal || p.isHighJoker ? 'high' : 'low' }
    : { suit: p.suitKey, rank: p.rankKey } });
  if (role?.kind === 'off_jack' || role?.kind === 'off_three') {
    const suit = element('span', 'pc-off');
    suit.innerHTML = pip(role.effectiveTrump);
    paper.append(suit);
  }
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
  const buttons = [];
  const live = element('span', 'pc-announce');
  live.setAttribute('role', 'status');
  hand.append(live);
  let sent = false;
  function select(id) {
    selection.id = id;
    for (const { button, card, label } of buttons) {
      const picked = card.id === id;
      button.classList.toggle('chosen', picked);
      button.setAttribute('aria-label', (button.disabled ? '' : picked ? 'Play ' : 'Select ') + label);
      if (picked) live.textContent = label + ' selected. Activate again to play.';
    }
    if (id == null) live.textContent = 'Selection cleared';
  }
  function play(id) {
    if (sent || !legal.has(id) || !hand.isConnected || root.querySelector('.pc-holding')) return;
    sent = true;
    select(null);
    // A rejected live submission leaves this view mounted. Accept a fresh choice.
    setTimeout(() => { sent = false; }, 1500);
    ctx.sendAction({action:'play_card', card_id:id});
  }
  hand.onkeydown = e => {
    if (e.key === 'Escape' && selection.id != null) {
      e.stopPropagation();
      select(null);
    }
  };
  for (const { card } of ordered) {
    const p = cardParts(card);
    const role = pitchCardRole(card, trump, s.rules?.points_mode);
    const label = p.isJoker ? (equal ? 'Joker' : p.label + ' joker') : p.rankKey + ' of ' + p.suitKey;
    const button = element('button', 'pc-held');
    button.type = 'button';
    button.disabled = !legal.has(card.id);
    button.dataset.card = card.id;
    const tab = element('span', 'pc-play', 'Play ' + (p.isJoker ? (equal ? 'Joker' : p.label + ' ★') : p.label));
    if (!p.isJoker) tab.insertAdjacentHTML('beforeend', pip(p.suitKey));
    button.append(tab, pitchFace(card, equal, role));
    buttons.push({button, card, label});
    hand.append(button);
    if (button.disabled) {
      if (legal.size) button.classList.add('unavailable');
      continue;
    }
    let drag, moved;
    function move(e) {
      if (drag?.id !== e.pointerId) return;
      const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
      if (Math.hypot(dx,dy) > 10) moved = true;
      drag.ready = dy < -44 && -dy > Math.abs(dx);
      button.classList.toggle('ready', drag.ready);
      button.classList.toggle('pulling', moved && dy < 0);
      if (moved) button.style.translate = `0 ${Math.min(0,dy)}px`;
    }
    function release() {
      drag = null;
      button.classList.remove('ready','pulling');
      button.style.translate = '';
    }
    button.onpointerdown = e => {
      if (!e.isPrimary || e.button !== 0) return;
      drag = {id:e.pointerId, x:e.clientX, y:e.clientY};
      moved = false;
      button.setPointerCapture(e.pointerId);
    };
    button.onpointermove = move;
    button.onpointercancel = button.onlostpointercapture = release;
    button.onpointerup = e => {
      if (drag?.id !== e.pointerId) return;
      move(e);
      const commit = drag.ready;
      release();
      if (commit) play(card.id);
    };
    button.onclick = e => {
      if (sent || !hand.isConnected || (moved && e.detail) || root.querySelector('.pc-holding')) return;
      if (selection.id === card.id) play(card.id);
      else select(card.id);
    };
  }
  select(selection.id);
  if (selection.id == null) live.textContent = '';
  return { hand, clear: () => { if (selection.id != null) select(null); } };
}

function bidSlip(s, ctx, me) {
  const a = s.auction;
  const slip = element('div', 'pc-slip');
  function cell(title, value, cls = '') {
    const field = element('span', cls, title);
    field.append(element('b', '', value));
    slip.append(field);
    return field.lastChild;
  }
  cell('Bid', a.high_bid_moon ? 'Moon' : a.high_bid);
  if (s.trump) {
    const suit = cell('Trump');
    suit.innerHTML = pip(s.trump);
    suit.setAttribute('aria-label', s.trump);
  }
  if (s.going_alone) cell('Play', 'Alone');
  else if (s.partner_revealed && s.partner_seat) cell('With', cleanSeatLabel(ctx.seats, s.partner_seat, me));
  else if (s.partner_revealed && s.bidding_team?.length > 2) {
    const others = s.bidding_team.filter(id => id !== a.high_bidder).map(id => cleanSeatLabel(ctx.seats, id, me));
    if (others.length) cell('With', others.join(' · '));
  }
  else if (s.called_partner_label) cell('Call', s.called_partner_label, /[♥♦]/.test(s.called_partner_label) ? 'red' : '');
  return slip;
}

function fitDecision(well, available) {
  const choices = well.querySelector('.pc-options, .pc-suits');
  const gap = parseFloat(getComputedStyle(choices).rowGap);
  const width = well.clientWidth;
  const slots = choices.children.length + 1; // Alone occupies two card widths.
  const canFit = min => Math.max(1, Math.floor((width + gap) / (min + gap)));
  const call = choices.classList.contains('pc-options');
  const minimumRows = slots > 8 ? 2 : 1;
  const tightRows = call ? Math.max(minimumRows, Math.ceil(slots / canFit(37))) : 1;
  const inline = available < (tightRows + 2) * (44 + gap) - gap;
  well.classList.toggle('pc-inline', inline);
  const header = well.querySelector('.pc-decision-head').offsetHeight;
  const action = well.querySelector('.pc-commit').offsetHeight;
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
    for (let row = 0; row < rows; row++) {
      const count = Math.floor(slots / rows) + (row < slots % rows ? 1 : 0);
      let start = columns - count + 1;
      for (let i = 0; i < count;) {
        const button = choices.children[index++];
        const span = button.value === 'alone' ? 2 : 1;
        button.style.gridColumn = start + ' / span ' + 2 * span;
        start += 2 * span;
        i += span;
      }
    }
  }
}

export function mountPitch(root, view, ctx, { center, ordered, legal, trump, bids, partnerStep, extra, openScore }) {
  const { state:s, phase, active_seats:active = [] } = view;
  const me = view.seat || ctx.mySeatId;
  const { opponents } = seatsClockwiseFrom(ctx.seats, s.seats, me);
  const online = new Set(ctx.onlineSeatIds || []);
  const a = s.auction || {};
  const scoring = phase === 'hand_summary' || phase === 'game_over';
  const table = element('div', 'pitch-surface');
  table.dataset.phase = scoring ? 'score' : phase;
  table.dataset.count = opponents.length + 1;
  table.innerHTML = deckDefs;
  const field = element('div', 'pc-field');
  const myself = element('div', 'pc-self');
  const seats = element('div', 'pc-seats');
  const score = element('button', 'pc-scores', 'Scores');
  score.insertAdjacentHTML('afterbegin', '<svg aria-hidden="true" width="17" height="18" viewBox="0 0 18 19" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><rect x="2.5" y="2" width="13" height="15" rx="2"/><path d="M6 1v3m6-3v3M6 8h6m-6 4h6"/></svg>');
  score.type = 'button';
  score.onclick = openScore;
  score.setAttribute('aria-haspopup', 'dialog');
  const turn = { auction:'bid', cut:'cut', play:'play', exchange:'discard', kitty:'kitty',
    choose_trump:'trump', choose_trump_and_partner:partnerStep ? 'call' : 'trump' }[phase] || 'turn';
  const acting = active.includes(me) ? me : active[0];
  function details(id, chair, camera, name) {
    if (!scoring && acting === id) {
      const who = id === me ? 'Your' : name + (name.endsWith('s') ? '’' : '’s');
      const beacon = element('span', 'pc-turn');
      beacon.append(element('span', 'pc-actor', who), ' ', element('span', 'pc-verb', turn));
      beacon.setAttribute('role', 'status');
      camera.append(beacon);
    }
    if (phase === 'auction' && bids.has(id)) {
      const bid = bids.get(id);
      chair.append(element('span', 'pc-bid' + (a.high_bidder === id ? ' leading' : ''), bid.text));
    } else if (!scoring && a.high_bidder === id && phase !== 'cut') {
      chair.append(bidSlip(s, ctx, me));
    }
  }
  if (a.high_bidder && !['cut','auction'].includes(phase)) {
    table.dataset.bidder = String(opponents.findIndex(seat => seat.id === a.high_bidder) + 1);
  }
  opponents.forEach((seat, i) => {
    const chair = element('div','pc-chair');
    chair.dataset.place = i + 1;
    const name = cleanSeatLabel(ctx.seats, seat.id, me);
    const pod = renderSeatPod(seat, {isOnline: online.has(seat.id), mediaState:ctx.video?.getSeatMediaState?.(seat.id)});
    const frame = pod.querySelector('.fch-seat-video-frame');
    pod.replaceChildren(frame);
    frame.querySelector('.fch-seat-monogram')?.remove();
    const caption = element('div','pc-caption');
    caption.append(element('b','pc-name',name));
    chair.append(pod,caption);
    const n = phase === 'cut' ? 0 : s.hand_counts?.[seat.id] ?? 0;
    const cards = element('div', 'pc-backs');
    cards.setAttribute('role','img');
    cards.setAttribute('aria-label', `${name} has ${n} ${n === 1 ? 'card' : 'cards'} left`);
    cards.innerHTML = back.repeat(n);
    [...cards.children].forEach((node,j) => {
      const offset = j - (n-1)/2;
      node.style.left = `${50 + offset * Math.min(18, 66/Math.max(n-1,1))}%`;
      node.style.rotate = `${offset * Math.min(8, 32/n)}deg`;
    });
    chair.append(cards);
    details(seat.id, chair, caption, name);
    if (chair.querySelector('.pc-slip')) chair.classList.add('pc-bidder');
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
  const live = Boolean(ctx.video);
  if (live) {
    const local = element('div','pc-chair pc-video-self');
    const self = renderSeatPod({id:me,name:'You'}, {isSelf:true, mediaState:ctx.video.getSeatMediaState?.(me)});
    self.replaceChildren(self.querySelector('.fch-seat-video-frame'));
    self.querySelector('.fch-seat-monogram')?.remove();
    local.append(self,element('div','pc-caption','You'));
    seats.insertBefore(local,seats.children[Math.ceil(opponents.length/2)] || null);
    table.classList.add('pc-live');
  }
  center.className = 'pc-center';
  field.append(seats, center, myself);
  table.append(field);
  if (!scoring) {
    const bar = live && root.closest('.app-shell')?.querySelector('.topbar-left');
    (bar || table).append(score);
  }
  const {hand, clear} = heldCards(root,view,ctx,ordered,legal,trump);
  if (!scoring) {
    if (extra?.classList.contains('pitch-two-tier')) table.append(extra);
    else table.append(hand);
    if (extra?.classList.contains('pitch-preview-bar')) table.append(extra);
    table.onclick = e => { if (!e.target.closest('button, .pc-chair')) clear(); };
  }
  root.append(table);
  const bidder = seats.querySelector('.pc-bidder');
  const slip = bidder?.querySelector('.pc-slip');
  const observer = new ResizeObserver(() => {
    if (!table.isConnected) return;
    const w = table.clientWidth, h = table.clientHeight;
    const short = h < 490 && w > h;
    const stacked = !short && (w < 740 || w < 965 && h > w * 1.24);
    const columns = stacked ? 3 : 6;
    const fit = (w - (stacked ? 20 : 28) - (columns-1)*8)/columns;
    const size = Math.floor(Math.min(fit, stacked ? Math.min(w < 620 ? 116 : 150, h * (h < 710 ? .14 : .165))
      : short ? Math.min(108, h * .25, w * .1) : Math.min(150, Math.max(h*.17,w*.13), h*.19)));
    const label = Math.max(44, Math.round(size * .35));
    const first = stacked && ordered.length > 6 ? Math.floor(ordered.length / 2) : 0;
    table.classList.toggle('pc-short',short);
    table.classList.toggle('pc-stacked',stacked);
    table.style.setProperty('--width', size+'px');
    table.style.setProperty('--label', label+'px');
    // Base camera geometry on the viewport, independent of the phase, hand
    // count, media tracks and whose name occupies the caption.
    const row = !short && (stacked || live || opponents.length > 4);
    const threeDeep = short && opponents.length > 4;
    table.classList.toggle('pc-rails',short);
    const count = seats.childElementCount;
    const cameraW = Math.floor(short ? Math.min(w * .17,h * .35) : row ? Math.min((w - (count + 1)*4)/count, h*.31, 340)
      : Math.min(w*.222,h*.308,352));
    const head = row && !live ? 52 : 6;
    const cap = threeDeep ? 18 : stacked && cameraW < 102 ? 34 : stacked || short ? 25 : Math.min(36, Math.max(28,cameraW*.14));
    const backW = Math.min(cameraW*.235, h*(stacked ? .026 : threeDeep ? .034 : short ? .043 : .044),46);
    const railFilm = Math.max(28, (threeDeep ? h/3 - 5 : h/2 - 40) - cap - backW*1.55);
    const cameraH = Math.round(stacked ? Math.min(cameraW*1.6,h*(live ? .195 : .18))
      : short ? Math.min(cameraW*.64,h*.21,railFilm) : Math.min(cameraW*.78,h*.235));
    const bottom = head + cameraH + cap + backW*1.55;
    const low = decision ? 0 : short ? 36 : stacked ? 43 : phase === 'auction' ? 41 : 54;
    const lane = w * (row ? .95 : short ? .59 : .51);
    const caption = w < 740 || short ? 36 : 28;
    const maxTrick = Math.min(lane * .35,160);
    const headroom = phase === 'play' ? label + (stacked ? 13 : 6) : extra ? 48 : 8;
    const fullHeight = bottom + low + caption + headroom + size * (1.4 + 1.46) + 14 + Math.min(26,h*.03);
    const crop = stacked || short || phase === 'play' && h < 950 && h < fullHeight;
    table.classList.toggle('pc-cropped',crop);
    // Only the part inside the hand is a target. The entire paper emerges as
    // the player pulls a card onto the felt.
    const lowerHeight = crop ? Math.round(size * .96) : size * 1.4;
    const upperHeight = first ? Math.round(size * .74) : 0;
    const height = lowerHeight + upperHeight;
    const space = phase === 'cut' ? 0 : extra?.classList.contains('pitch-two-tier') ? extra.offsetHeight :
      height + headroom;
    table.style.setProperty('--space', (scoring ? 0 : space)+'px');
    const tight = threeDeep || phase === 'play' && row && slip &&
      field.clientHeight - bottom < maxTrick * 1.46 + caption + low + 52;
    if (slip) {
      const host = tight ? myself : bidder;
      if (host !== slip.parentElement) {
        host.append(slip);
        slip.firstChild.firstChild.nodeValue = tight ? bidder.querySelector('.pc-name').textContent + '’s bid' : 'Bid';
      }
    }
    const flyout = slip && !tight;
    const captionSpace = (phase === 'auction' ? 25 : flyout && row ? (stacked ? 40 : 48) : 0);
    const centerTop = short ? (live ? 3 : 55) : bottom + captionSpace + 3;
    const vars = {cam:cameraW, film:cameraH, name:Math.min(21,cameraW*.16), cap, back:backW,
      'tray-top':centerTop,'tray-bottom':low};
    for (const [key,value] of Object.entries(vars)) table.style.setProperty('--'+key,value+'px');
    table.classList.toggle('pc-row',row);
    table.classList.toggle('pc-narrow',cameraW < 102 && stacked);
    if (decision) fitDecision(decision, field.getBoundingClientRect().height - centerTop - 1);
    const area = field.clientHeight;
    [...seats.children].forEach((chair,i) => {
      const edge = i === 0 || i === count-1;
      const place = Number(chair.dataset.place);
      const side = place === 1 || place === opponents.length;
      const left = place <= opponents.length/2;
      const x = short ? (left ? cameraW/2+4 : w-cameraW/2-4)
        : row ? (i+.5)*w/count : edge ? (i === 0 ? .125 : .875)*w : (.5+(i-(count-1)/2)*.25)*w;
      chair.style.left = x+'px';
      const railY = threeDeep && !left ? 2 + (place - 3)*h/3 : side ? h*.5 : 3;
      chair.style.top = (short ? railY : row || !edge ? head : Math.max(118,h*.19))+'px';
      const slip = chair.querySelector('.pc-slip');
      if (slip) {
        const width = slip.offsetWidth;
        const origin = short || row || edge ? x : i < count/2 ? x-(cameraW+width)/2-7 : x+(cameraW+width)/2+7;
        slip.style.left = Math.max(4,Math.min(w-width-4,origin-width/2)) - x + cameraW/2+'px';
        slip.style.top = (short || row ? bottom-head : edge ? -slip.offsetHeight-5 : 49)+'px';
      }
    });
    const top = short ? centerTop : bottom + (row && flyout ? captionSpace : 0) + 5;
    const available = Math.max(64, area-top-low);
    const trickW = Math.floor(Math.min(maxTrick, (available-caption-6)/1.46));
    const geometry = {
      'trick-w':trickW, 'trick-lane':lane, 'trick-y':top + (available-caption)/2,
      'trick-top':top+6, 'trick-bottom':top+available-caption-5,
      'trick-mini': Math.min(trickW * .62, w < 740 ? 47 : 63),
    };
    for (const [key,value] of Object.entries(geometry)) table.style.setProperty('--'+key,value+'px');
    hand.style.height = height+'px';
    const handWidth = short ? w - 2*cameraW - 16 : w;
    hand.querySelectorAll('.pc-held').forEach((btn,i) => {
      const top = i < first, total = top ? first : ordered.length-first;
      const inset = stacked ? Math.max(3, Math.min(10,(handWidth - size - (total-1)*44)/2)) : 10;
      const step = Math.min(size*1.16,(handWidth - 2*inset - size)/Math.max(total-1,1));
      const offset = i - (top ? 0 : first);
      const index = ctx.prefs?.handedness === 'left' ? total - 1 - offset : offset;
      btn.classList.toggle('pc-upper',top);
      btn.classList.toggle('splayed',offset < total-1 && step < size - 4);
      btn.style.setProperty('--exposed', Math.min(size,offset === total-1 ? size : step) + 'px');
      btn.style.height = (top ? upperHeight : lowerHeight)+'px';
      btn.style.left = (w-size)/2 + (index - (total-1)/2)*step + 'px';
      btn.style.bottom = top ? lowerHeight+'px' : '0';
    });
  });
  observer.observe(table);
  if (extra) observer.observe(extra);
  return () => { observer.disconnect(); score.remove(); };
}
