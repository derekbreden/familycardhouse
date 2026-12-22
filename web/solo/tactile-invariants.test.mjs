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
  'web/styles/games.css',
  'web/styles/responsive.css',
  'web/sunday.css',
  'web/solo/solo.css',
  'site/house.css',
  'site/home.css',
  'site/shelf-art.css',
  'site/two-tricks.css',
  'mobile/android/web/companion.css',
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
