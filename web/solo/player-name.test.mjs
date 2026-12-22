import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  PLAYER_NAME_INK_WIDTH,
  PLAYER_NAME_TIERS,
  PLAYER_NAME_TIER1_SIZE,
  PLAYER_NAME_TIER2_SIZE,
  applyPlayerNameSizing,
  attachPlayerNameInput,
  clampPlayerNameInput,
  evaluatePlayerName,
  fitPlayerNameToWidth,
  measurePlayerNameWidth,
  playerNameFontSize,
  playerNameTier,
  sanitizePlayerName,
} from '../player-name.js';

const ROOT = join(import.meta.dirname, '..', '..');

test('2-tier proportional rendered-width cutoffs and hard stop depend on actual character widths', () => {
  assert.equal(PLAYER_NAME_INK_WIDTH, 72);
  assert.equal(PLAYER_NAME_TIERS.length, 2);
  assert.equal(PLAYER_NAME_TIER1_SIZE, 16);
  assert.equal(PLAYER_NAME_TIER2_SIZE, 12);

  // Short and narrow names stay Tier 1 (16px)
  for (const name of ['', 'Jo', 'May', 'Frank', 'Lillian', 'Wanda', 'Grandpa', 'Grandma', 'Elizabeth', 'Uncle Bill', 'iiiiiiiiiiii']) {
    assert.equal(playerNameFontSize(name), 16, `expected "${name}" to stay Tier 1 (16px)`);
    assert.equal(playerNameTier(name).tier, 1);
  }

  // Wider names drop to Tier 2 (12px) even with FEWER characters than Uncle Bill (10 chars)
  for (const name of ['Uncle Bob', 'GRANDPA', 'Aunt Betty', 'Christopher', 'Bredenstein', 'WWWWWW']) {
    assert.equal(playerNameFontSize(name), 12, `expected "${name}" to step to Tier 2 (12px)`);
    assert.equal(playerNameTier(name).tier, 2);
    assert.equal(sanitizePlayerName(name), name, `expected "${name}" to fit cleanly within 72px`);
  }

  // Variable glyph width proof: 10-char "Uncle Bill" < 9-char "Uncle Bob", 7-char "Lillian" < 5-char "Wanda"
  assert.ok(measurePlayerNameWidth('Uncle Bill', 16) < measurePlayerNameWidth('Uncle Bob', 16));
  assert.ok(measurePlayerNameWidth('Lillian', 16) < measurePlayerNameWidth('Wanda', 16));

  // Hard limit is driven by rendered width, NOT fixed 16-char count
  const wClamped = sanitizePlayerName('WWWWWWWWWWWW');
  const iClamped = sanitizePlayerName('iiiiiiiiiiiiiiii');
  assert.equal(wClamped, 'WWWWWW');
  assert.equal(iClamped, 'iiiiiiiiiiiiiiii');
  assert.ok(wClamped.length < iClamped.length);

  // "Grandma Margaret" is cut off by rendered width well before 16 chars
  const gm = sanitizePlayerName('Grandma Margaret');
  assert.ok(gm.length < 'Grandma Margaret'.length, `expected Grandma Margaret to stop early, got "${gm}"`);
  assert.ok(measurePlayerNameWidth(gm, 12) <= PLAYER_NAME_INK_WIDTH + 0.05);

  // Live typing preserves single trailing space while collapsing double/leading spaces
  assert.equal(clampPlayerNameInput('   Uncle  '), 'Uncle ');
  assert.equal(sanitizePlayerName('  Jo\n\tLee  '), 'Jo Lee');
});

test('attachPlayerNameInput transitions live across 2 tiers and rejects overflow while keeping scrollLeft = 0', () => {
  const listeners = new Map();
  const styles = new Map();
  const classes = new Set();
  const input = {
    value: '',
    maxLength: -1,
    selectionStart: 0,
    selectionEnd: 0,
    scrollLeft: 4,
    dataset: {},
    classList: {
      add: (c) => classes.add(c),
      remove: (c) => classes.delete(c),
    },
    removeAttribute: () => {},
    style: {
      getPropertyValue: (k) => styles.get(k) || '',
      setProperty: (k, v) => styles.set(k, v),
    },
    setSelectionRange(s, e) {
      this.selectionStart = s;
      this.selectionEnd = e;
    },
    addEventListener(type, fn) {
      listeners.set(type, fn);
    },
  };

  attachPlayerNameInput(input);
  assert.ok(classes.has('fch-name-input'));
  assert.equal(styles.get('--player-name-min'), '16px');
  assert.equal(input.scrollLeft, 0);

  const fireInput = (val, inputType = 'insertText') => {
    input.value = val;
    input.selectionStart = val.length;
    input.selectionEnd = val.length;
    listeners.get('input')?.({ inputType });
  };

  fireInput('Uncle Bill');
  assert.equal(input.value, 'Uncle Bill');
  assert.equal(styles.get('--player-name-min'), '16px');
  assert.equal(input.dataset.nameTier, '0');

  fireInput('Uncle Bob');
  assert.equal(input.value, 'Uncle Bob');
  assert.equal(styles.get('--player-name-min'), '12px');
  assert.equal(styles.get('--player-name-scale'), '0.75');
  assert.equal(input.dataset.nameTier, '1');

  // Bulk paste past the physical wall keeps the longest prefix that fits
  fireInput('Bredensteiner', 'insertFromPaste');
  assert.equal(input.value, 'Bredenstein');
  assert.equal(styles.get('--player-name-min'), '12px');
  assert.equal(input.scrollLeft, 0);

  // Single keystroke past the physical wall reverts cleanly without shifting caret
  input.selectionStart = 5;
  input.selectionEnd = 5;
  listeners.get('keydown')?.();
  input.value = 'BredeXnstein';
  input.selectionStart = 6;
  input.selectionEnd = 6;
  listeners.get('input')?.({ inputType: 'insertText' });
  assert.equal(input.value, 'Bredenstein');
  assert.equal(input.selectionStart, 5);
  assert.equal(input.scrollLeft, 0);
});

test('applyPlayerNameSizing exposes exact 16px/12px floor and 1.0/0.75 ratio', () => {
  const styles = new Map();
  const el = {
    dataset: {},
    style: {
      getPropertyValue: (k) => styles.get(k) || '',
      setProperty: (k, v) => styles.set(k, v),
    },
  };
  applyPlayerNameSizing(el, 'Uncle Bill');
  assert.equal(styles.get('--player-name-min'), '16px');
  assert.equal(styles.get('--player-name-scale'), '1');

  applyPlayerNameSizing(el, 'Uncle Bob');
  assert.equal(styles.get('--player-name-min'), '12px');
  assert.equal(styles.get('--player-name-scale'), '0.75');

  const fitted = fitPlayerNameToWidth('Grandma Margaret');
  assert.equal(fitted.clipped, true);
  assert.equal(evaluatePlayerName(fitted.value).fits, true);
});

test('Web editors and styles enforce centered static-width input and >= 12px display floor', () => {
  const sheetsCss = readFileSync(join(ROOT, 'web/styles/sheets.css'), 'utf8');
  const chromeCss = readFileSync(join(ROOT, 'web/styles/chrome.css'), 'utf8');
  const cardsCss = readFileSync(join(ROOT, 'web/styles/cards.css'), 'utf8');
  const pitchCss = readFileSync(join(ROOT, 'web/styles/pitch.css'), 'utf8');

  assert.match(sheetsCss, /\.fch-name-input\b[\s\S]*?text-align:\s*center/);
  assert.match(sheetsCss, /\.fch-name-input\b[\s\S]*?font-size:\s*var\(--player-name-min,\s*16px\)/);
  assert.match(chromeCss, /\.fch-seat-name\b[\s\S]*?max\(var\(--player-name-min,\s*12px\)/);
  assert.match(cardsCss, /\.paper-col-name\b[\s\S]*?max\(var\(--player-name-min,\s*12px\)/);
  assert.match(pitchCss, /\.pc-trick \.pc-player\b[\s\S]*?max\(var\(--player-name-min,\s*12px\)/);
});
