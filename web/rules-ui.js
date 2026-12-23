import { shortPrint } from './games/prints.js';
import { face, pitchFan, nertsBack } from './games/pitch-deck.js';
import { sameColorSuit, SUIT_NAMES, SUIT_SYMBOLS, SUIT_TEXT_SYMBOLS } from './games/common.js';
import { choice, element, focusIfKeyboard, sheet, toggle } from './settings.js';

const pitchModes = {
  thirteen: {
    total: '13', target: 52, title: 'Both threes count for 3.', math: [7, 3, 3], bid: 8,
    minBids: [5, 6, 7], minDefault: { '3v3': 6, '2v2v2': 5 },
  },
  ten: {
    total: '10', target: 52, title: 'Only the trump three counts.', math: [7, 3], bid: 6,
    minBids: [4, 5, 6], minDefault: { '3v3': 5, '2v2v2': 4 },
  },
  three: {
    total: '4', target: 11, title: 'Four ways to score 1.', math: [1, 1, 1, 1], bid: 2,
    minBids: [2, 3], minDefault: { '3v3': 2, '2v2v2': 2 },
  },
};

function pitchSixDefaultMinBid(mode, teams) {
  return pitchModes[mode].minDefault[teams === '2v2v2' ? '2v2v2' : '3v3'];
}

function applyPitchMode(rules, mode, seatCount) {
  const classic = mode === 'three';
  const six = seatCount === 6;
  const teams = rules.six_player_teams === '2v2v2' ? '2v2v2' : '3v3';
  const deal = classic ? 6 : (six && rules.deal_cards === 8 ? 8 : 9);
  const minOptions = pitchModes[mode].minBids;
  const minBid = six
    ? (minOptions.includes(rules.min_bid) ? rules.min_bid : pitchSixDefaultMinBid(mode, teams))
    : (classic ? 2 : 5);
  Object.assign(rules, {
    points_mode: mode, award_game_point: classic, trump_only: !classic,
    six_player_teams: teams, deal_cards: deal, keep_cards: 6,
    min_bid: minBid, max_bid: Number(pitchModes[mode].total),
    allow_moon: !classic, allow_call_joker: false, enable_cut_ritual: false,
  });
}

const defaults = {
  pitch: {
    points_mode: 'thirteen', target_score: 52, call_partner: true, trump_only: true,
    six_player_teams: '3v3', deal_cards: 9, keep_cards: 6, min_bid: 5, stick_dealer: false,
    first_joker_high: true, allow_call_joker: false, low_to_captor: false,
    must_bid_to_win: true, auto_discard: true, enable_cut_ritual: false,
  },
  tiles: { auto_challenge_all_words: true, free_challenges: true, extra_high_value_tiles: 0, manual_count_aloud: false },
  cribbage: { target_score: 121, scoring_mode: 'verified_auto', enable_skunk_tracking: true },
  bridge: { scoring_mode: 'chicago', allow_undo_agreement: false },
  rolling_green: { deck_count: 4, include_jokers: true, draw_on_knock: false },
  nerts: { nerts_pile_size: 13, target_score: 100, flip_count: 3 },
};

export function resolveGameRules(kind, saved, seatCount) {
  const rules = { ...defaults[kind] };
  for (const [name, value] of Object.entries(saved || {})) {
    if (value != null) rules[name] = value;
  }
  if (kind === 'pitch') {
    if (seatCount != null) rules.call_partner = seatCount === 5;
    const mode = Object.hasOwn(pitchModes, rules.points_mode) ? rules.points_mode : 'thirteen';
    if (!Number.isInteger(saved?.target_score) || saved.target_score < 1 || saved.target_score > 999) {
      rules.target_score = pitchModes[mode].target;
    }
    rules.six_player_teams = rules.six_player_teams === '2v2v2' ? '2v2v2' : '3v3';
    if (seatCount === 6) {
      if (saved?.stick_dealer == null) rules.stick_dealer = true;
      if (saved?.min_bid == null) rules.min_bid = pitchSixDefaultMinBid(mode, rules.six_player_teams);
    } else if (seatCount != null) {
      delete rules.stick_dealer;
    }
    applyPitchMode(rules, mode, seatCount);
  } else if (kind === 'rolling_green') {
    delete rules.hand_size;
  }
  return rules;
}

export function pitchName(r) {
  return pitchModes[r.points_mode].total + '-point';
}

export function summarizeRules(kind, saved, seats) {
  const r = resolveGameRules(kind, saved, seats);
  const join = (...parts) => parts.filter(Boolean).join(' · ');
  switch (kind) {
    case 'pitch':
      return join(pitchName(r) + ' to ' + r.target_score,
        seats === 6 && (r.six_player_teams === '2v2v2' ? 'Three teams of 2' : 'Two teams of 3'),
        seats === 6 && r.points_mode !== 'three' && (r.deal_cards === 8 ? '8 each + 6 kitty' : '9 each, no kitty'),
        r.low_to_captor ? 'Trick winner takes low' : r.points_mode === 'three' ? 'Low takes itself' : 'Two takes itself',
        r.points_mode !== 'three' && (r.first_joker_high ? 'Equal jokers' : 'High & low jokers'),
        seats === 6 && ('Min bid ' + r.min_bid),
        seats === 6 && (r.stick_dealer ? 'Stick dealer' : 'All pass redeals'),
        r.must_bid_to_win ? 'Bid to win' : 'First to ' + r.target_score);
    case 'tiles': {
      const extra = ['q','z','x'].map(l => [l, r.extra_high_value_tiles + (r['extra_' + l] || 0)]);
      return join(r.auto_challenge_all_words ? 'Check every word' : (r.free_challenges ? 'Free challenges' : 'Miss a challenge, lose a turn'),
        extra.filter(([,n]) => n).map(([l,n]) => '+' + n + ' ' + l.toUpperCase()).join(', '),
        r.manual_count_aloud ? 'Count aloud' : 'Automatic scoring');
    }
    case 'cribbage':
      return join(r.target_score + ' holes', r.scoring_mode === 'count_aloud' ? 'Count aloud with Muggins' : 'Automatic count',
        r.enable_skunk_tracking && 'Skunks');
    case 'bridge':
      return join(r.scoring_mode === 'rubber' ? 'Rubber' : 'Chicago',
        r.deals_per_match && r.deals_per_match + ' deals', r.allow_undo_agreement ? 'Table-agreed takebacks' : 'No takebacks');
    case 'rolling_green':
      return join(
        r.deck_count + ' decks ' + (r.include_jokers ? 'with jokers' : 'without jokers'),
        '3s to Kings',
        r.draw_on_knock ? 'Knocker draws & discards' : 'Knocker is done',
      );
    case 'nerts':
      return join(r.nerts_pile_size + '-card pile', 'Flip ' + r.flip_count, 'Play to ' + r.target_score);
    default: return '';
  }
}

function vignette(label, height, art) {
  const figure = element('div', 'vignette');
  figure.setAttribute('role', 'img');
  figure.setAttribute('aria-label', label);
  figure.innerHTML = `<svg viewBox="0 0 340 ${height}" aria-hidden="true" fill="none" stroke-linejoin="round" stroke-linecap="round">${art}</svg>`;
  return figure;
}

function tile(ch, points, x, y, angle = 0) {
  return `<g transform="translate(${x} ${y}) rotate(${angle})">
    <rect x="-21" y="-19" rx="5" width="42" height="42" fill="#9e6336"/>
    <rect x="-21" y="-22" rx="5" width="42" height="42" fill="#f3d29d" stroke="#c58c54"/>
    <path fill="none" d="M-19 8v-24q0-4 4-4h30" stroke="#fff2cd" stroke-width="1.6"/>
    <text x="-14" y="6" fill="#342417" font-size="27" font-weight="600">${ch}</text>
    <text x="18" y="16" text-anchor="end" fill="#342417" font-size="13" font-weight="650">${points}</text>
  </g>`;
}

function bag(count) {
  return vignette(count ? count + ' extra sets of Q, Z and X joining the bag' : 'Q, Z and X resting outside the bag', 135, `
    <g class="raised-art">
      <path d="M228 53c-11-10-17-28-9-30q17 5 32 1t34 1q17-3 24 2l-15 28q53 74-31 71-88 7-35-73Z" fill="#35836e" stroke="#195442" stroke-width="1.4"/>
      <path d="M233 57q-24 55 9 66-44-7-9-66m49-1q3 47-13 68 59 1 13-68" fill="#1e6553"/>
      <path d="M220 25q39-15 87 2-45 13-87-2" fill="#103d32"/>
      <path d="M230 49q29 10 65 1m-61 5q30 9 61 0q26 0 25 24m-30-25q16 1 18 33" stroke="#e0c596" stroke-width="3"/>
      ${count > 1 ? `
        <g transform="translate(15 4) scale(.94)">
          ${tile('Q',10,40,50,-8)}${tile('Z',10,96,39,4)}${tile('X',8,151,30,11)}
          ${tile('Q',10,58,108,6)}${tile('Z',10,114,96,-6)}${tile('X',8,169,86,10)}
        </g>` : count ? `
        ${tile('Q',10,82,72,-12)}${tile('Z',10,140,52,6)}${tile('X',8,202,36,14)}` : `
        ${tile('Q',10,46,86,-6)}${tile('Z',10,100,84,5)}${tile('X',8,154,86,-4)}`}
    </g>`);
}

function tally() {
  return vignette('Z, I and P on a triple word score beside a shared paper sheet where 76 is crossed out and 118 is written beneath it.', 132, `
    <g class="raised-art">
      <rect x="53" y="15" width="48" height="70" rx="4" fill="#973944"/>
      <text x="77" y="32" text-anchor="middle" fill="white" font-size="14" font-weight="700">3W</text>
      ${tile('Z',10,29,60)}${tile('I',1,77,60)}${tile('P',3,125,60)}
      <g transform="translate(190 9) rotate(3 68 53)">
        <path d="M0 0h136v118H0z" fill="#fffcf5" stroke="#d6d0bf"/>
        <path d="M67 9q-2 41 0 97" stroke="#626961"/>
        <g font-family="Georgia,serif" font-style="italic" font-size="19" fill="#283d54" text-anchor="middle">
          <text x="33" y="28">You</text><text x="102" y="28">Jo</text>
          <text x="33" y="59">76</text><text x="102" y="59">89</text>
          <text x="33" y="94" font-size="24">118</text>
        </g>
        <path d="M15 63l37-21" stroke="#283d54" stroke-width="1.8"/>
      </g>
    </g>`);
}

function rgKnockExample(drawOnKnock) {
  const wrap = element('div', 'rg-knock-example');
  const cards = element('div', 'rg-knock-cards');
  cards.setAttribute('aria-hidden', 'true');
  const nine = element('span', 'rg-knock-card');
  nine.innerHTML = face({ face: { rank: 'nine', suit: 'hearts' } });
  cards.append(nine);
  if (drawOnKnock) {
    const four = element('span', 'rg-knock-card is-second');
    four.innerHTML = face({ face: { rank: 'four', suit: 'spades' } });
    cards.append(four);
  }
  const copy = element(
    'p',
    'rg-knock-copy',
    drawOnKnock
      ? 'May knocks, draws a four and discards it. You can take the four.'
      : 'May knocks and leaves the nine on top. You can take the nine.',
  );
  copy.setAttribute('aria-live', 'polite');
  wrap.append(cards, copy);
  return wrap;
}

function cribBoardExample(targetScore) {
  const full = Number(targetScore) > 61;
  const wrap = element('div', 'rule-preview-card');
  const art = element('div', 'rule-preview-board');
  art.setAttribute('aria-hidden', 'true');
  let topHoles = '';
  let botHoles = '';
  for (let i = 0; i < 15; i++) {
    const x = 22 + i * 16 + Math.floor(i / 5) * 8;
    topHoles += `<circle cx="${x}" cy="20" r="2.7" fill="#5e2e19"/><circle cx="${x}" cy="31" r="2.7" fill="#5e2e19"/>`;
    botHoles += `<circle cx="${x}" cy="49" r="2.7" fill="#5e2e19" opacity="${full ? '.88' : '.20'}"/><circle cx="${x}" cy="60" r="2.7" fill="#5e2e19" opacity="${full ? '.88' : '.20'}"/>`;
  }
  const skunkLine = full ? `<line x1="142" y1="42" x2="142" y2="67" stroke="#b53734" stroke-width="2.2" stroke-dasharray="3.5 2.5"/>` : '';
  const finishX = full ? 12 : 268;
  const finishY = full ? 40 : 25.5;
  const blueX = full ? 196 : 176;
  const blueY = full ? 49 : 20;
  const redX = full ? 104 : 118;
  const redY = full ? 60 : 31;
  art.innerHTML = `<svg viewBox="0 0 284 78" aria-hidden="true">
    <rect x="2" y="10" width="280" height="64" rx="11" fill="#8b4427"/>
    <rect x="2" y="6" width="280" height="64" rx="11" fill="#eebc76" stroke="#a66230" stroke-width="1.2"/>
    <line x1="14" y1="40" x2="270" y2="40" stroke="#9e5a2b" stroke-width="1" opacity=".55"/>
    ${topHoles}${botHoles}${skunkLine}
    <circle cx="${finishX}" cy="${finishY}" r="4.5" fill="#0a4141" stroke="#ffc95a" stroke-width="1.6"/>
    <g transform="translate(${blueX} ${blueY})"><rect x="-3.5" y="-19" width="7" height="20" rx="3" fill="#1d4d74"/><rect x="-1.8" y="-16" width="1.5" height="12" fill="#fff" opacity=".55"/></g>
    <g transform="translate(${redX} ${redY})"><rect x="-3.5" y="-19" width="7" height="20" rx="3" fill="#b53734"/><rect x="-1.8" y="-16" width="1.5" height="12" fill="#fff" opacity=".55"/></g>
  </svg>`;
  const copy = element(
    'p',
    'rule-preview-copy',
    full
      ? 'Full two-lap board (1–121) with the skunk line at 90.'
      : 'Half-board game (1–61). One lap around the street wins.',
  );
  wrap.append(art, copy);
  return wrap;
}

function cribScoringExample(countAloud) {
  const wrap = element('div', 'rule-preview-card');
  const row = element('div', 'rule-preview-row');
  const cards = element('div', 'rule-mini-hand');
  cards.setAttribute('aria-hidden', 'true');
  for (const [rank, suit] of [['five', 'hearts'], ['five', 'clubs'], ['ten', 'spades'], ['two', 'diamonds']]) {
    const slot = element('span', 'rule-mini-card');
    slot.innerHTML = face({ face: { rank, suit } });
    cards.append(slot);
  }
  const readout = element('div', 'rule-preview-readout');
  const badges = element('div', 'rule-preview-badges');
  if (countAloud) {
    badges.append(element('span', 'rule-chip', 'Say 4'), element('span', 'rule-chip is-alert', '+2 Muggins'));
    readout.append(badges, element('span', 'rule-preview-sub', '15 for 4 · pair for 2 (6 total)'));
  } else {
    badges.append(element('span', 'rule-chip is-accent', 'Table counts 6'));
    readout.append(badges, element('span', 'rule-preview-sub', '15 for 4 · pair for 2'));
  }
  row.append(cards, readout);
  const copy = element(
    'p',
    'rule-preview-copy',
    countAloud
      ? 'Muggins applies. Claim your total out loud — miss points and an opponent can peg them.'
      : 'Every fifteen, pair, run, flush, and nobs is tallied automatically at the show.',
  );
  wrap.append(row, copy);
  return wrap;
}

function bridgeScoringExample(rubber) {
  const wrap = element('div', 'rule-preview-card');
  const row = element('div', 'rule-preview-row');
  const pad = element('div', 'rule-bridge-pad' + (rubber ? ' is-rubber' : ''));
  pad.setAttribute('aria-hidden', 'true');
  if (rubber) {
    pad.innerHTML = `<div class="bp-cols bp-head"><span>We</span><span>They</span></div>
      <div class="bp-cols bp-above"><span>700</span><span>50</span></div>
      <div class="bp-line"></div>
      <div class="bp-cols bp-below"><span>120<hr>100</span><span>60</span></div>`;
  } else {
    pad.innerHTML = `<div class="bp-title">4-Deal Chicago</div>
      <div class="bp-row"><span>1 · None</span><b>+110</b></div>
      <div class="bp-row"><span>2 · N–S</span><b>+420</b></div>
      <div class="bp-row"><span>3 · E–W</span><b>−100</b></div>
      <div class="bp-row"><span>4 · All</span><b>+620</b></div>`;
  }
  const copy = element(
    'p',
    'rule-preview-copy',
    rubber
      ? 'First side to two 100-point games below the line wins the rubber (+500 or +700 bonus above).'
      : 'Four deals with rotating vulnerability (None, N–S, E–W, All). Highest total wins.',
  );
  row.append(pad, copy);
  wrap.append(row);
  return wrap;
}

function nertsPileExample(pileSize) {
  const wrap = element('div', 'rule-preview-card');
  const row = element('div', 'rule-preview-row');
  const stack = element('div', 'rule-nerts-stack');
  stack.setAttribute('aria-hidden', 'true');
  const backA = element('span', 'rule-mini-card is-back-a');
  backA.innerHTML = nertsBack(0);
  const backB = element('span', 'rule-mini-card is-back-b');
  backB.innerHTML = nertsBack(0);
  const faceCard = element('span', 'rule-mini-card is-top');
  faceCard.innerHTML = face({ face: { rank: 'seven', suit: 'hearts' } });
  const badge = element('span', 'rule-pile-badge', String(pileSize));
  stack.append(backA, backB, faceCard, badge);
  const copy = element('p', 'rule-preview-copy');
  const sync = (n) => {
    const count = Math.max(1, Number(n) || 13);
    badge.textContent = String(count);
    copy.textContent = `Clear all ${count} ${count === 1 ? 'card' : 'cards'} from your Nerts pile and call Nerts. Each card left costs −2.`;
  };
  sync(pileSize);
  wrap.updatePile = sync;
  row.append(stack, copy);
  wrap.append(row);
  return wrap;
}

function nertsFlipExample(flipCount) {
  const wrap = element('div', 'rule-preview-card');
  const row = element('div', 'rule-preview-row');
  const pair = element('div', 'rule-nerts-flip');
  pair.setAttribute('aria-hidden', 'true');
  const stock = element('span', 'rule-mini-card is-stock');
  stock.innerHTML = nertsBack(1);
  const fan = element('div', 'rule-nerts-waste');
  const sample = [
    ['four', 'clubs'],
    ['nine', 'diamonds'],
    ['queen', 'spades'],
  ];
  const copy = element('p', 'rule-preview-copy');
  const sync = (n) => {
    const count = Math.max(1, Math.min(3, Number(n) || 3));
    fan.replaceChildren();
    sample.slice(3 - count).forEach(([rank, suit], idx, list) => {
      const slot = element('span', 'rule-mini-card' + (idx === list.length - 1 ? ' is-playable' : ' is-under'));
      slot.innerHTML = face({ face: { rank, suit } });
      fan.append(slot);
    });
    copy.textContent = count === 1
      ? 'Turn 1 card at a time from your stock — every card shows on top.'
      : `Turn ${count} at a time from your stock — only the top card can play.`;
  };
  sync(flipCount);
  wrap.updateFlip = sync;
  pair.append(stock, fan);
  row.append(pair, copy);
  wrap.append(row);
  return wrap;
}

function stepper(key, title, value, min, max, change) {
  const row = element('div', 'sheet-row');
  const control = element('div', 'stepper');
  const input = element('input');
  input.type = 'number';
  input.inputMode = 'numeric';
  input.min = min;
  input.max = max;
  input.value = value;
  input.required = true;
  input.name = key;
  input.setAttribute('aria-label', title);
  const minus = element('button', '', '−');
  minus.type = 'button';
  const plus = element('button', '', '+');
  plus.type = 'button';
  function update() {
    minus.disabled = input.valueAsNumber <= min;
    plus.disabled = input.valueAsNumber >= max;
    if (input.validity.valid) change(key, input.valueAsNumber);
  }
  minus.setAttribute('aria-label', 'Decrease ' + title.toLowerCase());
  plus.setAttribute('aria-label', 'Increase ' + title.toLowerCase());
  minus.onclick = () => { input.stepDown(); update(); };
  plus.onclick = () => { input.stepUp(); update(); };
  input.oninput = update;
  minus.disabled = value <= min;
  plus.disabled = value >= max;
  control.append(minus, input, plus);
  row.append(element('span', '', title), control);
  return row;
}

function pitchSettings({ body, head, done, hasChanges, rules, readOnly, solo, seats, trump, onChange }) {
  const declared = typeof trump === 'string' && Object.hasOwn(SUIT_NAMES, trump);
  const suit = declared ? trump : 'hearts';
  const off = sameColorSuit(suit);
  const symbol = SUIT_TEXT_SYMBOLS[suit] || SUIT_SYMBOLS[suit], offSymbol = SUIT_TEXT_SYMBOLS[off] || SUIT_SYMBOLS[off];
  const legend = declared || trump === undefined ? SUIT_NAMES[suit] + ' trump' : 'Hearts example';
  function card(rank, cardSuit = suit, second = false) {
    const key = rank === 'joker' ? rank : rank + SUIT_NAMES[cardSuit][0];
    return `<span class="pr-card${second ? ' second' : ''}" data-card="${key}" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-${key}"/></svg></span>`;
  }
  head.insertAdjacentHTML('afterbegin', `<svg class="fan" viewBox="0 0 134 126" aria-hidden="true">
          <use href="#pr-back" transform="translate(2 31) rotate(-24 35 40) scale(.64)"/>
          <use href="#pr-face-J${SUIT_NAMES[off][0]}" transform="translate(32 8) rotate(-6 32 43) scale(.66)"/>
          <use href="#pr-face-A${declared ? SUIT_NAMES[suit][0] : 'S'}" transform="translate(57 15) rotate(15 36 45) scale(.69)"/>
        </svg>`);
  const root = element('div', 'pitch-settings');
  const $ = selector => root.querySelector(selector);
  const all = selector => [...root.querySelectorAll(selector)];
  const saved = { ...rules };
  const savedSeats = seats;
  let customTarget = saved.target_score !== pitchModes[saved.points_mode].target;
  let customMinBid = seats === 6 && saved.min_bid !== pitchSixDefaultMinBid(saved.points_mode, saved.six_player_teams);
  let customStickDealer = seats === 6 && saved.stick_dealer === false;
  let sixStickDealer = seats === 6 ? Boolean(saved.stick_dealer) : true;
  root.innerHTML = String.raw`
    <svg class="defs" aria-hidden="true" xmlns="http://www.w3.org/2000/svg">
    <style>
      :is(.pitch-rules,.pitch-settings){--pr-ink-H:#c12e3e;--pr-ink-D:#c12e3e;--pr-ink-S:#172e28;--pr-ink-C:#172e28}
      [data-contrast="true"] :is(.pitch-rules,.pitch-settings){--pr-ink-H:var(--red,#c41e2e);--pr-ink-D:var(--blue-suit,#1a53a6);--pr-ink-S:var(--card-ink,#151918);--pr-ink-C:var(--green-suit,#146c3e)}
    </style>
    <defs>
      <symbol id="pr-down" viewBox="0 0 24 24"><path d="m5 9 7 7 7-7"/></symbol>

      <symbol id="pr-heart" viewBox="0 0 24 24"><path d="M12 22.6C10 19.3.6 13.4.6 7.7.6.9 8.2-1 12 5.2 15.8-1 23.4.9 23.4 7.7c0 5.7-9.4 11.6-11.4 14.9Z"/></symbol>
      <symbol id="pr-diamond" viewBox="0 0 24 24"><path d="M12 .2Q16 6.9 21.2 12L12 23.8 2.8 12Q8 6.3 12 .2Z"/></symbol>
      <symbol id="pr-spade" viewBox="0 0 24 24"><path d="M12 .3C10.1 3.7 1 8.7 1 14a5.6 5.6 0 0 0 10 3.3c-.2 3.1-1.8 4.8-4.1 5.9h10.2c-2.3-1.1-3.9-2.8-4.1-5.9A5.6 5.6 0 0 0 23 14C23 8.7 13.9 3.7 12 .3Z"/></symbol>
      <symbol id="pr-club" viewBox="0 0 24 24"><path d="M12 .6C6.5.6 4 7.4 8.9 10.6 3.5 8 .4 11.2.4 15c0 5.6 7.2 7.5 10.5 2.5-.1 2.3-1 4.4-3.8 5.8H17c-2.8-1.4-3.7-3.5-3.8-5.8 3.3 5 10.4 3.1 10.4-2.5 0-3.8-3.1-7-8.5-4.4C20 7.4 17.5.6 12 .6Z"/></symbol>
      <pattern id="pr-lattice" width="16" height="16" patternUnits="userSpaceOnUse">
        <path fill="#1a5942" d="M0 0h16v16H0z"/><path stroke="#f2ebcf" stroke-width="1" fill="none" d="M0 0l16 16M0 16 16 0"/><circle cx="8" cy="8" r="2.7" fill="#f2ebcf"/>
      </pattern>
      <g id="pr-back">
        <rect x="1" y="1" width="98" height="138" rx="8" fill="#fffdf5" stroke="#c2c5b9" stroke-width="2"/>
        <rect x="7" y="7" width="86" height="126" rx="4" fill="url(#pr-lattice)" stroke="#134330" stroke-width="3"/>
        <path fill="#ffffe9" stroke="#1a5942" stroke-width="3" d="M50 30 78 70 50 110 22 70Z"/>
        <use href="#pr-club" x="35" y="55" width="30" height="30" fill="#1a5942"/>
      </g>

      <!-- A two-way court portrait, engraved in four inks. -->
      <g id="pr-knave-head" stroke="#182c3a" stroke-linejoin="round" stroke-linecap="round" stroke-width="1.7">
        <path fill="#ffe0b1" d="M37 20l18-2 3 9-4 11 3 6-10 6-6-4 1-6-5-1v-5l-4-2 4-5Z"/>
        <path fill="#102c3d" d="M37 21q-7 4-6 11l-2 7 6 3-2-9 4-5m16-10c8-1 9 7 7 12 0 7 6 7 2 13-7 4-11-3-11-7l1-8-4 2v-8Z"/>
        <path d="M54 24c4 2-2 14 6 15m-3-15c3 3 0 8 3 11M32 36v2" fill="none" stroke="#fff9dd" stroke-width="1.3"/>
        <path d="M37.5 25l5-1 3 2m-7 2h3m-3 7h4" fill="none" stroke-width="1.45"/>
        <circle cx="40" cy="28" r="1.3" fill="#152e39"/>
        <path fill="var(--cap,#c43340)" d="M32 22Q24 10 38 10l20 1 3 9-13-3Z"/>
        <path fill="#f6cb6d" d="M32 20q16-8 27-3l-1 5-9-1-17 4Z"/>
      </g>
      <g id="pr-court-frame" fill="#fffaf0" stroke="#182c3a" stroke-width="2.4" stroke-linejoin="round">
        <path d="M26 6H95V87H74V134H5V53H26Z"/>
      </g>
      <g id="pr-doublet" stroke="#182c3a" stroke-width="1.9" stroke-linejoin="round">
        <path fill="#235475" d="M6 70V54H26L39 43H56L65 49H94V70Z"/>
        <path fill="#c63140" d="M6 70V54H29L48 70ZM55 47L65 48 84 70H72Z"/>
        <path fill="#f6cc77" d="M34 44L72 64 68 70 27 51ZM78 60L87 44 93 47 83 66Z"/>
        <path fill="#fffbeb" d="M36 43L40 39 47 44 56 39 60 43 51 52Z"/>
        <path stroke="#fff2c8" fill="none" d="M9 58L22 67M18 57L31 67M63 55L73 66"/>
        <path stroke-width="1.5" fill="none" d="M34 49L63 65M94 52H91"/>
        <path fill="#f2c25d" d="M67 69Q68 55 79 56L86 69Z"/>
      </g>
      <g id="pr-clasp" stroke="#172f42" stroke-width="2">
        <circle cx="50" cy="70" r="8" fill="#f6c870"/>
        <circle cx="50" cy="70" r="3.5" fill="#af293b"/>
      </g>
      <g id="pr-motley" stroke="#1b3445" stroke-linecap="round" stroke-linejoin="round" stroke-width="2.35">
        <path fill="#244d79" d="M29 43Q7 23 13 12C15 8 31 7 43 26Q53-1 72 11L58 40Z"/>
        <path fill="#cc3143" d="M15 36q1-26 25-12 1-9 16-13l-5 15q29-21 34 12L67 48 29 50Z"/>
        <path fill="#266b7f" d="M41 39Q68 4 81 24 65 23 66 51L40 43Z"/>
        <path fill="#e4b55f" d="M28 74L9 69l9 23 18-3 14 20 15-18 17 2 9-25-21 6-20-9Z"/>
        <path fill="#c42b3e" d="m18 80 21-12h21l22 12-19 4-13 18-15-18Z"/>
        <path fill="#275582" d="M34 75l16 26 16-26-16 9Z"/>
        <path fill="#fff7d8" d="m22 66 18 6 21-2 16-4-7 16-10-2-10 9-9-9-11 2Z"/>
        <path fill="#1d435c" d="M27 43C15 62 23 72 42 68l23 1q22-2 8-25Z"/>
        <path fill="#ffe4bc" d="M30 41q-8 9 0 19c1 9 17 20 20 20s19-11 20-20q9-10 0-19Z"/>
        <path fill="#ffe4bc" d="M18 35l8-3 16 5 10-13 7 13 15-6 8 4-10 13q-23-9-44 0Z"/>
        <path fill="#e7b964" d="M27 40q24-7 46 0l-1 8q-22-8-44 0Z"/>
        <path fill="#b5293f" stroke-width="1.6" d="m50 31 5 8-5 7-5-7Z"/>
        <path fill="none" d="M33 53q5-6 11 0m12 0q5-6 11 0M39 63q12 15 22 0"/>
        <circle cx="50" cy="58" r="4.4" stroke-width="1.6" fill="#ca3243"/>
        <path d="m33 57 4 4m30-4-4 4" stroke="#d85946" stroke-width="3.5"/>
        <g fill="#f7cf78">
          <circle cx="13" cy="34" r="5"/><circle cx="84" cy="35" r="5"/><circle cx="54" cy="10" r="5"/>
          <circle cx="19" cy="93" r="4"/><circle cx="81" cy="93" r="4"/>
        </g>
        <text x="50" y="131" fill="#213545" text-anchor="middle" stroke="none" font-family="Georgia,serif" font-size="22" font-weight="bold" textLength="88" lengthAdjust="spacingAndGlyphs">JOKER</text>
      </g>
      <filter id="pr-mono" color-interpolation-filters="sRGB"><feColorMatrix type="saturate" values="0"/></filter>
      <g id="pr-mini-fan">
        <rect x="-15" y="-11" width="15" height="21" rx="2.5" fill="#f7f3e5" stroke="#103628" stroke-width="1.2" transform="rotate(-14 -7 0)"/>
        <rect x="0" y="-11" width="15" height="21" rx="2.5" fill="#f7f3e5" stroke="#103628" stroke-width="1.2" transform="rotate(14 7 0)"/>
        <rect x="-8.5" y="-12" width="17" height="24" rx="2.7" fill="#fffdf6" stroke="#103628" stroke-width="1.35"/>
      </g>
      <g id="pr-mini-back">
        <rect x="0" y="0" width="22" height="31" rx="3.2" fill="#fffdf5" stroke="#103628" stroke-width="1.35"/>
        <rect x="2.6" y="2.6" width="16.8" height="25.8" rx="1.8" fill="url(#pr-lattice)" stroke="#134330" stroke-width="1.1"/>
      </g>
      <g id="pr-faces"></g>
    </defs>
    </svg>
    <div class="play">
      <h2><label for="pr-points">Play to</label></h2>
      <span id="pr-message" role="alert"></span>
      <label class="target">
        <input id="pr-points" type="text" name="target_score" autocomplete="off" inputmode="numeric" enterkeyhint="done"
          required pattern="\s*0*[1-9][0-9]{0,2}\s*" aria-label="Play to" aria-describedby="pr-message" spellcheck="false" value="52">
        <span>points</span>
      </label>
    </div>

    <section class="rule-block scoring" aria-labelledby="pr-mode-title">
      <div class="heading">
        <h2 id="pr-mode-title">Points per hand</h2>
        <div class="options-grid" role="radiogroup" aria-labelledby="pr-mode-title">
        <label class="choice"><input type="radio" name="points_mode" value="thirteen" checked><span>13-point</span></label>
        <label class="choice"><input type="radio" name="points_mode" value="ten" ><span>10-point</span></label>
        <label class="choice"><input type="radio" name="points_mode" value="three" ><span>4-point</span></label>
        <i class="joins" aria-hidden="true"></i>
      </div>
      </div>
      <div class="pr-felt">
        <div class="intro">
          <h3 id="pr-counter" aria-live="polite"></h3>
          <div class="deck">
            <span><svg aria-hidden="true" viewBox="0 0 24 24"><use href="#pr-${suit.slice(0, -1)}"/></svg>${legend}</span>
            <span id="pr-size"></span><span id="pr-suits"></span>
          </div>
        </div>
        <div class="stage">
          <figure class="pane lineup" role="img">
            <div class="pr-place">${card('A')}<span class="val">+1</span></div>
            <div class="pr-place">${card('J')}<span class="val">+1</span></div>
            <div class="pr-place">${card('J', off)}<span class="val">+1</span></div>
            <div class="pr-place">${card('joker')}<span class="val">+1</span></div>
            <div class="pr-place">${card('joker', suit, true)}<span class="val">+1</span></div>
            <div class="pr-place">${card('10')}<span class="val">+1</span></div>
            <div class="pr-place treble">${card('3')}<span class="val">+3</span></div>
            <div class="pr-place treble off3">${card('3', off)}<span class="val">+3</span></div>
            <div class="pr-place">${card('2')}<span class="val">+1</span></div>
          </figure>
          <div class="pane classic" inert>
            <figure class="trumps" role="img" aria-label="High, the highest trump dealt, shown by the ace of ${suit}. Jack of ${suit}. Low, the lowest trump dealt, shown by the two of ${suit}. One point each.">
              <div class="pr-place">${card('A')}<span class="val">High <b>+1</b></span></div>
              <div class="pr-place">${card('J')}<span class="val">Jack <b>+1</b></span></div>
              <div class="pr-place">${card('2')}<span class="val">Low <b>+1</b></span></div>
            </figure>
            <div class="game">
              <div class="game-title"><strong>Game <b>+1</b></strong><span>Most pips taken across all suits</span></div>
              <figure class="pips" role="img" aria-label="In every suit a ten counts 10 pips, ace 4, king 3, queen 2, jack 1.">
                <div class="pr-place"><span class="pr-card" data-card="pip-10S" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-10S"/></svg></span><span class="worth">10 pips</span></div>
                <div class="pr-place"><span class="pr-card" data-card="pip-AH" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-AH"/></svg></span><span class="worth">4 pips</span></div>
                <div class="pr-place"><span class="pr-card" data-card="pip-KC" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-KC"/></svg></span><span class="worth">3 pips</span></div>
                <div class="pr-place"><span class="pr-card" data-card="pip-QD" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-QD"/></svg></span><span class="worth">2 pips</span></div>
                <div class="pr-place"><span class="pr-card" data-card="pip-JS" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-pip-JS"/></svg></span><span class="worth">1 pip</span></div>
              </figure>
            </div>
          </div>
        </div>
        <div class="tally">
          <div class="eq-note stack">
            <p class="pane" data-points-pane="13">The off-jack (J${offSymbol}) and off-three (3${offSymbol}) are trump.</p>
            <p class="pane" data-points-pane="10">J${offSymbol} stays trump. 3${offSymbol} plays as a plain ${off.slice(0, -1)} (0).</p>
            <p class="pane" data-points-pane="4">Highest &amp; lowest trump dealt <span class="break">· </span><span>no jokers, off-jack or scoring threes.</span></p>
          </div>
          <div class="equation stack"></div>
        </div>
      </div>
    </section>

    <section class="rule-block teams six-only" aria-labelledby="pr-teams-title">
      <div class="heading">
        <h2 id="pr-teams-title">Teams</h2>
        <div class="options-grid" role="radiogroup" aria-labelledby="pr-teams-title">
          <label class="choice"><input type="radio" name="six_player_teams" value="3v3" checked><span>Two teams of 3</span></label>
          <label class="choice"><input type="radio" name="six_player_teams" value="2v2v2"><span>Three teams of 2</span></label>
          <i class="joins" aria-hidden="true"></i>
        </div>
      </div>
      <div class="lesson">
        <figure class="oval-felt" id="pr-teams-fig" role="img">
          <svg viewBox="0 0 292 162" aria-hidden="true">
            <rect x="3" y="3" width="286" height="156" rx="78" fill="var(--baize)" stroke="var(--oval-border)" stroke-width="1.5"/>
            <rect x="10" y="10" width="272" height="142" rx="71" fill="none" stroke="#c4e9d655" stroke-width="1"/>
            <g class="teams-3v3">
              <polygon points="146,133 56,54 236,54" fill="none" stroke="#adf0c9" stroke-width="2.2" stroke-linejoin="round" opacity=".92"/>
              <polygon points="146,29 56,108 236,108" fill="none" stroke="#fffdf4" stroke-width="1.8" stroke-dasharray="4 4" stroke-linejoin="round" opacity=".62"/>
              <g class="pr-seat-pill pill-cream" transform="translate(146 133)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Pat</text></g>
              <g class="pr-seat-pill pill-cream" transform="translate(56 54)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Jo</text></g>
              <g class="pr-seat-pill pill-cream" transform="translate(236 54)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Sam</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(146 29)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Ed</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(56 108)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">May</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(236 108)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Lou</text></g>
            </g>
            <g class="teams-2v2v2">
              <line x1="56" y1="54" x2="236" y2="108" stroke="#fffdf4" stroke-width="2" stroke-dasharray="4.5 4.5" opacity=".7"/>
              <line x1="56" y1="108" x2="236" y2="54" stroke="#adf0c9" stroke-width="2.4" opacity=".92"/>
              <line x1="146" y1="29" x2="146" y2="133" stroke="#fffdf4" stroke-width="2.4" opacity=".94"/>
              <g class="pr-seat-pill pill-cream" transform="translate(146 133)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Pat</text></g>
              <g class="pr-seat-pill pill-cream" transform="translate(146 29)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Ed</text></g>
              <g class="pr-seat-pill pill-mint" transform="translate(56 108)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">May</text></g>
              <g class="pr-seat-pill pill-mint" transform="translate(236 54)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Sam</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(56 54)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Jo</text></g>
              <g class="pr-seat-pill pill-dark" transform="translate(236 108)"><rect x="-26" y="-13" width="52" height="26" rx="13"/><text y="4.5">Lou</text></g>
            </g>
          </svg>
        </figure>
        <div class="stack">
          <div class="pane" data-when="teams-3v3">
            <h3>Alternating seats, two teams.</h3>
            <p>Every player sits between two opponents so tricks stay contested. All three teammates pool points on a two-column score sheet.</p>
          </div>
          <div class="pane" data-when="teams-2v2v2" inert>
            <h3>Opposite partners, three pairs.</h3>
            <p>Your partner sits straight across from you. Both defending pairs try to set the bidder, but each pair keeps only the points it takes.</p>
          </div>
        </div>
      </div>
    </section>

    <section class="rule-block deal six-only" aria-labelledby="pr-deal-title">
      <div class="heading">
        <h2 id="pr-deal-title">The deal</h2>
        <div class="pr-deal-controls">
          <div class="options-grid pane" role="radiogroup" aria-labelledby="pr-deal-title">
            <label class="choice"><input type="radio" name="deal_cards" value="9" checked><span>9 each, no kitty</span></label>
            <label class="choice"><input type="radio" name="deal_cards" value="8"><span>8 each + 6 kitty</span></label>
            <i class="joins" aria-hidden="true"></i>
          </div>
          <span class="no-kitty-lock pane" inert>6 each · 16 undealt</span>
        </div>
      </div>
      <div class="lesson">
        <figure class="oval-felt" id="pr-deal-fig" role="img">
          <svg viewBox="0 0 292 162" aria-hidden="true">
            <rect x="3" y="3" width="286" height="156" rx="78" fill="var(--baize)" stroke="var(--oval-border)" stroke-width="1.5"/>
            <rect x="10" y="10" width="272" height="142" rx="71" fill="none" stroke="#c4e9d655" stroke-width="1"/>
            <!-- Six fixed seat fans: identical geometry across all three deal states -->
            <g class="pr-fan" transform="translate(146 27)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(56 52)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(236 52)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(56 110)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(236 110)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <g class="pr-fan" transform="translate(146 135)"><use href="#pr-mini-fan"/><text class="pr-fan-n" y="4.5">9</text></g>
            <!-- Empty kitty slot (9 each, no kitty) -->
            <g class="deal-none">
              <rect x="135" y="61" width="22" height="31" rx="3.2" fill="none" stroke="#c4e9d6" stroke-width="1.4" stroke-dasharray="3.5 3" opacity=".62"/>
              <text x="146" y="105" text-anchor="middle" fill="#c9e4d5" font-size="11.5" font-weight="580" opacity=".88">No kitty</text>
            </g>
            <!-- Uncovered 6-card kitty + clean +6 delta on bottom chair -->
            <g class="deal-kitty">
              <g transform="translate(131 60)">
                <use href="#pr-mini-back" transform="translate(0 3) rotate(-6 11 15)"/>
                <use href="#pr-mini-back" transform="translate(4 1.5)"/>
                <use href="#pr-mini-back" transform="translate(8 0) rotate(5 11 15)"/>
              </g>
              <g transform="translate(173 75)">
                <rect x="-11" y="-10" width="22" height="20" rx="10" fill="#adf0c9"/>
                <text y="4.2" text-anchor="middle" fill="#0c3c2b" font-size="12" font-weight="780">6</text>
              </g>
              <path d="M146 95 L146 115 M141 110 L146 116 L151 110" stroke="#adf0c9" stroke-width="2.4" fill="none" stroke-linecap="round" stroke-linejoin="round"/>
              <g transform="translate(182 135)">
                <rect x="-16" y="-11" width="32" height="22" rx="11" fill="#adf0c9"/>
                <text y="4.2" text-anchor="middle" fill="#0c3c2b" font-size="12.5" font-weight="780">+6</text>
              </g>
            </g>
            <!-- 4-point classic: 6 each, 16 undealt face down -->
            <g class="deal-classic">
              <g transform="translate(131 61)">
                <use href="#pr-mini-back" transform="translate(0 3) rotate(-6 11 15)"/>
                <use href="#pr-mini-back" transform="translate(4 1.5)"/>
                <use href="#pr-mini-back" transform="translate(8 0) rotate(5 11 15)"/>
              </g>
              <g transform="translate(176 76)">
                <rect x="-14" y="-10" width="28" height="20" rx="10" fill="#0f382b" stroke="#c4e9d688" stroke-width="1.2"/>
                <text y="4.2" text-anchor="middle" fill="#fffdf4" font-size="11.5" font-weight="720">16</text>
              </g>
              <text x="146" y="106" text-anchor="middle" fill="#c9e4d5" font-size="11.5" font-weight="580">Left face down</text>
            </g>
          </svg>
        </figure>
        <div class="stack">
          <div class="pane" data-when="deal-9">
            <h3>All 54 cards dealt out.</h3>
            <p>Nine cards go to every chair with nothing left in the middle. After trump is named, off-suits sweep away and you play the trumps you hold (up to six).</p>
          </div>
          <div class="pane" data-when="deal-8-3v3" inert>
            <h3>Bidder and teammates share a 6-card kitty.</h3>
            <p>Eight cards go to each chair and six wait face down in the middle. The bidder and both teammates can pass the kitty back and forth until it’s empty. On your first play, the lowest eligible extras over six burn automatically.</p>
          </div>
          <div class="pane" data-when="deal-8-2v2v2" inert>
            <h3>Bidder and partner share a 6-card kitty.</h3>
            <p>Eight cards go to each chair and six wait face down in the middle. The bidder and opposite partner can pass the kitty back and forth until it’s empty. On your first play, the lowest eligible extras over six burn automatically.</p>
          </div>
          <div class="pane" data-when="deal-6" inert>
            <h3>Six cards each, sixteen left face down.</h3>
            <p>From a 52-card deck, thirty-six cards go out and sixteen stay untouched in the middle. Play the six cards you’re dealt.</p>
          </div>
        </div>
      </div>
    </section>

    <section class="rule-block low" aria-labelledby="pr-two-title">
      <div class="heading">
        <h2 id="pr-two-title">Two of trump</h2>
        <div class="options-grid" role="radiogroup" aria-labelledby="pr-two-title">
        <label class="choice"><input type="radio" name="low_to_captor" value="false" checked><span>Two takes itself</span></label>
        <label class="choice"><input type="radio" name="low_to_captor" value="true" ><span>Trick winner</span></label>
        <i class="joins" aria-hidden="true"></i>
      </div>
      </div>
      <div class="lesson">
        <figure class="trick" role="img">
          <div class="seat">May<small>plays 2${symbol}</small></div>
          <div class="pr-played">${card('2')}${card('A')}</div>
          <div class="seat">Pat<small>wins trick</small></div>
          <svg class="trail" viewBox="0 0 186 36" aria-hidden="true" preserveAspectRatio="none">
            <path class="to-may" d="M60 8Q50 24 25 18m9-6-10 6 7 9"/>
            <path class="to-pat" d="M62 8C79 36 131 35 160 18m-11-3 12 3-5 11"/>
          </svg>
          <span class="award">+1</span>
        </figure>
        <div class="stack">
          <div class="pane" data-when="self">
            <h3>May keeps the point.</h3>
            <p>Pat’s ace wins the trick, but May gets the low point for playing the two.</p>
          </div>
          <div class="pane" data-when="trick">
            <h3>Pat takes the point.</h3>
            <p>Pat’s ace beats May’s two. The low point goes to whoever wins the trick.</p>
          </div>
          <div class="pane" data-when="low-self" inert>
            <h3>May keeps the point.</h3>
            <p>Pat’s ace wins the trick. May scores for playing the lowest trump.</p>
          </div>
          <div class="pane" data-when="low-trick" inert>
            <h3>Pat takes the point.</h3>
            <p>May plays the lowest trump. Pat wins the trick and gets the low point.</p>
          </div>
        </div>
      </div>
    </section>
    <details><summary class="more">
      <span>House variations</span><svg class="icon caret" aria-hidden="true"><use href="#pr-down"/></svg>
    </summary>
    <div class="fold">
      <div class="fold-inner">
        <section class="rule-block jokers" aria-labelledby="pr-rank-title">
          <div class="heading">
            <h2 id="pr-rank-title">Jokers</h2>
            <div class="joker-controls">
              <div class="options-grid pane" role="radiogroup" aria-labelledby="pr-rank-title">
        <label class="choice"><input type="radio" name="first_joker_high" value="true" checked><span>Equal</span></label>
        <label class="choice"><input type="radio" name="first_joker_high" value="false" ><span>High &amp; low</span></label>
        <i class="joins" aria-hidden="true"></i>
      </div>
              <span class="no-jokers pane" inert>Standard 52-card deck</span>
            </div>
          </div>
          <div class="lesson">
            <div class="stack">
              <figure class="pane jack-row" role="img">
                ${card('J', off)}${card('joker')}${card('joker', suit, true)}${card('10')}
                <div class="rank-names">
                  <span>Off-jack</span><span class="tied">Equal</span><strong>High</strong><strong>Low</strong><span>Ten</span>
                </div>
              </figure>
              <figure class="pack pane" inert role="img" aria-label="The four suits of a standard 52-card deck.">
                <span class="pr-card" style="--tilt:-24deg" data-card="AS" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AS"/></svg></span><span class="pr-card" style="--tilt:-8deg" data-card="AH" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AH"/></svg></span><span class="pr-card" style="--tilt:8deg" data-card="AC" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AC"/></svg></span><span class="pr-card" style="--tilt:24deg" data-card="AD" aria-hidden="true"><svg viewBox="0 0 100 140"><use href="#pr-face-AD"/></svg></span>
              </figure>
            </div>
            <div class="stack">
              <div class="pane" data-when="equal">
                <h3>First joker played wins.</h3>
                <p>Both rank just below the off‑jack. If both land in one trick, the first beats the second.</p>
              </div>
              <div class="pane" data-when="high">
                <h3>High always beats low.</h3>
                <p>The color joker beats the gray one, even if the gray joker hits the table first.</p>
              </div>
              <div class="pane" data-when="none">
                <h3>Four suits, no jokers.</h3>
                <p>The ten of ${suit} sits right below the jack of ${suit}. Each jack stays in its own suit.</p>
              </div>
            </div>
          </div>
        </section>
        <section class="rule-block min-bid six-only" aria-labelledby="pr-minbid-title">
          <div class="heading">
            <h2 id="pr-minbid-title">Minimum bid</h2>
            <div class="options-grid" id="pr-minbid-opts" role="radiogroup" aria-labelledby="pr-minbid-title">
              <label class="choice"><input type="radio" name="min_bid" value="5"><span>5</span></label>
              <label class="choice"><input type="radio" name="min_bid" value="6" checked><span>6</span></label>
              <label class="choice"><input type="radio" name="min_bid" value="7"><span>7</span></label>
              <i class="joins" aria-hidden="true"></i>
            </div>
          </div>
          <div class="lesson">
            <figure class="auction-tray" id="pr-minbid-fig" role="img">
              <div class="tray-label">Opening auction</div>
              <div class="bid-chips" id="pr-bid-chips"></div>
            </figure>
            <div class="stack">
              <div>
                <h3 id="pr-minbid-head">Opening bids start at 6.</h3>
                <p id="pr-minbid-copy"></p>
              </div>
            </div>
          </div>
        </section>
        <section class="rule-block all-pass six-only" aria-labelledby="pr-pass-title">
          <div class="heading">
            <h2 id="pr-pass-title">If everyone passes</h2>
            <div class="options-grid" role="radiogroup" aria-labelledby="pr-pass-title">
              <label class="choice"><input type="radio" name="stick_dealer" value="true" checked><span>Stick the dealer</span></label>
              <label class="choice"><input type="radio" name="stick_dealer" value="false"><span>Redeal</span></label>
              <i class="joins" aria-hidden="true"></i>
            </div>
          </div>
          <div class="lesson">
            <figure class="oval-felt" id="pr-pass-fig" role="img">
              <svg viewBox="0 0 292 162" aria-hidden="true">
                <rect x="3" y="3" width="286" height="156" rx="78" fill="var(--baize)" stroke="var(--oval-border)" stroke-width="1.5"/>
                <rect x="10" y="10" width="272" height="142" rx="71" fill="none" stroke="#c4e9d655" stroke-width="1"/>
                <g class="pr-pass-chip" transform="translate(56 108)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pr-pass-chip" transform="translate(56 54)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pr-pass-chip" transform="translate(146 29)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pr-pass-chip" transform="translate(236 54)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pr-pass-chip" transform="translate(236 108)"><rect x="-24" y="-11" width="48" height="22" rx="11"/><text y="4">Pass</text></g>
                <g class="pass-stick">
                  <path d="M210 116 Q186 130 176 132" stroke="#adf0c9" stroke-width="2" fill="none" stroke-dasharray="3 3"/>
                  <g transform="translate(146 132)">
                    <rect x="-56" y="-14" width="112" height="28" rx="14" fill="#fffdf4" stroke="#adf0c9" stroke-width="2.2"/>
                    <text id="pr-stick-pill" y="4.5" text-anchor="middle" fill="#103b2d" font-size="13" font-weight="750">Dealer · Bid 6</text>
                  </g>
                </g>
                <g class="pass-redeal">
                  <g class="pr-pass-chip" transform="translate(146 133)"><rect x="-38" y="-11" width="76" height="22" rx="11"/><text y="4">Dealer pass</text></g>
                  <path d="M135 67 A13 13 0 1 1 154 78 M153 71 L156 79 L148 79" stroke="#adf0c9" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round"/>
                  <text x="146" y="100" text-anchor="middle" fill="#fffdf4" font-size="11.5" font-weight="680">Next dealer</text>
                </g>
              </svg>
            </figure>
            <div class="stack">
              <div class="pane" data-when="pass-stick">
                <h3 id="pr-stick-head">Dealer takes 6.</h3>
                <p>If all five other chairs pass, the dealer cannot pass and must open at the minimum bid and name trump.</p>
              </div>
              <div class="pane" data-when="pass-redeal" inert>
                <h3>Pass the deck and redeal.</h3>
                <p>If all six players pass, nobody is forced into a bad hand. The deal moves one chair clockwise and cards go out again.</p>
              </div>
            </div>
          </div>
        </section>
        <section class="rule-block winning" aria-labelledby="pr-win-title">
          <div class="heading">
            <h2 id="pr-win-title">Winning</h2>
            <div class="options-grid" role="radiogroup" aria-labelledby="pr-win-title">
        <label class="choice"><input type="radio" name="must_bid_to_win" value="true" checked><span>Bid to win</span></label>
        <label class="choice"><input type="radio" name="must_bid_to_win" value="false" ><span>First to 52</span></label>
        <i class="joins" aria-hidden="true"></i>
      </div>
          </div>
          <div class="lesson">
            <figure class="scorebook" role="img">
              <svg class="book" viewBox="0 0 280 182" aria-hidden="true">
                <defs>
                  <g id="pr-spiral">
                    <circle cx="0" cy="15" r="3.8" fill="#998c73"/>
                    <path stroke="#3c524e" fill="none" stroke-linecap="round" stroke-width="4.5" d="M0 15C-5-3 5-3 5 6"/>
                    <path stroke="#d4d8c8" fill="none" stroke-linecap="round" stroke-width="1.3" d="M-.6 12Q-3 .4 3.6 3.5"/>
                  </g>
                </defs>
                <rect x="2" y="10" width="276" height="171" rx="6" fill="#ded7c5"/>
                <rect x="2" y="7.5" width="276" height="171" rx="6" fill="#fff9e9" stroke="#c5bcaa"/>
                <rect x="2" y="6" width="276" height="169" rx="5" fill="#fffdf4" stroke="#d6cdbc"/>
                <use href="#pr-spiral" x="18"/><use href="#pr-spiral" x="39.7"/><use href="#pr-spiral" x="61.4"/><use href="#pr-spiral" x="83.1"/><use href="#pr-spiral" x="104.8"/><use href="#pr-spiral" x="126.5"/><use href="#pr-spiral" x="148.2"/><use href="#pr-spiral" x="169.9"/><use href="#pr-spiral" x="191.6"/><use href="#pr-spiral" x="213.3"/><use href="#pr-spiral" x="235"/><use href="#pr-spiral" x="256.7"/>
                <g id="pr-pad-2col" fill="currentColor" text-anchor="middle">
                  <g class="handwriting" font-size="23">
                    <text id="pr-bidder" x="70" y="42" transform="rotate(-3 70 45)">Pat</text>
                    <text id="pr-defender" x="210" y="42" transform="rotate(2 210 45)">May</text>
                  </g>
                  <g font-size="13.5" fill="#526475" font-weight="550">
                    <text id="pr-bid-label" x="70" y="64"></text>
                    <text x="210" y="64">Defense</text>
                  </g>
                  <g class="handwriting" font-size="22" fill="#53697a">
                    <text id="pr-bs" x="70" y="91"></text><text id="pr-ds" x="210" y="91"></text>
                  </g>
                  <g class="handwriting" font-size="29">
                    <text id="pr-be" x="70" y="125"></text><text id="pr-de" x="210" y="125"></text>
                  </g>
                  <text class="keepPlaying handwriting" id="pr-play-on" x="140" y="160" font-size="20" transform="rotate(-1 140 160)"></text>
                  <g class="winMark">
                    <path d="M237 97c-41-9-69 5-66 21 3 22 76 21 79-3 2-14-23-23-53-16" stroke="#b6353e" stroke-width="2.8" stroke-linecap="round" fill="none"/>
                    <text id="pr-won" class="handwriting" fill="#126048" x="140" y="160" font-size="22" transform="rotate(-2 140 160)"></text>
                  </g>
                </g>
                <g id="pr-pad-3col" fill="currentColor" text-anchor="middle" display="none">
                  <path d="M96 28v104M186 28v104" stroke="#cfc6b2" stroke-width="1.2"/>
                  <g class="handwriting" font-size="19">
                    <text x="49" y="42">We</text>
                    <text x="141" y="42">May·Sam</text>
                    <text x="232" y="42">Jo·Lou</text>
                  </g>
                  <g font-size="12.5" fill="#526475" font-weight="550">
                    <text id="pr-bid-label-3" x="49" y="62"></text>
                    <text x="141" y="62">Defense</text>
                    <text x="232" y="62">Defense</text>
                  </g>
                  <g class="handwriting" font-size="19" fill="#53697a">
                    <text id="pr-bs3" x="49" y="90"></text><text id="pr-ds3a" x="141" y="90"></text><text id="pr-ds3b" x="232" y="90"></text>
                  </g>
                  <g class="handwriting" font-size="25">
                    <text id="pr-be3" x="49" y="123"></text><text id="pr-de3a" x="141" y="123"></text><text id="pr-de3b" x="232" y="123"></text>
                  </g>
                  <text class="keepPlaying handwriting" id="pr-play-on-3" x="140" y="160" font-size="19" transform="rotate(-1 140 160)"></text>
                  <g class="winMark">
                    <path d="M167 98c-36-9-60 4-57 19 3 20 66 19 68-3 2-12-20-21-46-14" stroke="#b6353e" stroke-width="2.6" stroke-linecap="round" fill="none"/>
                    <text id="pr-won-3" class="handwriting" fill="#126048" x="140" y="160" font-size="20" transform="rotate(-2 140 160)"></text>
                  </g>
                </g>
              </svg>
            </figure>
            <div class="stack">
              <div class="pane" data-when="bid"><h3>You must bid to win.</h3><p id="pr-bid-story"></p></div>
              <div class="pane" data-when="first"><h3 id="pr-first-title"></h3><p id="pr-first-story"></p></div>
            </div>
          </div>
        </section>
      </div>
    </div>
    </details>`;
  const target = $('#pr-points');
  const values = () => ({
    mode: pitchModes[rules.points_mode].total, score: rules.target_score,
    two: rules.low_to_captor ? 'trick' : 'self',
    rank: rules.first_joker_high ? 'equal' : 'high',
    win: rules.must_bid_to_win ? 'bid' : 'first',
    teams: rules.six_player_teams === '2v2v2' ? '2v2v2' : '3v3',
    deal: rules.points_mode === 'three' ? '6' : (rules.deal_cards === 8 ? '8' : '9'),
    minBid: rules.min_bid,
    stick: rules.stick_dealer ? 'stick' : 'redeal',
  });

  function faces() {
    const suits = {H:'heart',D:'diamond',S:'spade',C:'club'};
    const spots = {
      A:[[50,70,55]],
      2:[[50,31,42],[50,109,42]],
      3:[[50,28,36],[50,70,36],[50,112,36]],
      10:[...[21,54,86,119].flatMap(y=>[[36.8,y,20],[63.2,y,20]]),[50,37,21],[50,103,21]]
    };
    const stock = '<rect x=".8" y=".8" width="98.4" height="138.4" rx="7.4" fill="var(--paper-stock,#fffdf6)" stroke="var(--edge-stock,#cec9b8)" stroke-width="1.6"/>';
    const turn = svg => '<g transform="rotate(180 50 70)">'+svg+'</g>';
    function draw(key) {
      if (key==='joker'||key==='low') return '<use href="#pr-motley"'+(key==='low'?' filter="url(#pr-mono)"':'')+'/>';
      const small = key.startsWith('pip-');
      const rank = key.slice(small?4:0,-1), suit = key.at(-1);
      const color = `var(--pr-card-ink,var(--pr-ink-${suit},${'HD'.includes(suit) ? '#c12e3e' : '#172e28'}))`;
      function pip(x,y,w) {
        return '<use fill="'+color+'" x="'+(x-w/2)+'" y="'+(y-w/2)+'" width="'+w+'" height="'+w+'" href="#pr-'+suits[suit]+'"/>';
      }
      function index(x,y,size,width) {
        return '<text x="'+x+'" y="'+y+'" font-size="'+size+'" fill="'+color+'" font-family="Arial,sans-serif" font-weight="bold" text-anchor="middle" textLength="'+width+'" lengthAdjust="spacingAndGlyphs">'+rank+'</text>';
      }
      if (small) return index(50,62,68,rank==='10'?78:52)+pip(50,102,52);
      const corner = rank==='10' ? index(15.25,25,28,26)+pip(14,37.5,20) : index(13.5,26.5,31,19)+pip(13.5,39,21);
      if (rank==='J') {
        const head = suit==='H'
          ? '<use href="#pr-knave-head" transform="translate(90 0) scale(-1 1)"/>'
          : '<use href="#pr-knave-head" style="--cap:#285678"/>';
        const portrait = head+pip(78,26,suit==='H'?30:34)+'<use href="#pr-doublet"/>';
        return corner+turn(corner)+'<use href="#pr-court-frame"/>'+portrait+turn(portrait)+'<use href="#pr-clasp"/>';
      }
      return corner+turn(corner)+spots[rank].map(([x,y,w]) => y>70?turn(pip(100-x,140-y,w)):pip(x,y,w)).join('');
    }
    const keys = new Set(all('[data-card]').map(el=>el.dataset.card).concat(['low']));
    $('#pr-faces').innerHTML = [...keys].map(key=>'<g id="pr-face-'+key+'">'+stock+draw(key)+'</g>').join('');
  }
  faces();

  for (const {total: points, math} of Object.values(pitchModes)) {
    const sum=document.createElement('div');
    sum.dataset.pointsPane=points;
    sum.className='pane';
    sum.innerHTML=math.join('<i>+</i>')+'<i>=</i><b>'+points+' points</b>';
    $('.equation').append(sum);
  }
  const scoreValid = str => /^[1-9][0-9]{0,2}$/.test(str);
  const normalizedScore = str => str.trim().replace(/^0+(?=[0-9])/, '');
  function lowRule(mode) {
    return mode==='4'
      ? {title:'Low trump', self:'Low takes itself', trick:'Trick winner takes low'}
      : {title:'Two of trump', self:'Two takes itself', trick:'Trick winner takes 2'};
  }
  function setText(selector, str) {
    const element = $(selector);
    if (element && element.textContent!==String(str)) element.textContent = str;
  }
  function visibility(node,show) {
    if (!node || node === root || node === document.documentElement || node === document.body) return;
    node.inert = !show;
  }
  function syncMinBidChoices() {
    const opts = pitchModes[rules.points_mode].minBids;
    const grid = $('#pr-minbid-opts');
    if (!grid) return;
    grid.style.setProperty('--count', String(opts.length));
    const labels = [...grid.querySelectorAll('.choice')];
    if (readOnly) {
      labels.forEach((lbl, i) => {
        const val = opts[i];
        lbl.hidden = val !== rules.min_bid;
        if (val != null) lbl.querySelector('span').textContent = String(val);
      });
      return;
    }
    labels.forEach((lbl, i) => {
      const val = opts[i];
      const inp = lbl.querySelector('input');
      if (val == null) {
        lbl.hidden = true;
        if (inp) { inp.disabled = true; inp.checked = false; }
      } else {
        lbl.hidden = false;
        if (inp) {
          inp.disabled = false;
          inp.value = String(val);
          inp.checked = val === rules.min_bid;
        }
        lbl.querySelector('span').textContent = String(val);
      }
    });
  }
  function scorebook({mode,score,win,teams}) {
    const isTeams = seats === 4 || seats === 6;
    const threePairs = seats === 6 && teams === '2v2v2';
    const [bidder,defender] = isTeams?['We','They']:['Pat','May'];
    const bid = pitchModes[rules.points_mode].bid;
    // For short games a made bid would end the game before the example works.
    const set = score <= bid;
    const startBid = Math.max(0,score-bid-2), endBid = set?'Set':startBid+bid;
    const taken = Number(mode)-(set?0:bid);
    const startDef = Math.max(0,score-Math.ceil(taken/2)), endDef = startDef+taken;
    const winner = defender+(isTeams?' win':' wins')+'!';
    setText('.winning .choice:nth-child(2) span','First to '+score);
    $('#pr-pad-2col').setAttribute('display', threePairs ? 'none' : 'inline');
    $('#pr-pad-3col').setAttribute('display', threePairs ? 'inline' : 'none');
    if (threePairs) {
      const takenA = Math.max(1, Math.ceil(taken * 0.65));
      const takenB = Math.max(0, taken - takenA);
      const startA = Math.max(0, score - Math.ceil(takenA / 2)), endA = startA + takenA;
      const startB = Math.max(0, startA - 4), endB = startB + takenB;
      setText('#pr-bid-label-3','Bid '+bid);
      setText('#pr-bs3',startBid); setText('#pr-be3',endBid);
      setText('#pr-ds3a',startA); setText('#pr-de3a',endA);
      setText('#pr-ds3b',startB); setText('#pr-de3b',endB);
      setText('#pr-play-on-3','past '+score+' · play on ↓');
      setText('#pr-won-3','✓ May & Sam win!');
      setText('#pr-bid-story','May & Sam pass '+score+' on defense. To win, they still have to make their own bid and finish with at least '+score+'.');
      setText('#pr-first-title','First to '+score+' wins.');
      setText('#pr-first-story','May & Sam reach '+endA+' on defense. That’s enough to win, even though we won the bid.');
      const bidding = set ? ' and are set' : ', '+startBid+' to '+endBid;
      $('.scorebook').setAttribute('aria-label','We bid '+bid+bidding+'. May & Sam on defense, '+startA+' to '+endA+'. Jo & Lou on defense, '+startB+' to '+endB+'. '+(win==='bid'?'Play on.':'May & Sam win!'));
      return;
    }
    setText('#pr-bidder',bidder);
    setText('#pr-defender',defender);
    setText('#pr-bid-label','Bid '+bid);
    setText('#pr-bs',startBid); setText('#pr-be',endBid);
    setText('#pr-ds',startDef); setText('#pr-de',endDef);
    setText('#pr-play-on','past '+score+' · play on ↓');
    setText('#pr-won','✓ '+winner);
    setText('#pr-bid-story',defender+(isTeams?' pass ':' passes ')+score+' on defense. To win, '+(isTeams?'they still have to make their':'she still has to make her')+' own bid and finish with at least '+score+'.');
    setText('#pr-first-title','First to '+score+' wins.');
    setText('#pr-first-story',defender+(isTeams?' reach ':' reaches ')+endDef+' on defense. That’s enough to win, even though '+(isTeams?'we':'Pat')+' won the bid.');
    const bidding = set ? (isTeams?' and are set':' and is set') : ', '+startBid+' to '+endBid;
    $('.scorebook').setAttribute('aria-label',bidder+(isTeams?' bid ':' bids ')+bid+bidding+'. '+defender+' on defense, '+startDef+' to '+endDef+'. '+(win==='bid'?'Play on.':winner));
  }
  function preview(state) {
    const {mode,rank,two,win,teams,deal,minBid,stick} = state;
    const classic = mode==='4', high = rank==='high', full = mode==='13', six = seats === 6;
    const info = pitchModes[rules.points_mode];
    Object.assign(root.dataset,{mode,rank,two,win,teams,dealMode:deal,stick});
    root.classList.toggle('is-six', six);
    for (const sec of all('.six-only')) sec.hidden = !six;
    setText('#pr-counter',info.title);
    setText('#pr-size',classic ? '52 cards' : '54 cards');
    setText('#pr-suits',classic?'All four suits':'Trump only');
    for (const pane of all('.pane[data-points-pane]')) visibility(pane,mode===pane.dataset.pointsPane);
    setText('.off3 .val',full?'+3':'0');
    visibility($('.classic'),classic);
    visibility($('.lineup'),!classic);
    const jokers = high?'high joker, low joker':'two equal jokers';
    $('.lineup').setAttribute('aria-label',
      `${full ? 'Nine' : 'Eight'} scoring cards. Ace of ${suit}, jack of ${suit}, off-jack of ${off}, ${jokers}, ten of ${suit}, one point each. ` +
      `Three of ${suit}, three points. Three of ${off}, ${full ? 'three points.' : 'not trump, zero.'} Two of ${suit}, one point.`);
    for (const second of all('.second')) {
      second.querySelector('use').setAttribute('href',high?'#pr-face-low':'#pr-face-joker');
    }
    const low = lowRule(mode);
    setText('#pr-two-title',low.title);
    setText('.low .choice:first-child span',low.self);
    const played = `the two of ${suit}${classic ? ', the lowest trump dealt' : ''}`;
    $('.trick').setAttribute('aria-label', `May plays ${played}. Pat wins with the ace of ${suit}. ${two === 'self' ? 'May keeps' : 'Pat takes'} the low point.`);
    visibility($('.joker-controls .options-grid'),!classic);
    for (const control of all('input[name=first_joker_high]')) control.disabled = classic;
    visibility($('.no-jokers'),classic);
    visibility($('.jack-row'),!classic);
    visibility($('.pack'),classic);
    $('.jack-row').setAttribute('aria-label', `Off-jack of ${off}, ${jokers}, ten of ${suit} in descending order.`);

    // Six-handed previews
    for (const n of all('.pr-fan-n')) n.textContent = deal;
    visibility($('.pr-deal-controls .options-grid'), !classic);
    for (const control of all('input[name=deal_cards]')) control.disabled = classic;
    visibility($('.no-kitty-lock'), classic);
    $('#pr-teams-fig').setAttribute('aria-label', teams === '3v3'
      ? 'Six chairs in two alternating teams of three: Pat, Jo, and Sam against Ed, May, and Lou.'
      : 'Six chairs in three opposite pairs: Pat with Ed, May with Sam, and Jo with Lou.');
    $('#pr-deal-fig').setAttribute('aria-label', classic
      ? 'Six cards dealt to each of the six chairs, with sixteen cards left face down in the center.'
      : deal === '8'
        ? 'Eight cards dealt to each chair and a six-card face-down kitty in the center for the bidder and partner(s).'
        : 'Nine cards dealt to each of the six chairs with an empty kitty in the center.');

    syncMinBidChoices();
    const maxBid = Number(mode);
    const chips = ['Pass'];
    for (let b = minBid; b <= Math.min(maxBid, minBid + 4); b++) chips.push(String(b));
    if (maxBid > minBid + 4) chips.push('…', String(maxBid));
    if (!classic) chips.push('Moon');
    const chipBox = $('#pr-bid-chips');
    if (chipBox) {
      chipBox.innerHTML = chips.map(ch => {
        const cls = ch === 'Pass' ? 'bid-chip is-pass'
          : ch === String(minBid) ? 'bid-chip is-open'
          : ch === '…' ? 'bid-chip is-dots'
          : 'bid-chip';
        return `<span class="${cls}">${ch}</span>`;
      }).join('');
    }
    setText('#pr-minbid-head', 'Opening bids start at ' + minBid + '.');
    setText('#pr-minbid-copy', classic
      ? 'With four points in the hand, opening at ' + minBid + ' keeps the auction brisk across six seats.'
      : teams === '2v2v2'
        ? 'With three pairs splitting the trump suit, opening at ' + minBid + ' lets a pair bid realistic hands.'
        : 'With three teammates pooling trump, opening at ' + minBid + ' discourages cheap bids and rewards honest hands.');
    $('#pr-minbid-fig').setAttribute('aria-label', 'Opening auction options starting at bid ' + minBid + ' up to ' + maxBid + (classic ? '.' : ' or Shoot the Moon.'));
    setText('#pr-stick-pill', 'Dealer · Bid ' + minBid);
    setText('#pr-stick-head', 'Dealer takes ' + minBid + '.');
    $('#pr-pass-fig').setAttribute('aria-label', stick === 'stick'
      ? 'Five chairs pass, sticking the dealer with the minimum bid of ' + minBid + '.'
      : 'All six chairs pass and the deal moves clockwise to the next dealer.');

    const dealPane = classic ? 'deal-6' : (deal === '8' ? ('deal-8-' + teams) : 'deal-9');
    const active = [
      classic?'low-'+two:two,
      classic?'none':rank,
      win,
      'teams-' + teams,
      dealPane,
      'pass-' + stick,
    ];
    for (const pane of all('.pane[data-when]')) visibility(pane,active.includes(pane.dataset.when));
    scorebook(state);
  }

  function update() {
    const clean = normalizedScore(target.value);
    const valid = scoreValid(clean);
    target.classList.toggle('long', target.value.length > 3);
    target.style.setProperty('--digits', Math.max(1, Math.min(4, target.value.length)));
    setText('.target span', clean === '1' ? 'point' : 'points');
    setText('#pr-message', valid ? '' : 'Enter 1 to 999.');
    target.setAttribute('aria-invalid', String(!valid));
    target.setCustomValidity(valid ? '' : 'Enter 1 to 999.');
    preview(values());
    onChange(seats);
  }

  function syncRadios() {
    for (const input of body.querySelectorAll('input[type=radio]')) {
      input.checked = input.value === String(input.name === 'seats' ? seats : rules[input.name]);
    }
  }

  function restore() {
    for (const key of Object.keys(rules)) delete rules[key];
    Object.assign(rules, saved);
    if (solo) seats = savedSeats;
    customTarget = saved.target_score !== pitchModes[saved.points_mode].target;
    customMinBid = seats === 6 && saved.min_bid !== pitchSixDefaultMinBid(saved.points_mode, saved.six_player_teams);
    customStickDealer = seats === 6 && saved.stick_dealer === false;
    sixStickDealer = seats === 6 ? Boolean(saved.stick_dealer) : true;
    target.value = String(saved.target_score);
    syncMinBidChoices();
    syncRadios();
    update();
  }

  body.prepend(root);
  restore();
  if (readOnly) {
    for (const input of all('input[type=radio]')) {
      input.parentElement.hidden = !input.checked;
      input.remove();
    }
    root.classList.add('read-only');
    target.replaceWith(element('strong', '', String(rules.target_score)));
    for (const group of all('.options-grid')) group.removeAttribute('role');
    $('.play h2').textContent = 'Play to';
  } else {
    target.onfocus = () => target.select();
    target.oninput = () => {
      const value = normalizedScore(target.value);
      if (scoreValid(value)) {
        rules.target_score = Number(value);
        customTarget = true;
      }
      update();
    };
    target.onblur = () => {
      target.value = normalizedScore(target.value) || String(rules.target_score);
      update();
    };
    target.onkeydown = event => {
      if (event.key === 'Enter' && !event.isComposing) {
        event.preventDefault();
        done.click();
      }
    };
    root.onchange = event => {
      const { type, name, value } = event.target;
      if (type !== 'radio') return;
      if (name === 'points_mode') {
        if (!customMinBid && seats === 6) {
          rules.min_bid = pitchSixDefaultMinBid(value, rules.six_player_teams);
        }
        applyPitchMode(rules, value, seats);
        if (!customTarget && scoreValid(target.value)) {
          rules.target_score = pitchModes[value].target;
          target.value = String(rules.target_score);
        }
        syncMinBidChoices();
        syncRadios();
      } else if (name === 'six_player_teams') {
        rules.six_player_teams = value === '2v2v2' ? '2v2v2' : '3v3';
        if (!customMinBid && seats === 6) {
          rules.min_bid = pitchSixDefaultMinBid(rules.points_mode, rules.six_player_teams);
          syncMinBidChoices();
        }
      } else if (name === 'deal_cards') {
        rules.deal_cards = Number(value) === 8 ? 8 : 9;
      } else if (name === 'min_bid') {
        rules.min_bid = Number(value);
        customMinBid = true;
      } else if (name === 'stick_dealer') {
        rules.stick_dealer = value === 'true';
        sixStickDealer = rules.stick_dealer;
        customStickDealer = true;
      } else {
        rules[name] = value === 'true';
      }
      update();
    };
    if (solo) {
      body.prepend(choice('seats', 'Players', [[4, '4-handed'], [5, '5-handed'], [6, '6-handed']], seats, (_, count) => {
        const wasSix = seats === 6;
        seats = count;
        rules.call_partner = count === 5;
        if (count === 6 && !wasSix) {
          rules.stick_dealer = customStickDealer ? sixStickDealer : true;
          if (!customMinBid) rules.min_bid = pitchSixDefaultMinBid(rules.points_mode, rules.six_player_teams);
        } else if (count !== 6 && wasSix) {
          delete rules.stick_dealer;
        }
        applyPitchMode(rules, rules.points_mode, seats);
        syncMinBidChoices();
        syncRadios();
        update();
      }));
    }
  }
  // After clicking a diagram, Escape can be addressed to the page instead of the dialog.
  const dialog = body.closest('dialog');
  function escape(event) {
    if (event.key !== 'Escape' || event.isComposing || event.defaultPrevented || !dialog.open) return;
    if (!dialog.contains(event.target) && event.target !== document.body) return;
    const variations = $('details');
    if (event.repeat || done.disabled) {
      event.preventDefault();
    } else if (hasChanges()) {
      event.preventDefault();
      restore();
    } else if (variations.open) {
      event.preventDefault();
      variations.open = false;
      focusIfKeyboard($('summary'));
    }
  }
  document.addEventListener('keydown', escape);
  dialog.addEventListener('close', () => document.removeEventListener('keydown', escape), { once: true });
  return count => {
    const wasSix = seats === 6;
    seats = count;
    if (!readOnly && count === 6 && !wasSix) {
      rules.stick_dealer = customStickDealer ? sixStickDealer : true;
      if (!customMinBid) rules.min_bid = pitchSixDefaultMinBid(rules.points_mode, rules.six_player_teams);
      applyPitchMode(rules, rules.points_mode, seats);
      syncMinBidChoices();
      syncRadios();
    } else if (!readOnly && count !== 6 && wasSix) {
      delete rules.stick_dealer;
      applyPitchMode(rules, rules.points_mode, seats);
      syncMinBidChoices();
      syncRadios();
    }
    preview(values());
  };
}

export function openRules(options) {
  const { kind, name, rules, seatCount, solo = false, readOnly = false, saveLabel, onSave } = options;
  const title = 'House Rules';
  const { dialog, head, heading, done, body } = sheet('rules-dialog', title);
  const sub = element('small', 'muted');
  heading.append(sub);
  const cancel = element('button', 'plain', 'Cancel');
  cancel.type = 'button';
  cancel.onclick = () => dialog.close();
  const actions = element('div', 'sheet-actions');
  actions.append(cancel, done);
  head.append(actions);
  const error = element('p', 'status-note');
  error.setAttribute('role', 'alert');
  const original = resolveGameRules(kind, rules, seatCount);
  if (kind === 'pitch' && !readOnly && !solo) original.call_partner = true;
  const r = { ...original };
  let seats = seatCount;
  const common = element('div');
  const more = element('details', 'variations');
  const summary = element('summary', '', 'House variations');
  const variations = element('div');
  more.append(summary, variations);
  body.append(common, more, error);
  body.addEventListener('input', refresh);
  const opened = JSON.stringify(original);

  function hasChanges() {
    return !readOnly && (opened !== JSON.stringify(r) || (solo && seats !== seatCount) || !!body.querySelector('input:invalid'));
  }

  function refresh() {
    const game = name;
    sub.textContent = [kind === 'pitch' ? [pitchName(r), game].filter(Boolean).join(' ') : game,
      seats > 1 ? seats + ' players' : null].filter(Boolean).join(' · ');
    const canSave = hasChanges();
    cancel.hidden = !canSave;
    done.className = canSave ? 'btn primary' : 'plain';
    done.textContent = !canSave ? 'Done' : saveLabel || 'Save';
  }
  done.onclick = async () => {
    const invalid = body.querySelector('input:invalid');
    if (invalid) return invalid.reportValidity();
    if (cancel.hidden) return dialog.close();
    done.disabled = true;
    error.textContent = '';
    try {
      const toSave = { ...r };
      if (kind === 'pitch' && seats !== 6) delete toSave.stick_dealer;
      const accepted = await onSave(toSave, seats);
      if (accepted !== false) dialog.close();
    } catch (err) {
      error.textContent = err.message;
      error.scrollIntoView({ block: 'nearest' });
    } finally { done.disabled = false; }
  };

  let nertsPilePreview = null;
  let nertsFlipPreview = null;

  function change(key, value) {
    r[key] = value;
    if (key === 'nerts_pile_size') nertsPilePreview?.updatePile?.(value);
    if (key === 'flip_count') nertsFlipPreview?.updateFlip?.(value);
    if (
      ['auto_challenge_all_words', 'scoring_mode', 'extra_high_value_tiles', 'manual_count_aloud', 'draw_on_knock'].includes(key)
      || (kind === 'cribbage' && key === 'target_score')
    ) {
      const pos = body.scrollTop;
      draw();
      focusIfKeyboard(body.querySelector(`[name="${key}"][value="${value}"]`) || body.querySelector(`[name="${key}"]`), { preventScroll: true });
      body.scrollTop = pos;
    }
    refresh();
  }
  function field(parent, key, label, options, detail, illustration) {
    const current = r[key];
    const group = element('div', 'rule');
    if (readOnly) {
      const row = element('div', 'sheet-row');
      const description = options?.find?.(([v]) => v === current)?.[1] ?? (typeof current === 'boolean' ? (current ? 'Yes' : 'No') : current);
      row.append(element('span', '', label), element('strong', '', description));
      group.append(row);
    } else if (Array.isArray(options)) group.append(choice(key, label, options, current, change));
    else if (options) group.append(stepper(key, label, current, options.min, options.max, change));
    else group.append(toggle(key, label, current, change));
    if (illustration) group.append(illustration);
    if (detail) group.append(element('p', 'rule-note', detail));
    parent.append(group);
  }

  function draw() {
    common.replaceChildren();
    variations.replaceChildren();
    const everyday = (...args) => field(common, ...args);
    const variation = (...args) => field(variations, ...args);
    switch (kind) {
      case 'tiles':
        everyday('auto_challenge_all_words', 'Look up words', [[true, 'Every play'], [false, 'On challenge']]);
        if (!r.auto_challenge_all_words) everyday('free_challenges', 'Failed challenge', [[true, 'No penalty'], [false, 'Lose a turn']]);
        variation('extra_high_value_tiles', 'Extra Q, Z & X tiles in the bag',
          [[0, 'None'], [1, '1 of each'], [2, '2 of each'], ...(r.extra_high_value_tiles > 2 ? [[r.extra_high_value_tiles, r.extra_high_value_tiles + ' of each']] : [])],
          r.extra_high_value_tiles > 0 ? null : 'Standard 100-tile bag (one Q, one Z and one X).',
          r.extra_high_value_tiles > 0 ? bag(r.extra_high_value_tiles) : null);
        variation('manual_count_aloud', 'Score sheet', [[false, 'Automatic'], [true, 'Write by hand']],
          r.manual_count_aloud
            ? 'Count the tiles out loud and write or correct any running total on the shared sheet. Leftover tiles are tallied at the end.'
            : 'The table totals each play and writes the running score on the sheet.',
          r.manual_count_aloud ? tally() : null);
        break;
      case 'cribbage':
        everyday('target_score', 'Board', [[121, '121 holes'], [61, '61 holes']], null, cribBoardExample(r.target_score));
        everyday('scoring_mode', 'Show', [['verified_auto', 'Automatic'], ['count_aloud', 'Count aloud']],
          null, cribScoringExample(r.scoring_mode === 'count_aloud'));
        variation('enable_skunk_tracking', 'Track skunks and double skunks');
        break;
      case 'bridge':
        everyday('scoring_mode', 'Scoring', [['chicago', 'Chicago'], ['rubber', 'Rubber']],
          null, bridgeScoringExample(r.scoring_mode === 'rubber'));
        if (!solo) variation('allow_undo_agreement', 'Table-agreed takebacks', null,
          'All four players must agree to take back the last bid or card.');
        break;
      case 'rolling_green':
        everyday('deck_count', 'Decks in the ring', { min: 4, max: 8 });
        everyday(
          'draw_on_knock',
          'After you knock',
          [[false, 'You’re done'], [true, 'Draw and discard']],
          null,
          rgKnockExample(Boolean(r.draw_on_knock)),
        );
        variation('include_jokers', 'Include jokers', null, 'Jokers are always wild alongside the round’s rank.');
        break;
      case 'nerts':
        nertsPilePreview = nertsPileExample(r.nerts_pile_size);
        nertsFlipPreview = nertsFlipExample(r.flip_count);
        everyday('nerts_pile_size', 'Nerts pile', { min: 1, max: 47 }, null, nertsPilePreview);
        everyday('target_score', 'Play to', { min: 1, max: 999 });
        variation('flip_count', 'Turn over', { min: 1, max: 3 }, null, nertsFlipPreview);
        break;
    }
    more.hidden = !variations.childElementCount;
    refresh();
  }
  let updateExample;
  if (kind === 'pitch') {
    dialog.classList.add('pitch-rules');
    common.remove();
    more.remove();
    updateExample = pitchSettings({
      body, head, done, hasChanges, rules: r, readOnly, solo, seats,
      trump: Object.hasOwn(options, 'trump') ? options.trump ?? null : undefined,
      onChange(count) { seats = count; refresh(); },
    });
  } else {
    const headArt = element('span', 'rules-head-art');
    headArt.setAttribute('aria-hidden', 'true');
    headArt.append(gamePiece(kind, r));
    head.prepend(headArt);
    draw();
  }
  dialog.updateSeatCount = count => {
    if (count === seats || solo) return;
    seats = count;
    updateExample?.(count);
    refresh();
  };
  dialog.showModal();
  return dialog;
}

// The same footprint holds a glimpse of each game's pieces on the shelf.
export function gamePiece(kind, rules) {
  const piece = element('span', 'game-piece');
  piece.setAttribute('aria-hidden', 'true');
  if (kind === 'pitch' || kind === 'nerts') {
    piece.classList.add('house-fan');
    piece.innerHTML = kind === 'pitch' ? pitchFan(rules || {}) :
      [0, 1, 2].map(i => `<span style="--tilt:${(i - 1)*18}deg">${nertsBack(i)}</span>`).join('');
    return piece;
  }
  let art = '';
  if (kind === 'bridge') {
    piece.classList.add('shelf-fan');
    const cards = [['ace','spades'], ['king','clubs'], ['queen','hearts'], ['jack','diamonds']];
    cards.forEach(([rank, suit], i, fan) => {
      piece.insertAdjacentHTML('beforeend', face({ face: { rank, suit } }));
      const offset = i - (fan.length - 1) / 2;
      const card = piece.lastElementChild;
      card.style.left = 30 + offset * 17 + '%';
      card.style.top = 10 + Math.abs(offset) * 5 + '%';
      card.style.rotate = offset * 13 + 'deg';
    });
    return piece;
  } else if (kind === 'tiles') {
    art = '<g transform="translate(1 3) scale(.48)">' + tile('C',3,30,57,-8) + tile('A',1,76,56) + tile('T',1,122,56,8) + '</g>';
  } else if (kind === 'cribbage') {
    art = '<g transform="translate(4 21) rotate(-8 34 12)"><rect y="3" width="68" height="26" rx="4" fill="#8b4427"/><rect width="68" height="26" rx="4" fill="#eab67e"/>';
    for (let i = 0; i < 10; i++) for (const y of [7, 18]) {
      art += `<circle cx="${6 + 6*i + (i >= 5 ? 3 : 0)}" cy="${y}" r="1.7" fill="#7d4829"/>`;
    }
    art += '<path d="M24 7l-2-16m-4 16L16-9" stroke="#1d4d74" stroke-width="4"/><path d="M45 18 43 2m8 16L49 2" stroke="#ae313b" stroke-width="4"/></g>';
  } else if (kind === 'rolling_green') {
    for (let i = 0; i < 10; i++) {
      art += `<g transform="rotate(${36*i} 38 30) translate(36 4) scale(.134)">${shortPrint}</g>`;
    }
  }
  piece.innerHTML = `<svg viewBox="0 0 76 60" stroke-linecap="round" class="raised-art">${art}</svg>`;
  return piece;
}
