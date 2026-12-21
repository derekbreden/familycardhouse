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

async function seat(width, delayed = false) {
  const page = await browser.newPage({ viewport: { width, height: 820 } });
  page.setDefaultTimeout(30000);
  page.on('pageerror', error => errors.push(error.message));
  await page.addInitScript(delay => {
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
    if (delay) {
      const open = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
      navigator.mediaDevices.getUserMedia = async constraints => {
        await new Promise(resolve => setTimeout(resolve, 1600));
        return open(constraints);
      };
    }
  }, delayed);
  return page;
}

async function check(page, label, expected) {
  try {
    await page.waitForFunction(async ({ routes, visible }) => {
      const m = await window.measure();
      return m.visible === visible && m.paths.length === routes &&
        m.paths.every(path => path.audio > 0 && path.video > 0);
    }, expected, { timeout: 20000 });
    const baseline = await page.evaluate(() => window.measure());
    await page.waitForFunction(async last => {
      const now = await window.measure();
      return now.paths.length === last.paths.length && now.paths.every((p, i) =>
        p.audio > last.paths[i].audio && p.video > last.paths[i].video);
    }, baseline, { timeout: 10000 });
  } catch {
    throw new Error(label + ' did not deliver live media ' + JSON.stringify(await page.evaluate(() => window.measure())));
  }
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
    '--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream',
    '--mute-audio', '--disable-background-timer-throttling', '--disable-backgrounding-occluded-windows',
  ] });
  const desk = await seat(1280);
  const tablet = await seat(1024, true);
  const phone = await seat(390);
  await desk.goto(base);
  await desk.locator('#btn-host-drawer').click();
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
    p.waitForFunction(async () => (await window.measure()).visible === 2)));
  await check(phone, 'Other cameras while mine is off', { routes: 2, visible: 2 });
  await phone.locator('#vc-cam').click();
  await all();
  await phone.goto(invite, { waitUntil: 'domcontentloaded' });
  await phone.getByRole('button', { name: 'Return as Jo' }).click();
  await all();
  const { seat_token } = await (await fetch(new URL('/api/bootstrap', base))).json();
  const house = await (await fetch(new URL('/api/house', base), {
    headers: { Authorization: 'Bearer ' + seat_token },
  })).json();
  assert.equal(house.seats.length, 3);
  assert.equal(house.online_seat_ids.length, 3);
  assert.deepEqual(errors, []);
  console.log(channel, 'three seats passed delayed permission, listening, enabling tracks, camera off/on and same-seat return. All six audio and video paths advanced.');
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
