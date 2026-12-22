import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import {
  MAX_PLAYER_NAME_LENGTH,
  PLAYER_NAME_TIERS,
  applyPlayerNameSizing,
  attachPlayerNameInput,
  clampPlayerNameInput,
  playerNameFontSize,
  playerNameTier,
  sanitizePlayerName,
} from '../player-name.js';

function fakeElement() {
  const styles = new Map();
  const classes = new Set();
  const listeners = new Map();
  return {
    value: '',
    maxLength: 0,
    selectionStart: 0,
    dataset: {},
    classList: {
      add: (c) => classes.add(c),
      contains: (c) => classes.has(c),
    },
    style: {
      setProperty: (k, v) => styles.set(k, v),
      getPropertyValue: (k) => styles.get(k) || '',
    },
    setSelectionRange(start) {
      this.selectionStart = start;
    },
    addEventListener(type, fn) {
      const arr = listeners.get(type) || [];
      arr.push(fn);
      listeners.set(type, arr);
    },
    dispatchInput(nextValue) {
      this.value = nextValue;
      this.selectionStart = nextValue.length;
      for (const fn of listeners.get('input') || []) fn({ target: this });
    },
  };
}

test('player name hard limit and tiered shrinking match across all tiers', () => {
  assert.equal(MAX_PLAYER_NAME_LENGTH, 16);
  assert.deepEqual(
    PLAYER_NAME_TIERS.map((t) => [t.max, t.size]),
    [[5, 16], [8, 14], [12, 12], [16, 10]],
  );

  // Every length 0..20 maps monotonically and caps cleanly at 16 characters.
  assert.equal(playerNameFontSize(''), 16);
  assert.equal(playerNameFontSize('Jo'), 16);
  assert.equal(playerNameFontSize('Frank'), 16);
  assert.equal(playerNameFontSize('Arthur'), 14);
  assert.equal(playerNameFontSize('Grandpa'), 14);
  assert.equal(playerNameFontSize('Jennifer'), 14);
  assert.equal(playerNameFontSize('Uncle Bob'), 12);
  assert.equal(playerNameFontSize('Christopher'), 12);
  assert.equal(playerNameFontSize('Cousin Sarah'), 12);
  assert.equal(playerNameFontSize('Uncle Charlie'), 10);
  assert.equal(playerNameFontSize('Aunt Elizabeth'), 10);
  assert.equal(playerNameFontSize('Grandma Margaret'), 10);
  assert.equal(playerNameFontSize('Grandma Margaret Rose'), 10);

  // Live typing preserves trailing spaces mid-word while enforcing hard cap and stripping control chars.
  assert.equal(clampPlayerNameInput('Uncle '), 'Uncle ');
  assert.equal(clampPlayerNameInput('Jo\nLee\t!'), 'Jo Lee !');
  assert.equal(clampPlayerNameInput('Grandma Margaret Rose'), 'Grandma Margaret');
  assert.equal(sanitizePlayerName('  Grandma Margaret Rose  '), 'Grandma Margaret');
  assert.equal(sanitizePlayerName('   '), '');
});

test('attachPlayerNameInput shrinks live across tiers and blocks input past the hard limit', () => {
  const input = fakeElement();
  const seen = [];
  const { sync } = attachPlayerNameInput(input, { onInput: (v) => seen.push(v) });

  assert.equal(input.maxLength, 16);
  assert.equal(input.classList.contains('fch-name-input'), true);
  assert.equal(input.style.getPropertyValue('--player-name-min'), '16px');
  assert.equal(input.dataset.nameTier, '0');

  input.dispatchInput('Frank');
  assert.equal(input.style.getPropertyValue('--player-name-min'), '16px');
  assert.equal(input.dataset.nameTier, '0');

  input.dispatchInput('Grandpa');
  assert.equal(input.style.getPropertyValue('--player-name-min'), '14px');
  assert.equal(input.dataset.nameTier, '1');

  input.dispatchInput('Uncle Bob');
  assert.equal(input.style.getPropertyValue('--player-name-min'), '12px');
  assert.equal(input.dataset.nameTier, '2');

  input.dispatchInput('Uncle Charlie');
  assert.equal(input.style.getPropertyValue('--player-name-min'), '10px');
  assert.equal(input.dataset.nameTier, '3');

  // Typing past 16 characters cannot make the name any longer.
  input.dispatchInput('Grandma Margaret Rose Extra');
  assert.equal(input.value, 'Grandma Margaret');
  assert.equal(Array.from(input.value).length, 16);
  assert.equal(input.style.getPropertyValue('--player-name-min'), '10px');
  assert.equal(seen.at(-1), 'Grandma Margaret');

  // Programmatic clear + sync resets cleanly back to tier 0 (16px).
  input.value = '';
  sync();
  assert.equal(input.style.getPropertyValue('--player-name-min'), '16px');
  assert.equal(input.dataset.nameTier, '0');
});

test('applyPlayerNameSizing exposes both minimum floor and tier scale ratio', () => {
  const el = fakeElement();
  const tier = applyPlayerNameSizing(el, 'Grandpa');
  assert.equal(tier.size, 14);
  assert.equal(tier.ratio, 14 / 16);
  assert.equal(el.style.getPropertyValue('--player-name-min'), '14px');
  assert.equal(el.style.getPropertyValue('--player-name-scale'), String(14 / 16));
  assert.equal(playerNameTier('Grandma Margaret').ratio, 10 / 16);
});

test('all name inputs and display styles enforce the 16-char limit and minimum floor', () => {
  const indexHtml = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
  assert.match(indexHtml, /id="guest-name"[^>]*maxlength="16"/);

  const chromeCss = readFileSync(new URL('../styles/chrome.css', import.meta.url), 'utf8');
  assert.match(chromeCss, /\.tile-label,\s*\.fch-seat-name[\s\S]*?max\(var\(--player-name-min/);

  const cardsCss = readFileSync(new URL('../styles/cards.css', import.meta.url), 'utf8');
  assert.match(cardsCss, /\.pt-owner[\s\S]*?max\(var\(--player-name-min/);
  assert.match(cardsCss, /\.paper-col-name[\s\S]*?max\(var\(--player-name-min/);

  const pitchCss = readFileSync(new URL('../styles/pitch.css', import.meta.url), 'utf8');
  assert.match(pitchCss, /\.pc-trick \.pc-player[\s\S]*?max\(var\(--player-name-min/);

  const sheetsCss = readFileSync(new URL('../styles/sheets.css', import.meta.url), 'utf8');
  assert.match(sheetsCss, /input\.fch-name-input[\s\S]*?font-size:\s*var\(--player-name-min/);
});
