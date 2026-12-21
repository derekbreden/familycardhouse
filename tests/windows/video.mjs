// On-demand media rehearsal with real WebRTC, synthetic cameras and microphones.
// Keep invitations, media and network addresses out of the report.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { chromium } from 'playwright-core';

const dir = await mkdtemp(join(tmpdir(), 'fch-call-'));
const host = spawn(resolve(process.argv[2]), ['serve', '--house', join(dir, 'call.fchhouse'),
  '--port', '0', '--house-name', 'Sunday Test', '--host-name', 'Lou', '--offline-services'],
{ cwd: dir, stdio: ['ignore', 'pipe', 'inherit'] });
let browser;
const errors = [];

async function seat(width, permission = 'allow') {
  const page = await browser.newPage({ viewport: { width, height: 820 } });
  await page.context().grantPermissions(permission === 'camera-only' ? ['camera'] : ['camera', 'microphone']);
  page.setDefaultTimeout(30000);
  page.on('pageerror', error => errors.push(error.message));
  await page.addInitScript(permission => {
    window.WebSocket = class extends WebSocket {
      constructor(...args) {
        super(...args);
        window.houseSocket = this;
      }
    };
    const connections = new Set();
    window.RTCPeerConnection = class extends RTCPeerConnection {
      constructor(config) {
        super(config);
        connections.add(this);
      }
    };
    window.measure = async () => {
      const paths = [];
      for (const pc of connections) {
        if (pc.connectionState === 'closed') continue;
        const counts = { audio: 0, video: 0 };
        for (const s of (await pc.getStats()).values()) {
          if (s.type !== 'inbound-rtp') continue;
          if (s.kind === 'video') counts.video += s.framesDecoded || 0;
          if (s.kind === 'audio') counts.audio += s.packetsReceived || 0;
        }
        paths.push(counts);
      }
      const visible = [...document.querySelectorAll('.fch-seat-pod video')].filter(v =>
        !v.paused && v.videoWidth > 0 && v.getBoundingClientRect().width > 0).length;
      return { paths, visible };
    };
    const open = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    const gate = permission === 'hold' && new Promise(resolve => { window.allow = resolve; });
    window.requests = [];
    window.captured = [];
    navigator.mediaDevices.getUserMedia = async constraints => {
      window.requests.push(constraints);
      if (gate) await gate;
      if (permission === 'delay') await new Promise(resolve => setTimeout(resolve, 1600));
      const result = await open(constraints);
      window.captured.push(...result.getTracks());
      return result;
    };
  }, permission);
  return page;
}

// waitForFunction accepts a pending Promise as truthy. Evaluate getStats to
// completion before deciding whether the media has reached the expected state.
async function observe(page, label, matches, timeout = 20000) {
  const until = Date.now() + timeout;
  let sample;
  do {
    sample = await page.evaluate(() => window.measure());
    if (matches(sample)) return sample;
    await new Promise(resolve => setTimeout(resolve, 100));
  } while (Date.now() < until);
  throw new Error(label + ' did not deliver live media ' + JSON.stringify(sample));
}

async function check(page, label, { routes, visible }) {
  const baseline = await observe(page, label, m =>
    m.visible === visible && m.paths.length === routes &&
    m.paths.every(path => path.audio > 0 && path.video > 0));
  await observe(page, label, m =>
    m.visible === visible && m.paths.length === routes && m.paths.every((p, i) =>
      p.audio > baseline.paths[i].audio && p.video > baseline.paths[i].video), 10000);
}

try {
  const lines = createInterface({ input: host.stdout });
  let base;
  for await (const line of lines) {
    if (line.startsWith('Local: ')) { base = line.slice(7); break; }
  }
  assert.ok(base);
  const channel = process.platform === 'darwin' ? 'chrome' : 'msedge';
  browser = await chromium.launch({ channel, args: [
    '--use-fake-device-for-media-stream',
    '--mute-audio', '--disable-background-timer-throttling', '--disable-backgrounding-occluded-windows',
  ] });
  const desk = await seat(1280);
  const tablet = await seat(1024, 'delay');
  const phone = await seat(390);
  await desk.goto(base);
  await desk.locator('#btn-open-game').click();
  await desk.locator('#btn-invite').click();
  await desk.locator('#host-qr svg').waitFor();
  const invite = await desk.locator('#host-invite-url').inputValue();
  await desk.locator('#host-dialog').getByRole('button', { name: 'Done' }).click();
  await desk.locator('#btn-video-toggle').click();
  await desk.locator('#vc-cam').waitFor();

  for (const [page, name] of [[tablet, 'May'], [phone, 'Jo']]) {
    await page.goto(invite, { waitUntil: 'domcontentloaded' });
    await page.locator('#guest-name').fill(name);
    if (page === phone) {
      await page.locator('#door-auto-audio').uncheck();
      await page.locator('#door-auto-video').uncheck();
    }
    await page.locator('#btn-sit').click();
    await page.locator('#app-shell').waitFor();
  }
  await check(phone, 'Listening with both controls off', { routes: 2, visible: 2 });
  await phone.locator('#vc-mic').click();
  await phone.locator('#vc-cam').click();
  const all = async () => Promise.all([desk, tablet, phone].map((p, i) =>
    check(p, ['Laptop', 'Tablet', 'Phone'][i], { routes: 2, visible: 3 })));
  await all();
  await phone.locator('#vc-cam').click();
  await Promise.all([desk, tablet, phone].map(p =>
    observe(p, 'Camera off', m => m.visible === 2)));
  await check(phone, 'Other cameras while mine is off', { routes: 2, visible: 2 });
  await phone.locator('#vc-cam').click();
  await all();
  await phone.goto(invite, { waitUntil: 'domcontentloaded' });
  await phone.getByRole('button', { name: 'Return as Jo' }).waitFor();
  for (const id of ['#door-auto-audio', '#door-auto-video']) {
    assert.equal(await phone.locator(id).isChecked(), false, 'Returning changed the guest’s entry preference');
    await phone.locator(id).check();
  }
  await phone.getByRole('button', { name: 'Return as Jo' }).click();
  await all();
  const { seat_token } = await (await fetch(new URL('/api/bootstrap', base))).json();
  const headers = { Authorization: 'Bearer ' + seat_token };
  const snapshot = async () => (await fetch(new URL('/api/house', base), { headers })).json();
  const house = await snapshot();
  assert.equal(house.seats.length, 3);
  assert.equal(house.online_seat_ids.length, 3);

  // Interrupt the seat responsible for initiating each offer. Its peers must
  // lose the old paths, then receive live media without anyone tapping Join.
  const pages = new Map([['Lou', desk], ['May', tablet], ['Jo', phone]]);
  const order = house.seats.toSorted((a, b) => a.id < b.id ? -1 : 1);
  const interrupted = pages.get(order.at(-1).name);
  const witness = pages.get(order[0].name);
  const requests = await interrupted.evaluate(() => window.requests.length);
  await interrupted.evaluate(() => window.houseSocket.close());
  await observe(witness, 'Dropped socket', m => m.paths.length === 1);
  await interrupted.waitForFunction(() => window.houseSocket.readyState === WebSocket.OPEN);
  await all();
  assert.equal(await interrupted.evaluate(() => window.requests.length), requests);
  const returned = await snapshot();
  assert.equal(returned.online_seat_ids.length, 3);
  assert.ok(house.online_seat_ids.every(id => returned.online_seat_ids.includes(id)));

  const guest = async (name, permission) => {
    const page = await seat(390, permission);
    await page.goto(invite, { waitUntil: 'domcontentloaded' });
    await page.locator('#guest-name').fill(name);
    await page.locator('#btn-sit').click();
    await page.waitForFunction(() => window.requests.length && window.houseSocket?.readyState === WebSocket.OPEN);
    return page;
  };
  const moved = await guest('Rae', 'hold');
  const id = (await snapshot()).seats.find(seat => seat.name === 'Rae').id;
  const transfer = await fetch(new URL('/api/admin/takeover/' + id, base), { method: 'POST', headers });
  assert.equal(transfer.status, 200);
  await moved.locator('#door-status', { hasText: 'no longer on this device' }).waitFor();
  await moved.evaluate(() => window.allow());
  await moved.waitForFunction(() => window.captured.length);
  assert.deepEqual(await moved.evaluate(() => window.captured.filter(t => t.readyState === 'live').map(t => t.kind)),
    [], 'Granting permission after a seat transfer left capture active');
  assert.equal(await moved.evaluate(() => localStorage.getItem('fch_seat_token_v1') === null), true);
  assert.equal((await moved.evaluate(() => window.measure())).paths.length, 0);
  await moved.close();

  const camera = await guest('Bo', 'camera-only');
  await camera.locator('#vc-mic[aria-pressed="false"]').waitFor();
  assert.equal(await camera.locator('#vc-cam').getAttribute('aria-pressed'), 'true', 'A denied mic disabled the camera');
  assert.equal(await camera.evaluate(() => window.requests.filter(r => r.audio).length), 1, 'Retried a denied mic');
  await check(camera, 'Guest with microphone blocked', { routes: 3, visible: 4 });
  const captures = await camera.evaluate(() => window.requests.length);
  await camera.context().clearPermissions();
  await camera.context().grantPermissions([]);
  await camera.locator('#vc-cam[aria-pressed="false"]').waitFor();
  await check(camera, 'Camera permission revoked', { routes: 3, visible: 3 });
  assert.equal(await camera.evaluate(() => window.captured.every(t => t.readyState === 'ended')), true);
  assert.equal(await camera.evaluate(() => window.requests.length), captures, 'Retried a revoked permission');
  await camera.context().grantPermissions(['camera']);
  await camera.locator('#vc-cam').click();
  await Promise.all([desk, tablet, phone, camera].map(page =>
    observe(page, 'Camera on after explicit tap', m => m.visible === 4)));
  assert.equal(await camera.evaluate(() => window.requests.length), captures + 1);
  assert.deepEqual(errors, []);
  console.log(channel, 'All six media paths advanced after a dropped connection and same-seat return. Delayed permission, listening, camera controls, a blocked mic, camera revocation and a transfer during permission passed.');
} catch (error) {
  throw new Error(error.message.replace(/\/join\/[^\s"']+/g, '/join/[redacted]'));
} finally {
  await browser?.close();
  if (host.pid && host.exitCode === null) {
    const stopped = once(host, 'exit');
    host.kill();
    await stopped;
  }
  await rm(dir, { recursive: true, force: true, maxRetries: 3 });
}
