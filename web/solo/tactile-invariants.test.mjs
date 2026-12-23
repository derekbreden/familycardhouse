import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const REPO_ROOT = new URL('../../', import.meta.url);

const CSS_FILES = [
  'web/styles/tokens.css',
  'web/styles/chrome.css',
  'web/styles/sheets.css',
  'web/styles/cards.css',
  'web/styles/pitch.css',
  'web/styles/medallion.css',
  'web/styles/games.css',
  'web/styles/between.css',
  'web/styles/responsive.css',
  'web/sunday.css',
  'web/solo/solo.css',
  'site/house.css',
  'site/home.css',
  'site/shelf-art.css',
  'site/two-tricks.css',
  'site/solo/table.css',
  'mobile/android/web/companion.css',
];

const UI_SOURCE_FILES = [
  'web/index.html',
  'web/app.js',
  'web/settings.js',
  'web/rules-ui.js',
  'web/games/pitch.js',
  'web/games/pitch-table.js',
  'web/games/rolling_green.js',
  'web/games/cribbage.js',
  'web/games/bridge.js',
  'web/games/nerts.js',
  'web/games/tiles.js',
  'web/games/scorepad.js',
  'web/games/hand.js',
  'web/games/between.js',
  'web/games/medallion.js',
  'site/index.html',
  'site/store.js',
  'site/ios-beta.html',
  'site/ios-beta.js',
  'site/android-beta.html',
  'mobile/android/web/index.html',
  'mobile/android/web/invites.js',
];

async function readCss(relPath) {
  return readFile(new URL(relPath, REPO_ROOT), 'utf8');
}

function stripCssComments(source) {
  let out = '';
  let quote = null;
  for (let i = 0; i < source.length; i++) {
    const ch = source[i];
    if (quote) {
      out += ch;
      if (ch === '\\' && i + 1 < source.length) {
        out += source[++i];
      } else if (ch === quote) {
        quote = null;
      }
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      out += ch;
      continue;
    }
    if (ch === '/' && source[i + 1] === '*') {
      out += '  ';
      i += 2;
      while (i < source.length && !(source[i] === '*' && source[i + 1] === '/')) {
        out += source[i] === '\n' ? '\n' : ' ';
        i++;
      }
      if (i < source.length) {
        out += '  ';
        i++;
      }
      continue;
    }
    out += ch;
  }
  return out;
}

function isHoverGuardMedia(prelude) {
  if (!/^@media\b/i.test(prelude)) return false;
  const queryList = prelude.replace(/^@media\b/i, '').trim();
  if (!queryList) return false;
  const queries = queryList.split(',').map(q => q.trim()).filter(Boolean);
  return queries.length > 0 && queries.every(
    q => !/^not\b/i.test(q)
      && /\(\s*hover\s*:\s*hover\s*\)/i.test(q)
      && /\(\s*pointer\s*:\s*fine\s*\)/i.test(q)
      && !/\bnot\s*\(\s*hover\s*:\s*hover\s*\)/i.test(q)
  );
}

function parseCssRules(rawSource, relPath = '<css>') {
  const clean = stripCssComments(rawSource);
  const rules = [];
  const stack = [];
  let buffer = '';
  let bufferStartLine = 0;
  let line = 1;
  let quote = null;
  let parenDepth = 0;

  for (let i = 0; i < clean.length; i++) {
    const ch = clean[i];
    if (ch === '\n') line++;

    if (quote) {
      buffer += ch;
      if (ch === '\\' && i + 1 < clean.length) {
        const next = clean[++i];
        if (next === '\n') line++;
        buffer += next;
      } else if (ch === quote) {
        quote = null;
      }
      continue;
    }

    if (ch === '"' || ch === "'") {
      if (!bufferStartLine) bufferStartLine = line;
      quote = ch;
      buffer += ch;
      continue;
    }

    if (ch === '(') {
      if (!bufferStartLine) bufferStartLine = line;
      parenDepth++;
      buffer += ch;
      continue;
    }
    if (ch === ')') {
      if (parenDepth > 0) parenDepth--;
      buffer += ch;
      continue;
    }

    if (parenDepth === 0 && ch === '{') {
      const prelude = buffer.trim().replace(/\s+/g, ' ');
      const startLine = bufferStartLine || line;
      if (prelude.startsWith('@')) {
        stack.push({
          kind: 'at-rule',
          prelude,
          isHoverGuard: isHoverGuardMedia(prelude),
          line: startLine,
        });
      } else {
        stack.push({
          kind: 'rule',
          selector: prelude,
          isHoverGuard: false,
          inHoverGuard: stack.some(frame => frame.isHoverGuard),
          line: startLine,
          bodyStart: i + 1,
        });
      }
      buffer = '';
      bufferStartLine = 0;
      continue;
    }

    if (parenDepth === 0 && ch === ';') {
      buffer = '';
      bufferStartLine = 0;
      continue;
    }

    if (parenDepth === 0 && ch === '}') {
      const frame = stack.pop();
      assert.ok(frame, `${relPath}:${line} has an unmatched closing brace`);
      if (frame.kind === 'rule') {
        rules.push({
          selector: frame.selector,
          body: clean.slice(frame.bodyStart, i),
          line: frame.line,
          inHoverGuard: frame.inHoverGuard,
        });
      }
      buffer = '';
      bufferStartLine = 0;
      continue;
    }

    if (!bufferStartLine && !/\s/.test(ch)) {
      bufferStartLine = line;
    }
    buffer += ch;
  }

  assert.equal(stack.length, 0, `${relPath} has ${stack.length} unclosed CSS block(s)`);
  return rules;
}

function splitSelectors(selectorList) {
  const parts = [];
  let current = '';
  let parenDepth = 0;
  let bracketDepth = 0;
  let quote = null;
  for (let i = 0; i < selectorList.length; i++) {
    const ch = selectorList[i];
    if (quote) {
      current += ch;
      if (ch === '\\' && i + 1 < selectorList.length) current += selectorList[++i];
      else if (ch === quote) quote = null;
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      current += ch;
      continue;
    }
    if (ch === '(') parenDepth++;
    else if (ch === ')' && parenDepth > 0) parenDepth--;
    else if (ch === '[') bracketDepth++;
    else if (ch === ']' && bracketDepth > 0) bracketDepth--;
    else if (ch === ',' && parenDepth === 0 && bracketDepth === 0) {
      if (current.trim()) parts.push(current.trim());
      current = '';
      continue;
    }
    current += ch;
  }
  if (current.trim()) parts.push(current.trim());
  return parts;
}

function isUnscopedDisabledButtonSelector(sel, { allowInGamePrefix = false } = {}) {
  const trimmed = sel.trim();
  const normalized = allowInGamePrefix
    ? trimmed.replace(/^body\.in-game\s+/i, '')
    : trimmed;
  return /^(?:button|\*|:is\([^)]*\bbutton\b[^)]*\)|:where\([^)]*\bbutton\b[^)]*\))?:disabled(?::not\([^)]*\))*$/i.test(normalized);
}

function hasDisabledDefaultCursorForTarget(rules, targetRe) {
  return rules.some(rule => {
    if (!/\bcursor\s*:\s*default\b/i.test(rule.body)) return false;
    return splitSelectors(rule.selector).some(sel => {
      if (isUnscopedDisabledButtonSelector(sel, { allowInGamePrefix: true })) return true;
      if (!/:disabled\b/i.test(sel)) return false;
      if (/#|\.sheet\b/i.test(sel)) return false;
      return targetRe.test(sel);
    });
  });
}

test('global tap-highlight suppression is declared across web, site, and Android companion CSS', async () => {
  const required = [
    'web/styles/tokens.css',
    'site/house.css',
    'mobile/android/web/companion.css',
  ];
  for (const rel of required) {
    const rules = parseCssRules(await readCss(rel), rel);
    const hasSuppression = rules.some(
      rule => /-webkit-tap-highlight-color\s*:\s*transparent\b/i.test(rule.body)
        && /(\*|\bhtml\b|\bbody\b|:root|\bbutton\b)/i.test(rule.selector)
    );
    assert.ok(hasSuppression, `${rel} must globally declare -webkit-tap-highlight-color: transparent`);
  }
});

test('zero unguarded :hover rules exist outside @media (hover: hover) blocks', async () => {
  const violations = [];
  for (const rel of CSS_FILES) {
    const rules = parseCssRules(await readCss(rel), rel);
    for (const rule of rules) {
      if (/:hover(?![\w-])/i.test(rule.selector) && !rule.inHoverGuard) {
        violations.push(`  ${rel}:${rule.line}  ${rule.selector}`);
      }
    }
  }
  assert.equal(
    violations.length,
    0,
    `Found ${violations.length} unguarded :hover rule(s) outside @media (hover: hover):\n${violations.join('\n')}`
  );
});

test('shared Play tab restores pointer-events: auto when selected', async () => {
  const rel = 'web/styles/cards.css';
  const rules = parseCssRules(await readCss(rel), rel);
  const playTabRules = rules.filter(rule => /\.fch-play-tab\b/.test(rule.selector));
  const restoresOnSelected = playTabRules.some(
    rule => /\.selected\b/.test(rule.selector) && /\bpointer-events\s*:\s*auto\b/i.test(rule.body)
  );
  const baseAutoWithoutNone =
    playTabRules.some(rule => /\bpointer-events\s*:\s*auto\b/i.test(rule.body))
    && !playTabRules.some(rule => /\bpointer-events\s*:\s*none\b/i.test(rule.body));

  assert.ok(
    restoresOnSelected || baseAutoWithoutNone,
    `${rel} must restore pointer-events: auto on .fch-play-tab when selected`
  );
});

test('disabled buttons, pills, and Tiles cells reset cursor: default', async () => {
  const [tokensRules, chromeRules, gamesRules, houseRules] = await Promise.all([
    readCss('web/styles/tokens.css').then(src => parseCssRules(src, 'web/styles/tokens.css')),
    readCss('web/styles/chrome.css').then(src => parseCssRules(src, 'web/styles/chrome.css')),
    readCss('web/styles/games.css').then(src => parseCssRules(src, 'web/styles/games.css')),
    readCss('site/house.css').then(src => parseCssRules(src, 'site/house.css')),
  ]);

  const webRules = [...tokensRules, ...chromeRules, ...gamesRules];

  assert.ok(
    hasDisabledDefaultCursorForTarget(webRules, /\.btn\b/),
    'web/styles/{tokens,chrome,games}.css must reset cursor: default for disabled buttons (.btn:disabled or button:disabled)'
  );
  assert.ok(
    hasDisabledDefaultCursorForTarget(webRules, /\.pill\b/),
    'web/styles/{tokens,chrome,games}.css must reset cursor: default for disabled pills (.pill:disabled or button:disabled)'
  );
  assert.ok(
    hasDisabledDefaultCursorForTarget(webRules, /\.tiles-cell\b/),
    'web/styles/{tokens,chrome,games}.css must reset cursor: default for disabled Tiles cells (.tiles-cell:disabled or button:disabled)'
  );

  const houseResetsDisabledButtons = houseRules.some(
    rule => /\bcursor\s*:\s*default\b/i.test(rule.body)
      && splitSelectors(rule.selector).some(sel => isUnscopedDisabledButtonSelector(sel))
  );
  assert.ok(
    houseResetsDisabledButtons,
    'site/house.css must reset cursor: default for :disabled buttons (e.g. button:disabled)'
  );
});

test('tokens.css suppresses touch callouts and text selection on game surfaces', async () => {
  const rel = 'web/styles/tokens.css';
  const rules = parseCssRules(await readCss(rel), rel);
  const gameSurfaceSelector = /(body\.in-game|\.pitch-surface|\.fch-parlor-table|\.fch-card|\.fch-fan|\.fch-table|\.table-stage|(?<![\w-])body(?![\w.:#-])|\*)/i;

  const hasTouchCallout = rules.some(
    rule => gameSurfaceSelector.test(rule.selector)
      && /-webkit-touch-callout\s*:\s*none\b/i.test(rule.body)
  );
  const hasUserSelect = rules.some(
    rule => gameSurfaceSelector.test(rule.selector)
      && /(?:^|[;{\s])user-select\s*:\s*none\b/i.test(rule.body)
  );

  assert.ok(hasTouchCallout, `${rel} must set -webkit-touch-callout: none on game surfaces`);
  assert.ok(hasUserSelect, `${rel} must set user-select: none on game surfaces`);
});

test('never stamps autofocus or tabindex="-1" onto static headings or status paragraphs', async () => {
  const violations = [];
  for (const rel of UI_SOURCE_FILES) {
    const src = await readCss(rel);
    const lines = src.split('\n');
    lines.forEach((line, idx) => {
      const n = idx + 1;
      if (/<(h[1-6]|p)\b[^>]*(?:\bautofocus\b|\btabindex\s*=\s*["']-1["'])/i.test(line)) {
        violations.push(`  ${rel}:${n}  ${line.trim()}`);
      }
      if (/\bheading\.(?:tabIndex\s*=\s*-1|autofocus\s*=\s*true)\b/.test(line)) {
        violations.push(`  ${rel}:${n}  ${line.trim()}`);
      }
    });
  }
  assert.equal(
    violations.length,
    0,
    `Found static heading/paragraph autofocus or tabindex="-1" (causes Safari blue focus rings on unclicked text):\n${violations.join('\n')}`
  );
});

test('global dialog and non-interactive focus-ring hygiene & branded textarea/input focus coverage', async () => {
  const tokensRules = parseCssRules(await readCss('web/styles/tokens.css'), 'web/styles/tokens.css');
  const companionRules = parseCssRules(await readCss('mobile/android/web/companion.css'), 'mobile/android/web/companion.css');
  const homeRules = parseCssRules(await readCss('site/home.css'), 'site/home.css');

  const suppressesDialogFocus = tokensRules.some(
    rule => /\bdialog:focus\b/.test(rule.selector)
      && /\bdialog:focus-visible\b/.test(rule.selector)
      && /\boutline\s*:\s*none\b/i.test(rule.body)
  );
  assert.ok(suppressesDialogFocus, 'web/styles/tokens.css must suppress outline on dialog:focus and dialog:focus-visible');

  const suppressesNegativeTabindexBoth = tokensRules.some(
    rule => /\[tabindex="-1"\]/.test(rule.selector)
      && /:focus-visible\b/.test(rule.selector)
      && /\boutline\s*:\s*none\b/i.test(rule.body)
  );
  assert.ok(suppressesNegativeTabindexBoth, 'web/styles/tokens.css must suppress outline on [tabindex="-1"]:focus and :focus-visible');

  const coversTextarea = tokensRules.some(
    rule => /\btextarea\b/.test(rule.selector) && /:focus-visible\b/.test(rule.selector) && /\boutline\s*:/i.test(rule.body)
  );
  assert.ok(coversTextarea, 'web/styles/tokens.css must include textarea in branded :focus-visible rules');

  const companionSuppressesDialog = companionRules.some(
    rule => /\bdialog:focus\b/.test(rule.selector) && /\boutline\s*:\s*none\b/i.test(rule.body)
  );
  assert.ok(companionSuppressesDialog, 'mobile/android/web/companion.css must suppress outline on dialog:focus');

  const homeCoversJoinInput = homeRules.some(
    rule => /#join-table\s+input:focus-visible\b/.test(rule.selector) && /\boutline\s*:/i.test(rule.body)
  );
  assert.ok(homeCoversJoinInput, 'site/home.css must style #join-table input:focus-visible so Safari never shows a default blue ring');
});

test('all modal dialog backdrops apply backdrop blur consistently', async () => {
  const dialogCssFiles = [
    'web/styles/sheets.css',
    'web/styles/cards.css',
    'web/styles/games.css',
    'mobile/android/web/companion.css',
  ];
  const violations = [];
  for (const rel of dialogCssFiles) {
    const rules = parseCssRules(await readCss(rel), rel);
    for (const rule of rules) {
      if (
        /::backdrop\b/i.test(rule.selector)
        && !/\bbackground\s*:\s*transparent\b/i.test(rule.body)
        && !/backdrop-filter\s*:\s*blur\(/i.test(rule.body)
      ) {
        violations.push(`  ${rel}:${rule.line}  ${rule.selector}`);
      }
    }
  }
  assert.equal(
    violations.length,
    0,
    `Found dialog ::backdrop rule(s) missing backdrop-filter: blur(...):\n${violations.join('\n')}`
  );
});

test('responsive Trick Book grid rule never zeros .pt-pages margin-top outside :has(.pt-tally)', async () => {
  const rel = 'web/styles/responsive.css';
  const rules = parseCssRules(await readCss(rel), rel);
  const unscoped = rules.filter(
    rule => /\.pt-pages\b/.test(rule.selector)
      && /\bmargin-top\s*:\s*0\b/i.test(rule.body)
      && !/:has\(\s*\.pt-tally\s*\)/.test(rule.selector)
  );
  assert.equal(
    unscoped.length,
    0,
    `Unscoped .pt-pages margin-top: 0 causes Done button to touch trick tabs mid-hand: ${unscoped.map(r => `${rel}:${r.line}`).join(', ')}`
  );
});

test('Pitch primed Play tab uses structured gap spacing instead of collapsed trailing space in flex items', async () => {
  const src = await readCss('web/games/pitch-table.js');
  assert.ok(
    !/<span class="pc-play-verb">(?:Play|Show)\s+<\/span>/.test(src),
    'web/games/pitch-table.js must not rely on a trailing space inside a flex-item span (CSS flex trims it to PlayJ♥)'
  );
  const pitchCss = parseCssRules(await readCss('web/styles/pitch.css'), 'web/styles/pitch.css');
  const cardsCss = parseCssRules(await readCss('web/styles/cards.css'), 'web/styles/cards.css');
  const hasActionCardGap = [...cardsCss, ...pitchCss].some(
    rule => /\.(?:fch-action-card|pc-play)\b/.test(rule.selector) && /\bgap\s*:\s*[0-9.]+(?:em|px|rem)/i.test(rule.body)
  );
  assert.ok(hasActionCardGap, 'cards.css / pitch.css must set explicit gap on .fch-action-card / .pc-play');
});

test('light mode sheets preserve readable contrast on disabled buttons', async () => {
  const chromeRules = parseCssRules(await readCss('web/styles/chrome.css'), 'web/styles/chrome.css');
  const hasLightSheetDisabled = chromeRules.some(
    rule => /\[data-theme="light"\]/.test(rule.selector)
      && /\.sheet\b/.test(rule.selector)
      && /:disabled\b/.test(rule.selector)
      && /\bcolor\s*:/i.test(rule.body)
  );
  assert.ok(hasLightSheetDisabled, 'web/styles/chrome.css must define high-contrast [data-theme="light"] .sheet button:disabled styling');
});

test('Parlor Medallion guards inert clearing, slip cascade isolation, 4-color verdict suits, and tight-mode clearance', async () => {
  const [medCss, medJs, pitchCss, respCss] = await Promise.all([
    readCss('web/styles/medallion.css'),
    readCss('web/games/medallion.js'),
    readCss('web/styles/pitch.css'),
    readCss('web/styles/responsive.css'),
  ]);
  const medRules = parseCssRules(medCss, 'web/styles/medallion.css');
  const pitchRules = parseCssRules(pitchCss, 'web/styles/pitch.css');
  const respRules = parseCssRules(respCss, 'web/styles/responsive.css');

  assert.ok(
    medRules.some(r => /\.pc-scoring-mat\.is-clearing\b/.test(r.selector) && /\bpointer-events\s*:\s*none\b/i.test(r.body)),
    'web/styles/medallion.css must set pointer-events: none on .pc-scoring-mat.is-clearing'
  );
  assert.ok(
    /\bscoringMat\.inert\s*=\s*true\b/.test(medJs),
    'web/games/medallion.js must set scoringMat.inert = true when Stage 5 clears the scoring mat'
  );
  assert.ok(
    medRules.some(r => /\.pc-medallion\s+\.pc-slip\s+b\b/.test(r.selector) && /\bfont-size\s*:\s*inherit\b/i.test(r.body) && /\bcolor\s*:\s*inherit\b/i.test(r.body)),
    'web/styles/medallion.css must isolate .pc-medallion .pc-slip b from legacy 1.3em navy paper-slip styles'
  );
  assert.ok(
    medRules.some(r => /\[data-contrast="true"\]/.test(r.selector) && /\.pc-m-v-lead\b/.test(r.selector)),
    'web/styles/medallion.css must include [data-contrast="true"] 4-color suit overrides on Face 4 verdict pips'
  );
  assert.ok(
    medRules.some(r => /\.pc-deal-medallion\[aria-disabled="true"\]/.test(r.selector) && /\bcursor\s*:\s*default\b/i.test(r.body))
      && medRules.some(r => /button\.pc-won-pile\[aria-disabled="true"\]/.test(r.selector) && /\bcursor\s*:\s*default\b/i.test(r.body)),
    'web/styles/medallion.css must reset cursor: default on [aria-disabled="true"] / [data-pending="true"] medallions and Won tricks buttons'
  );
  assert.ok(
    pitchRules.some(r => /\[data-medallion-dock="tight"\]/.test(r.selector) && /\.pc-waste\b/.test(r.selector))
      && pitchRules.some(r => /\[data-medallion-dock="tight"\]/.test(r.selector) && /\.pc-self\b/.test(r.selector))
      && respRules.some(r => /\[data-medallion-dock="tight"\]/.test(r.selector) && /\.pc-self\b/.test(r.selector)),
    'pitch.css and responsive.css must bind tight-mode clearance to [data-medallion-dock="tight"]'
  );
});
