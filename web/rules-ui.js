// Three-tier progressive disclosure for Family Card House game rules.
// Tier 1: Zero-config deal strip (one-line summary of saved house rules + Deal button).
// Tier 2: Common house choices (2-4 affirmative choices tucked in a calm House rules drawer).
// Tier 3: Contextual / subtle-but-well-explained variants shown only when applicable, paired
//         with an inline visual illustrating what changes at the real table.

const JESTER_HAT_SVG = `<svg class="ru-jester" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M6.8 16.5C6.4 12.1 5.4 11.4 4.3 12.6C3.7 7.6 7.6 6.4 9.4 10.9C9.7 7.9 10.7 6.0 12.0 5.4C13.3 6.0 14.3 7.9 14.6 10.9C16.4 6.4 20.3 7.6 19.7 12.6C18.6 11.4 17.6 12.1 17.2 16.5Q12.0 15.1 6.8 16.5Z"/><path fill="currentColor" d="M6.0 18.5Q12.0 16.9 18.0 18.5L17.5 21.0Q12.0 19.5 6.5 21.0Z"/><circle cx="3.1" cy="14.1" r="1.65" fill="currentColor"/><circle cx="12.0" cy="3.5" r="1.7" fill="currentColor"/><circle cx="20.9" cy="14.1" r="1.65" fill="currentColor"/></svg>`;

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function renderCallJokerDiagram(active) {
  return `
    <div class="ru-visual ru-visual-joker${active ? ' is-active' : ''}" aria-hidden="true">
      <div class="ru-joker-scene">
        <div class="ru-mini-seat is-bidder">
          <span class="ru-mini-tag">Bidder</span>
          <span class="ru-mini-bubble">"Call a Joker"</span>
        </div>
        <div class="ru-joker-fork">
          <div class="ru-mini-card">
            <span class="ru-mini-corner">${JESTER_HAT_SVG}</span>
            <span class="ru-mini-who">Seat B</span>
          </div>
          <span class="ru-eq-badge">=</span>
          <div class="ru-mini-card">
            <span class="ru-mini-corner">${JESTER_HAT_SVG}</span>
            <span class="ru-mini-who">Seat D</span>
          </div>
        </div>
      </div>
      <div class="ru-dilemma-paths">
        <div class="ru-path is-join">
          <strong>Strong bid</strong>
          <span>Both race to drop their Joker first and join the bidder</span>
        </div>
        <div class="ru-path is-dodge">
          <strong>Risky bid</strong>
          <span>Both hold back to stick the other player with a set</span>
        </div>
      </div>
    </div>
  `;
}

function renderExtraTilesDiagram(count) {
  const n = Number(count) || 0;
  const sets = n === 0
    ? '<span class="ru-bag-note">Standard tile bag — no extra heavy letters</span>'
    : Array.from({ length: n }, (_, idx) => `
        <span class="ru-tile-group" title="Extra set ${idx + 1}">
          <span class="ru-scrabble-tile"><b>Q</b><i>10</i></span>
          <span class="ru-scrabble-tile"><b>Z</b><i>10</i></span>
          <span class="ru-scrabble-tile"><b>X</b><i>8</i></span>
        </span>
      `).join('<span class="ru-plus">+</span>');
  return `
    <div class="ru-visual ru-visual-tiles${n > 0 ? ' is-active' : ''}" aria-hidden="true">
      <div class="ru-tile-bag-row">
        <span class="ru-bag-pill">Bag</span>
        <span class="ru-plus">${n > 0 ? '+' : '·'}</span>
        <div class="ru-tile-tray">${sets}</div>
      </div>
      <div class="ru-visual-caption">
        ${n === 0
          ? 'Standard letter counts. Add +1 or +2 sets of Q, Z, and X when you want more high-point plays in the bag.'
          : `Adds ${n} extra Q, ${n} extra Z, and ${n} extra X (${n * 3} high-value tiles) shuffled straight into the bag.`}
      </div>
    </div>
  `;
}

function renderCountAloudDiagram(active) {
  return `
    <div class="ru-visual ru-visual-aloud${active ? ' is-active' : ''}" aria-hidden="true">
      <div class="ru-aloud-split">
        <div class="ru-aloud-left">
          <div class="ru-aloud-board">
            <span class="ru-board-sq"></span>
            <span class="ru-board-sq is-tw">3W</span>
            <span class="ru-board-sq"></span>
            <span class="ru-board-sq has-tile"><span class="ru-scrabble-tile sm"><b>Q</b><i>10</i></span></span>
            <span class="ru-board-sq has-tile is-tw"><span class="ru-mod-pip">3W</span><span class="ru-scrabble-tile sm"><b>I</b><i>1</i></span></span>
            <span class="ru-board-sq has-tile"><span class="ru-scrabble-tile sm"><b>S</b><i>1</i></span></span>
          </div>
          <span class="ru-aloud-call">"12 × 3W = 36"</span>
        </div>
        <span class="ru-aloud-arrow">→</span>
        <div class="ru-aloud-pad">
          <div class="ru-pad-cols">
            <div>
              <span class="ru-pad-head">Dad</span>
              <span class="ru-pad-num is-crossed">118</span>
              <span class="ru-pad-num is-fresh">154</span>
            </div>
            <div>
              <span class="ru-pad-head">You</span>
              <span class="ru-pad-num is-crossed">126</span>
              <span class="ru-pad-num">142</span>
            </div>
          </div>
        </div>
      </div>
      <div class="ru-visual-caption">
        ${active
          ? 'Auto-scoring steps aside. Tile values and square modifiers stay readable so either player can count aloud and write the running total onto the shared paper pad.'
          : 'By default the board totals each word automatically. Turn this on to count aloud from the tiles and write totals on the shared paper pad yourselves.'}
      </div>
    </div>
  `;
}

export const GAME_RULE_SPECS = {
  pitch: {
    defaults: {
      points_mode: 'thirteen',
      target_score: 52,
      call_partner: true,
      trump_only: true,
      first_joker_high: true,
      allow_call_joker: false,
      low_to_captor: false,
      must_bid_to_win: true,
      auto_discard: true,
      enable_cut_ritual: false,
    },
    summarize(rules, ctx = {}) {
      const seats = ctx.seatCount || 5;
      const modeMap = { thirteen: '13-point (54 cards)', ten: '10-point', three: '3-point' };
      const parts = [
        modeMap[rules.points_mode] || '13-point (54 cards)',
        `To ${rules.target_score ?? 52}`,
        rules.low_to_captor ? 'Low goes to trick winner' : 'Two takes itself',
        rules.first_joker_high ? 'Equal jokers' : 'High & Low jokers',
      ];
      if (seats === 5 && rules.first_joker_high && rules.allow_call_joker) {
        parts.push('Joker callable');
      }
      return parts.join(' · ');
    },
    common: [
      {
        key: 'points_mode',
        label: 'Pitch tradition',
        type: 'segmented',
        default: 'thirteen',
        options: [
          ['thirteen', '13-point'],
          ['ten', '10-point'],
          ['three', '3-point'],
        ],
      },
      {
        key: 'target_score',
        label: 'Play to',
        type: 'segmented_number',
        default: 52,
        min: 11,
        max: 100,
        presets: [32, 52, 62],
      },
      {
        key: 'low_to_captor',
        label: 'Who gets the 2 of trump',
        type: 'segmented_bool',
        default: false,
        options: [
          [false, 'Two takes itself'],
          [true, 'Trick winner'],
        ],
      },
    ],
    variations: [
      {
        key: 'allow_call_joker',
        label: 'Allow calling a Joker as partner',
        badge: '5-handed only',
        type: 'toggle',
        default: false,
        when: (rules, ctx = {}) => {
          const seats = ctx.seatCount;
          const fiveHanded = seats === undefined || seats === null || seats === 5;
          return fiveHanded && Boolean(rules.call_partner) && Boolean(rules.first_joker_high) && rules.points_mode !== 'three';
        },
        blurb: 'Off by default. Equal jokers do not name one player — turning this on turns both joker holders into free agents deciding whether to race onto a strong bidder or dodge a set.',
        renderVisual: (val) => renderCallJokerDiagram(Boolean(val)),
      },
      {
        key: 'first_joker_high',
        label: 'Joker ranking',
        type: 'segmented_bool',
        default: true,
        when: (rules) => rules.points_mode !== 'three',
        options: [
          [true, 'Equal (first played wins)'],
          [false, 'High & Low'],
        ],
        blurb: 'In this house both jokers rank evenly between Off-Jack and Ten, and the first one played takes the second.',
      },
      {
        key: 'must_bid_to_win',
        label: 'Winning the game',
        type: 'segmented_bool',
        default: true,
        options: [
          [true, 'Must bid & make it'],
          [false, 'First to target'],
        ],
        blurb: 'With "Must bid & make it", scores keep climbing honestly past 52, and only the bidder who put a bid on the line can win.',
      },
      {
        key: 'enable_cut_ritual',
        label: 'Offer the cut before each deal',
        type: 'toggle',
        default: false,
        blurb: 'Pauses briefly before dealing so the player to the dealer’s right can cut the deck.',
      },
    ],
  },

  tiles: {
    defaults: {
      auto_challenge_all_words: true,
      free_challenges: true,
      extra_high_value_tiles: 0,
      manual_count_aloud: false,
    },
    summarize(rules) {
      const parts = [
        rules.auto_challenge_all_words
          ? 'Every word looked up together'
          : (rules.free_challenges ? 'Challenge by hand · Free challenges' : 'Challenge by hand · Penalty on wrong challenge'),
      ];
      const extra = Number(rules.extra_high_value_tiles) || 0;
      if (extra > 0) parts.push(`+${extra} Q, Z, X`);
      if (rules.manual_count_aloud) parts.push('Count scores aloud');
      return parts.join(' · ');
    },
    common: [
      {
        key: 'auto_challenge_all_words',
        label: 'Word lookup',
        type: 'segmented_bool',
        default: true,
        options: [
          [true, 'Look up every word for both'],
          [false, 'Only when challenged'],
        ],
      },
      {
        key: 'free_challenges',
        label: 'Challenge rule',
        type: 'segmented_bool',
        default: true,
        when: (rules) => !rules.auto_challenge_all_words,
        options: [
          [true, 'Free challenge (wrong word loses turn)'],
          [false, 'Penalty on wrong challenge'],
        ],
      },
    ],
    variations: [
      {
        key: 'extra_high_value_tiles',
        label: 'Extra Q, Z & X tiles in the bag',
        badge: 'House bag',
        type: 'segmented_number',
        default: 0,
        presets: [0, 1, 2],
        presetLabels: { 0: 'Standard bag', 1: '+1 Q, Z, X', 2: '+2 Q, Z, X' },
        blurb: 'Drop extra high-point letter tiles into the bag without changing the rest of the board.',
        renderVisual: (val) => renderExtraTilesDiagram(val),
      },
      {
        key: 'manual_count_aloud',
        label: 'Count scores aloud on the shared pad',
        badge: 'Board ritual',
        previewOnly: true,
        type: 'toggle',
        default: false,
        blurb: 'Keep tile values and square multipliers crisp so players count each word out loud and write the running total onto the shared crossed-out paper pad.',
        renderVisual: (val) => renderCountAloudDiagram(Boolean(val)),
      },
    ],
  },

  nerts: {
    defaults: {
      nerts_pile_size: 13,
      target_score: 100,
      flip_count: 3,
    },
    summarize(rules) {
      return `${rules.nerts_pile_size ?? 13}-card Nerts pile · Flip ${rules.flip_count ?? 3} · To ${rules.target_score ?? 100}`;
    },
    common: [
      {
        key: 'nerts_pile_size',
        label: 'Nerts pile',
        type: 'segmented_number',
        default: 13,
        presets: [13, 10],
        presetLabels: { 13: '13 cards (classic)', 10: '10 cards (faster)' },
      },
      {
        key: 'target_score',
        label: 'Play to',
        type: 'segmented_number',
        default: 100,
        min: 25,
        max: 250,
        presets: [50, 100, 150],
      },
    ],
    variations: [
      {
        key: 'flip_count',
        label: 'Stock flip count',
        type: 'segmented_number',
        default: 3,
        presets: [3, 1],
        presetLabels: { 3: 'Flip 3 (classic)', 1: 'Flip 1 (gentler)' },
        blurb: 'Flipping 1 card at a time keeps mixed-age tables moving when someone is learning Nerts.',
      },
    ],
  },

  rolling_green: {
    defaults: {
      deck_count: 4,
      hand_size: 7,
      include_jokers: true,
    },
    summarize(rules) {
      return `${rules.deck_count ?? 4} decks in the green circle · ${rules.hand_size ?? 7}-card hands`;
    },
    common: [
      {
        key: 'deck_count',
        label: 'Decks in the green circle',
        type: 'segmented_number',
        default: 4,
        presets: [4, 5, 6, 8],
        presetLabels: { 4: '4 decks', 5: '5 decks', 6: '6 decks', 8: '8 decks' },
      },
      {
        key: 'hand_size',
        label: 'Cards per hand',
        type: 'segmented_number',
        default: 7,
        min: 4,
        max: 13,
        presets: [5, 7, 9],
      },
    ],
    variations: [
      {
        key: 'include_jokers',
        label: 'Include jokers in each deck',
        type: 'toggle',
        default: true,
        blurb: '54 cards per deck with jokers, or 52-card decks without them.',
      },
    ],
  },

  cribbage: {
    defaults: {
      target_score: 121,
      scoring_mode: 'verified_auto',
      enable_skunk_tracking: true,
    },
    summarize(rules) {
      const mode = rules.scoring_mode === 'count_aloud' ? 'Count aloud (Muggins)' : 'Automatic count';
      return `${rules.target_score ?? 121} holes · ${mode}`;
    },
    common: [
      {
        key: 'target_score',
        label: 'Board length',
        type: 'segmented_number',
        default: 121,
        presets: [121, 61],
        presetLabels: { 121: '121 holes (full)', 61: '61 holes (short)' },
      },
      {
        key: 'scoring_mode',
        label: 'Hand counting',
        type: 'segmented',
        default: 'verified_auto',
        options: [
          ['verified_auto', 'Automatic with breakdown'],
          ['count_aloud', 'Count aloud (Muggins)'],
        ],
      },
    ],
    variations: [
      {
        key: 'enable_skunk_tracking',
        label: 'Track skunks & double skunks',
        type: 'toggle',
        default: true,
        blurb: 'Marks a skunk when a player wins before the opponent passes 90 (or double skunk before 60).',
      },
    ],
  },

  bridge: {
    defaults: {
      scoring_mode: 'chicago',
      allow_undo_agreement: false,
    },
    summarize(rules) {
      const mode = rules.scoring_mode === 'rubber' ? 'Rubber Bridge' : 'Chicago (4-deal)';
      return rules.allow_undo_agreement ? `${mode} · Table-agreed takebacks` : mode;
    },
    common: [
      {
        key: 'scoring_mode',
        label: 'Scoring',
        type: 'segmented',
        default: 'chicago',
        options: [
          ['chicago', 'Chicago (4-deal)'],
          ['rubber', 'Rubber Bridge'],
        ],
      },
    ],
    variations: [
      {
        key: 'allow_undo_agreement',
        label: 'Allow table-agreed takebacks',
        badge: 'Friendly table',
        type: 'toggle',
        default: false,
        blurb: 'Off by default (cards played stay played). When enabled, a player can ask all four seats to agree before rewinding a misclick.',
      },
    ],
  },
};

export function resolveGameRules(kind, saved = {}) {
  const spec = GAME_RULE_SPECS[kind];
  if (!spec) return { ...(saved || {}) };
  const merged = { ...spec.defaults };
  for (const [k, v] of Object.entries(saved || {})) {
    if (v !== undefined && v !== null) merged[k] = v;
  }
  return merged;
}

function renderControl(field, currentVal, isHost, onChange) {
  const wrap = document.createElement('div');
  wrap.className = 'ru-field';

  const label = document.createElement('div');
  label.className = 'ru-field-label';
  label.textContent = field.label;
  if (field.badge) {
    const badge = document.createElement('span');
    badge.className = 'ru-context-badge';
    badge.textContent = field.badge;
    label.append(' ', badge);
  }
  wrap.append(label);

  if (field.type === 'segmented' || field.type === 'segmented_bool') {
    const seg = document.createElement('div');
    seg.className = 'ru-segmented';
    seg.setAttribute('role', 'radiogroup');
    seg.setAttribute('aria-label', field.label);
    for (const [optVal, optLabel] of field.options) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'ru-seg-btn';
      const selected = currentVal === optVal;
      btn.classList.toggle('is-selected', selected);
      btn.setAttribute('aria-checked', String(selected));
      btn.setAttribute('role', 'radio');
      btn.disabled = !isHost;
      btn.textContent = optLabel;
      btn.onclick = () => onChange(field.key, optVal);
      seg.append(btn);
    }
    wrap.append(seg);
  } else if (field.type === 'segmented_number') {
    const row = document.createElement('div');
    row.className = 'ru-segmented-row';

    const seg = document.createElement('div');
    seg.className = 'ru-segmented';
    seg.setAttribute('role', 'radiogroup');
    seg.setAttribute('aria-label', field.label);
    for (const preset of field.presets || []) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'ru-seg-btn';
      const selected = Number(currentVal) === Number(preset);
      btn.classList.toggle('is-selected', selected);
      btn.setAttribute('aria-checked', String(selected));
      btn.setAttribute('role', 'radio');
      btn.disabled = !isHost;
      btn.textContent = field.presetLabels?.[preset] || String(preset);
      btn.onclick = () => onChange(field.key, Number(preset));
      seg.append(btn);
    }
    row.append(seg);

    if (field.min !== undefined && field.max !== undefined) {
      const custom = document.createElement('input');
      custom.type = 'number';
      custom.className = 'ru-custom-num';
      custom.min = String(field.min);
      custom.max = String(field.max);
      custom.value = String(currentVal ?? field.default);
      custom.disabled = !isHost;
      custom.setAttribute('aria-label', `${field.label} custom value`);
      custom.onchange = () => {
        const clamped = Math.max(field.min, Math.min(field.max, Number(custom.value) || field.default));
        onChange(field.key, clamped);
      };
      row.append(custom);
    }
    wrap.append(row);
  } else if (field.type === 'toggle') {
    const row = document.createElement('label');
    row.className = 'ru-toggle-row';
    const input = document.createElement('input');
    input.type = 'checkbox';
    input.checked = Boolean(currentVal);
    input.disabled = !isHost;
    input.onchange = () => onChange(field.key, input.checked);
    const pill = document.createElement('span');
    pill.className = 'ru-switch';
    const stateTxt = document.createElement('span');
    stateTxt.className = 'ru-toggle-state';
    stateTxt.textContent = input.checked ? 'On' : 'Off (default)';
    row.append(input, pill, stateTxt);
    wrap.append(row);
  }

  if (field.blurb) {
    const p = document.createElement('p');
    p.className = 'ru-blurb';
    p.textContent = field.blurb;
    wrap.append(p);
  }

  if (typeof field.renderVisual === 'function') {
    const holder = document.createElement('div');
    holder.innerHTML = field.renderVisual(currentVal);
    wrap.append(holder.firstElementChild);
  }

  return wrap;
}

export function createProgressiveRulesController({
  summaryEl,
  toggleBtn,
  drawerEl,
  fieldsEl,
  saveBtn,
  startBtn,
  includePreview = false,
  onSave,
  onStart,
  onChange,
}) {
  let activeKind = 'pitch';
  let activeName = 'Pitch';
  let isHost = true;
  let seatCount = 5;
  let draftRules = resolveGameRules('pitch', {});
  let drawerOpen = false;
  let variationsOpen = false;
  let dirty = false;

  function applyRuleChange(key, value) {
    draftRules = { ...draftRules, [key]: value };
    // Keep contextual constraints clean: if equal jokers turns off, clear allow_call_joker.
    if (activeKind === 'pitch' && key === 'first_joker_high' && !value) {
      draftRules.allow_call_joker = false;
    }
    dirty = true;
    render();
    onChange?.(activeKind, { ...draftRules });
  }

  function render() {
    const spec = GAME_RULE_SPECS[activeKind];
    if (!spec) return;

    if (summaryEl) {
      summaryEl.textContent = spec.summarize(draftRules, { seatCount });
    }
    if (toggleBtn) {
      toggleBtn.setAttribute('aria-expanded', String(drawerOpen));
      toggleBtn.innerHTML = `${isHost ? 'House rules' : 'View rules'} <span class="ru-caret" aria-hidden="true">${drawerOpen ? '▾' : '▸'}</span>`;
    }
    if (drawerEl) {
      drawerEl.classList.toggle('hidden', !drawerOpen);
    }
    if (saveBtn) {
      saveBtn.classList.toggle('hidden', !isHost || !drawerOpen);
      saveBtn.textContent = dirty ? 'Save house rules' : 'Saved with house';
      saveBtn.disabled = !dirty;
    }
    if (startBtn) {
      startBtn.disabled = !isHost;
      const verb = activeKind === 'tiles' ? 'Start' : 'Deal';
      startBtn.textContent = isHost ? `${verb} ${activeName}` : `Waiting for host to start`;
    }

    if (!fieldsEl || !drawerOpen) return;
    fieldsEl.replaceChildren();

    // Tier 2: Common house choices
    const tier2 = document.createElement('div');
    tier2.className = 'ru-tier-common';
    for (const field of spec.common || []) {
      if (field.previewOnly && !includePreview) continue;
      if (field.when && !field.when(draftRules, { seatCount })) continue;
      const val = draftRules[field.key] ?? field.default;
      tier2.append(renderControl(field, val, isHost, applyRuleChange));
    }
    fieldsEl.append(tier2);

    // Tier 3: Contextual / subtle-but-well-explained variations (only those applicable right now)
    const visibleVariations = (spec.variations || []).filter(
      (v) => (!v.previewOnly || includePreview) && (!v.when || v.when(draftRules, { seatCount })),
    );
    if (visibleVariations.length > 0) {
      const activeVarCount = visibleVariations.filter((v) => draftRules[v.key] !== v.default).length;
      const tier3 = document.createElement('div');
      tier3.className = 'ru-tier-variations';

      const varToggle = document.createElement('button');
      varToggle.type = 'button';
      varToggle.className = 'ru-var-toggle';
      varToggle.setAttribute('aria-expanded', String(variationsOpen));
      const countBadge = activeVarCount > 0 ? `<span class="ru-var-count">${activeVarCount} custom</span>` : '';
      varToggle.innerHTML = `
        <span>House variations ${countBadge}</span>
        <span class="ru-caret" aria-hidden="true">${variationsOpen ? '▾' : '▸'}</span>
      `;
      varToggle.onclick = () => {
        variationsOpen = !variationsOpen;
        render();
      };
      tier3.append(varToggle);

      if (variationsOpen) {
        const list = document.createElement('div');
        list.className = 'ru-var-list';
        const visualCount = visibleVariations.filter((v) => typeof v.renderVisual === 'function').length;
        for (const v of visibleVariations) {
          const val = draftRules[v.key] ?? v.default;
          const card = document.createElement('div');
          const hasVisual = typeof v.renderVisual === 'function';
          card.className = 'ru-var-card' + (hasVisual && visualCount === 1 && visibleVariations.length > 2 ? ' is-featured' : '');
          card.append(renderControl(v, val, isHost, applyRuleChange));
          list.append(card);
        }
        tier3.append(list);
      }

      fieldsEl.append(tier3);
    }
  }

  if (toggleBtn) {
    toggleBtn.onclick = () => {
      drawerOpen = !drawerOpen;
      render();
    };
  }
  if (saveBtn) {
    saveBtn.onclick = async () => {
      if (!onSave) return;
      await onSave(activeKind, { ...draftRules });
      dirty = false;
      render();
    };
  }
  if (startBtn) {
    startBtn.onclick = async () => {
      if (!onStart) return;
      await onStart(activeKind, { ...draftRules });
    };
  }

  return {
    setGame({ kind, name, savedRules, isHost: hostFlag, seatCount: seats, keepOpen = false }) {
      const changedGame = kind !== activeKind;
      activeKind = kind;
      activeName = name || kind;
      isHost = Boolean(hostFlag);
      seatCount = seats || 5;
      draftRules = resolveGameRules(kind, savedRules);
      dirty = false;
      if (changedGame && !keepOpen) {
        drawerOpen = false;
        variationsOpen = false;
      }
      render();
    },
    setOpen(open, varOpen = false) {
      drawerOpen = Boolean(open);
      variationsOpen = Boolean(varOpen);
      render();
    },
    getRules() {
      return { ...draftRules };
    },
  };
}
