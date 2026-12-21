import { choice, element, sheet, toggle } from './settings.js';

const defaults = {
  pitch: {
    points_mode: 'thirteen', target_score: 52, call_partner: true, trump_only: true,
    first_joker_high: true, allow_call_joker: false, low_to_captor: false,
    must_bid_to_win: true, auto_discard: true, enable_cut_ritual: false,
  },
  tiles: { auto_challenge_all_words: true, free_challenges: true, extra_high_value_tiles: 0, manual_count_aloud: false },
  cribbage: { target_score: 121, scoring_mode: 'verified_auto', enable_skunk_tracking: true },
  bridge: { scoring_mode: 'chicago', allow_undo_agreement: false },
  rolling_green: { deck_count: 4, hand_size: 7, include_jokers: true },
  nerts: { nerts_pile_size: 13, target_score: 100, flip_count: 3 },
};

export function resolveGameRules(kind, saved, seatCount) {
  const rules = { ...defaults[kind] };
  for (const [name, value] of Object.entries(saved || {})) {
    if (value != null) rules[name] = value;
  }
  if (kind === 'pitch') {
    if (seatCount != null) rules.call_partner = seatCount === 5;
    rules.allow_call_joker = false;
    rules.enable_cut_ritual = false;
  }
  return rules;
}

function pitchName(r) {
  return ({ ten: '10-point', three: r.award_game_point ? '4-point' : '3-point' })[r.points_mode] || '13-point';
}

export function summarizeRules(kind, saved, seats) {
  const r = resolveGameRules(kind, saved);
  const join = (...parts) => parts.filter(Boolean).join(' · ');
  switch (kind) {
    case 'pitch':
      return join(pitchName(r) + ' to ' + r.target_score,
        r.low_to_captor ? 'Trick winner takes low' : 'Two takes itself',
        r.points_mode !== 'three' && (r.first_joker_high ? 'Equal jokers' : 'High & low jokers'),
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
      return join(r.deck_count + ' decks ' + (r.include_jokers ? 'with jokers' : 'without jokers'), r.hand_size + ' cards each');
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
  const plus = element('button', '', '+');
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

export function openRules({ kind, name, rules, seatCount, solo = false, readOnly = false, saveLabel, onSave }) {
  const { dialog, head, heading, done, body } = sheet('rules-dialog', 'House Rules');
  const sub = element('small', 'muted');
  heading.append(sub);
  const cancel = element('button', 'plain', 'Cancel');
  cancel.onclick = () => dialog.close();
  const actions = element('div', 'sheet-actions');
  actions.append(cancel, done);
  head.append(actions);
  const error = element('p', 'status-note');
  error.setAttribute('role', 'alert');
  const original = resolveGameRules(kind, rules);
  if (kind === 'pitch' && !readOnly && !solo) original.call_partner = true;
  let r = { ...original };
  let seats = seatCount;
  const common = element('div');
  const more = element('details', 'variations');
  const summary = element('summary', '', 'House variations');
  const variations = element('div');
  more.append(summary, variations);
  body.append(common, more, error);
  body.addEventListener('input', refresh);
  const opened = JSON.stringify(original);

  function refresh() {
    sub.textContent = [kind === 'pitch' ? pitchName(r) + ' ' + name : name,
      seats > 1 ? seats + ' players' : null].filter(Boolean).join(' · ');
    const dirty = !readOnly && (opened !== JSON.stringify(r) || (solo && seats !== seatCount) || body.querySelector('input:invalid'));
    cancel.hidden = !dirty;
    done.className = dirty ? 'btn primary' : 'plain';
    done.textContent = !dirty ? 'Done' : saveLabel || (solo ? (kind === 'tiles' ? 'Start again' : 'Deal again') : 'Save');
  }
  done.onclick = async () => {
    const invalid = body.querySelector('input:invalid');
    if (invalid) return invalid.reportValidity();
    if (cancel.hidden) return dialog.close();
    done.disabled = true;
    error.textContent = '';
    try {
      const accepted = await onSave({ ...r }, seats);
      if (accepted !== false) dialog.close();
    } catch (err) {
      error.textContent = err.message;
      error.scrollIntoView({ block: 'nearest' });
    } finally { done.disabled = false; }
  };

  function change(key, value) {
    if (key === 'seats') {
      seats = value;
      r.call_partner = seats === 5;
    } else {
      r[key] = value;
    }
    if (kind === 'pitch') {
      r.allow_call_joker = false;
      r.enable_cut_ritual = false;
    }
    if (['seats', 'points_mode', 'first_joker_high', 'auto_challenge_all_words', 'scoring_mode', 'must_bid_to_win', 'extra_high_value_tiles', 'manual_count_aloud'].includes(key)) {
      const pos = body.scrollTop;
      draw();
      (body.querySelector(`[name="${key}"][value="${value}"]`) || body.querySelector(`[name="${key}"]`))?.focus({ preventScroll: true });
      body.scrollTop = pos;
    }
    refresh();
  }
  function field(parent, key, label, options, detail, illustration) {
    const current = key === 'seats' ? seats : r[key];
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
      case 'pitch':
        if (solo && !readOnly) everyday('seats', 'Players', [[4, '4-handed'], [5, '5-handed']]);
        everyday('target_score', 'Play to', { min: 1, max: 999 });
        everyday('points_mode', 'Points per hand', [
          ['thirteen', '13-point'],
          ['ten', '10-point'],
          ...(r.points_mode === 'three' ? [['three', r.award_game_point ? '4-point' : '3-point']] : []),
        ]);
        everyday('low_to_captor', 'Two of trump', [[false, 'Two takes itself'], [true, 'Trick winner']]);
        if (r.points_mode !== 'three') variation('first_joker_high', 'Jokers', [[true, 'Equal'], [false, 'High & low']],
          r.first_joker_high
            ? 'First joker played wins. Both rank equally between the off-jack and ten.'
            : 'High always beats low. The color joker ranks above the black-and-white joker between off-jack and ten.');
        variation('must_bid_to_win', 'Winning', [[true, 'Bid to win'], [false, 'First to target']],
          r.must_bid_to_win
            ? 'You must bid to win. Scores can pass the target on defense — only a made bid ends the game.'
            : 'First to target wins. Whoever reaches the target wins right away, even without bidding.');
        break;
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
        everyday('target_score', 'Board', [[121, '121 holes'], [61, '61 holes']]);
        everyday('scoring_mode', 'Show', [['verified_auto', 'Automatic'], ['count_aloud', 'Count aloud']],
          r.scoring_mode === 'count_aloud' ? 'Muggins applies. Miss two points in your count and an opponent can claim those two.' : null);
        variation('enable_skunk_tracking', 'Track skunks and double skunks');
        break;
      case 'bridge':
        everyday('scoring_mode', 'Scoring', [['chicago', 'Chicago'], ['rubber', 'Rubber']]);
        if (!solo) variation('allow_undo_agreement', 'Table-agreed takebacks', null,
          'All four players must agree to take back the last bid or card.');
        break;
      case 'rolling_green':
        everyday('deck_count', 'Decks in the circle', { min: 4, max: 8 });
        everyday('hand_size', 'Cards per hand', { min: 1, max: 13 });
        variation('include_jokers', 'Include jokers in each deck');
        break;
      case 'nerts':
        everyday('target_score', 'Play to', { min: 1, max: 999 });
        everyday('nerts_pile_size', 'Nerts pile', { min: 1, max: 47 });
        variation('flip_count', 'Turn over', { min: 1, max: 3 });
        break;
    }
    more.hidden = !variations.childElementCount;
    refresh();
  }
  dialog.updateSeatCount = count => {
    if (count === seats || solo) return;
    seats = count;
    draw();
  };
  draw();
  dialog.showModal();
  return dialog;
}

// The same footprint holds a glimpse of each game's pieces on the shelf.
export function gamePiece(kind) {
  const piece = element('span', 'game-piece');
  piece.setAttribute('aria-hidden', 'true');
  const cards = {
    pitch: ['3♥', 'J♦', 'A♥'], nerts: ['A♣', '2♣', '3♣'], bridge: ['A♠', 'K♥', 'Q♣', 'J♦'],
  };
  let art = '';
  if (kind === 'tiles') {
    art = '<g transform="translate(1 3) scale(.48)">' + tile('C',3,30,57,-8) + tile('A',1,76,56) + tile('T',1,122,56,8) + '</g>';
  } else if (kind === 'cribbage') {
    art = '<g transform="translate(4 21) rotate(-8 34 12)"><rect y="3" width="68" height="26" rx="4" fill="#8b4427"/><rect width="68" height="26" rx="4" fill="#eab67e"/>';
    for (let i = 0; i < 10; i++) for (const y of [7, 18]) {
      art += `<circle cx="${6 + 6*i + (i >= 5 ? 3 : 0)}" cy="${y}" r="1.7" fill="#7d4829"/>`;
    }
    art += '<path d="M24 7l-2-16m-4 16L16-9" stroke="#1d4d74" stroke-width="4"/><path d="M45 18 43 2m8 16L49 2" stroke="#ae313b" stroke-width="4"/></g>';
  } else if (kind === 'rolling_green') {
    for (let i = 0; i < 10; i++) {
      art += `<rect transform="rotate(${36*i} 38 30)" x="36" y="4" width="15" height="21" rx="2" stroke="#fff8e9" fill="${i%2 ? '#98364a' : '#335d80'}"/>`;
    }
  } else {
    const fan = cards[kind] || [];
    fan.forEach(([rank, suit], i) => {
      const p = i - (fan.length - 1) / 2;
      art += `<g transform="translate(${38+p*12} ${28+Math.abs(p)*3}) rotate(${13*p})">
        <rect x="-14" y="-20" width="28" height="40" rx="3" fill="#fffaf1" stroke="#c6bcac"/>
        <g font-size="11" font-weight="700" fill="${'♥♦'.includes(suit) ? '#b2253c' : '#162723'}"><text x="-12" y="-9">${rank}</text><text x="-12" y="1">${suit}</text>
        <text x="-3" y="15" font-size="15">${suit}</text></g></g>`;
    });
  }
  piece.innerHTML = `<svg viewBox="0 0 76 60" stroke-linecap="round" class="raised-art">${art}</svg>`;
  return piece;
}
