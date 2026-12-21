import assert from 'node:assert/strict';
import test from 'node:test';
import { PERSONAL_PREFS_STORAGE_KEY } from '../dist/prefs.js';

test('a lost Android settings reply cannot stall solo play or overwrite later changes', { timeout: 5000 }, async t => {
  const calls = [];
  const writes = [];
  let finishFirst;
  const first = new Promise(resolve => { finishFirst = resolve; });
  const app = {
    async addListener(name) {
      calls.push(name);
      return { async remove() {} };
    },
  };
  let reads = 0;
  const prefs = {
    async get({ key }) {
      calls.push(key);
      if (++reads === 1) return first;
      return { value: JSON.stringify({ appearance: 'light', handedness: 'left' }) };
    },
    async set({ value }) { writes.push(JSON.parse(value)); },
  };
  globalThis.document = { getElementById: id => id === 'menu' ? {} : null };
  globalThis.window = { Capacitor: { Plugins: { App: app, Preferences: prefs } } };
  t.after(() => { delete globalThis.document; delete globalThis.window; });
  await import('../web/native.js');
  const bridge = await window.fchNativeReady;
  assert.deepEqual(calls, ['backButton', PERSONAL_PREFS_STORAGE_KEY, PERSONAL_PREFS_STORAGE_KEY, 'appUrlOpen']);
  assert.equal(window.__FCH_NATIVE_PREFS__.appearance, 'light');
  assert.equal(window.__FCH_NATIVE_PREFS__.handedness, 'left');
  assert.deepEqual(writes, []);
  await bridge.savePersonalPrefs({ ...window.__FCH_NATIVE_PREFS__, appearance: 'dark' });
  finishFirst({ value: JSON.stringify({ appearance: 'system' }) });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(writes.length, 1);
  assert.equal(window.__FCH_NATIVE_PREFS__.appearance, 'dark');
  assert.equal(window.__FCH_NATIVE_PREFS__.handedness, 'left');
});
