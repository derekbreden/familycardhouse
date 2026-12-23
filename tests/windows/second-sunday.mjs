// On demand with a built host and tests/windows dependencies installed:
// node tests/windows/second-sunday.mjs target/debug/family-card-house
// Chrome or Edge supplies synthetic cameras and microphones for the five browsers.
import { chromium } from 'playwright-core';
import { randomUUID } from 'node:crypto';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createInterface } from 'node:readline';
import { mkdtemp, rm } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { tmpdir } from 'node:os';
import { setTimeout as wait } from 'node:timers/promises';
const scratch = await mkdtemp(join(tmpdir(), 'fch-sunday-'));
const path = join(scratch, 'Sunday House.fchhouse');
let host, base, key, browser, desktop;
const errors = [];
const states = new Map();

const capture = async (page, moment) => {
  if (!process.env.FCH_SUNDAY_PROOF) return;
  for (const mode of ['light', 'dark']) {
    await page.emulateMedia({ colorScheme: mode });
    await page.waitForFunction((m) => document.documentElement.dataset.theme === m, mode);
    await page.screenshot({
      animations: 'disabled',
      path: join(process.env.FCH_SUNDAY_PROOF, moment + '-' + mode + '.png'),
    });
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth), 0);
  }
};

async function chair(name, width = 1280, height = 800) {
  const page = await browser.newPage({ viewport: { width, height }, storageState: states.get(name) });
  page.on('pageerror', (error) => errors.push(error.message));
  page.setDefaultTimeout(45000);
  await page.addInitScript(() => {
    const peers = new Set();
    window.RTCPeerConnection = class extends RTCPeerConnection {
      constructor(config) {
        super(config);
        peers.add(this);
        this.addEventListener('connectionstatechange', () => {
          if (this.connectionState === 'closed') peers.delete(this);
        });
      }
    };
    async function received(pc) {
      const counts = { audio: 0, video: 0 };
      for (const report of (await pc.getStats()).values()) {
        if (report.type !== 'inbound-rtp') continue;
        if (report.kind === 'audio') counts.audio += report.packetsReceived;
        if (report.kind === 'video') counts.video += report.framesDecoded;
      }
      return [pc, counts];
    }
    let baseline;
    window.mediaAdvancing = async (microphones) => {
      const connected = [...peers].filter(pc => pc.connectionState === 'connected');
      if (connected.length !== 4) {
        baseline = null;
        return false;
      }
      const current = new Map(await Promise.all(connected.map(received)));
      // Restarting can replace a connection even if the peer count stays at four.
      if (!baseline || connected.some(pc => !baseline.has(pc))) {
        baseline = current;
        return false;
      }
      if (!connected.every(pc => pc.connectionState === 'connected' &&
        current.get(pc).video > baseline.get(pc).video)) return false;
      if (connected.filter(pc => current.get(pc).audio > baseline.get(pc).audio).length < microphones) return false;
      baseline = null;
      return true;
    };
  });
  return page;
}

async function player(page, link, name, call = true) {
  await page.goto(link);
  if (states.has(name)) await page.locator('#btn-sit', { hasText: 'Join Pitch as ' + name }).waitFor();
  else await page.locator('#guest-name').fill(name);
  await page.locator('#door-auto-audio').setChecked(call);
  await page.locator('#door-auto-video').setChecked(call);
  await page.locator('#btn-sit').click();
}

const api = async (method, path, body, token = key) => {
  const response = await fetch(base + path, {
    method,
    headers: {
      'Content-Type': 'application/json',
      ...(token && { Authorization: 'Bearer ' + token }),
    },
    body: body && JSON.stringify(body),
  });
  if (!response.ok) throw new Error(`${method} ${path.split('?')[0]} returned ${response.status}`);
  return response.json();
};

async function start() {
  const port = base ? new URL(base).port : '0';
  base = null;
  desktop = randomUUID();
  host = spawn(
    resolve(process.argv[2]),
    [
      'serve',
      '--house',
      path,
      '--host-name',
      'Grandpa',
      '--house-name',
      'Sunday House',
      '--offline-services',
      '--port',
      port,
    ],
    { env: { ...process.env, FCH_DESKTOP_TOKEN: desktop } },
  );
  for await (const line of createInterface({ input: host.stdout })) {
    const url = line.match(/(http:\/\/127\.0\.0\.1:\d+)/)?.[1];
    if (url) {
      base = url;
      break;
    }
  }
  if (!base) throw new Error('The house stopped before announcing its address.');
  const bootstrap = await fetch(base + '/api/bootstrap', { headers: { 'X-Desktop-Token': desktop } });
  assert.equal(bootstrap.status, 200);
  key = (await bootstrap.json()).seat_token;
  return api('GET', '/api/house');
}

async function stop() {
  if (host?.pid && host.exitCode === null) {
    const stopped = once(host, 'exit');
    host.kill();
    await stopped;
  }
}

async function firstSunday() {
  await start();
  await api('PUT', '/api/admin/invitation', { game: 'pitch' });
  const opened = await api('GET', '/api/house');
  const credentials = new Map([[opened.your_seat_id, key]]);
  for (const name of ['May', 'Frank', 'Jo', 'Pat']) {
    const p = await chair(name);
    await player(p, opened.invite_url, name, false);
    await p.locator('#app-shell').waitFor();
    const token = await p.evaluate(() => localStorage.getItem('fch_seat_token_v1'));
    const seat = (await api('GET', '/api/house', null, token)).your_seat_id;
    credentials.set(seat, token);
    states.set(name, await p.context().storageState());
    await p.close();
  }
  for (let i = 0; i < 100 && (await api('GET', '/api/house')).online_seat_ids.length; i++) await wait(25);
  // Play the first match through the host with a repeatable shuffle. Leave the next
  // shuffle unseeded and save an explicit variation so a reset to defaults fails.
  const rules = { ...opened.saved_rules.pitch, enable_cut_ritual: false, allow_rewind: false };
  let { view } = await api('POST', '/api/game/start', { game_id: opened.game_id, game: 'pitch', rules: { ...rules, seed: 8 } });
  for (let n = 0; !view.finished && n < 300; n++) {
    const token = credentials.get(view.active_seats[0]) || key;
    const { legal_actions, state } = (await api('GET', '/api/house', null, token)).active_game;
    const moves = Object.fromEntries(legal_actions.allowed.map((move) => [move.action, move]));
    let action;
    if (moves.bid && !state.auction.high_bidder) action = { action: 'bid', amount: moves.bid.min_amount };
    else if (moves.pass) action = { action: 'pass' };
    else if (moves.choose_trump) action = { action: 'choose_trump', suit: 'hearts', call_partner_rank: 'ace' };
    else if (moves.discard)
      action = {
        action: 'discard',
        card_ids: moves.discard.discardable_card_ids.slice(0, moves.discard.min_cards),
      };
    else if (moves.announce_out) action = { action: 'announce_out' };
    else if (moves.play_card) action = { action: 'play_card', card_id: moves.play_card.playable_card_ids[0] };
    else if (moves.next_hand) action = { action: 'next_hand' };
    else throw new Error('Cannot finish the first match in phase ' + view.phase);
    ({ view } = await api('POST', '/api/game/action', { action, game_id: opened.game_id }, token));
  }
  assert.ok(view.finished);
  console.log('Finished a five-handed Pitch game in', view.version, 'moves.');
  await api('PUT', '/api/admin/rules/pitch', rules);
  await api('PUT', '/api/admin/admission', { require_host_admission: true });
  await stop();
  const reopened = await start();
  assert.equal(reopened.active_game.finished, true);
  assert.deepEqual(reopened.saved_rules.pitch, rules);
  console.log('House, players, rules and final scores survived process restart.');
  assert.ok(!reopened.invite_url);
  const stale = await chair('Jo', 390, 844);
  await stale.goto(opened.invite_url);
  await stale.locator('#door-status', {hasText: 'invitation has ended'}).waitFor();
  assert.ok(await stale.locator('#btn-sit').isHidden());
  await capture(stale, '00-old-link');
  await stale.close();
  return reopened;
}

async function liveCameras(page, count) {
  await page.waitForFunction(
    (expected) =>
      [...document.querySelectorAll('#seats-list video')].filter(
        (v) => !v.paused && v.videoWidth > 0 && v.getBoundingClientRect().width > 0,
      ).length === expected,
    count,
  );
}

async function checkCall(pages, muted) {
  await Promise.all(pages.map(async (page, index) => {
    await page.waitForFunction(() => [...document.querySelectorAll('.workspace video')].filter(
      v => !v.paused && v.videoWidth && v.getBoundingClientRect().width).length === 5);
    const microphones = page === muted ? 4 : 3;
    const deadline = Date.now() + 45000;
    // This Playwright version treats a pending Promise as a successful predicate.
    while (Date.now() < deadline) {
      if (await page.evaluate(count => window.mediaAdvancing(count), microphones)) return;
      await wait(250);
    }
    throw new Error(`Seat ${index + 1} did not receive four advancing videos and ${microphones} microphones`);
  }));
}

async function finishTogether(pages, muted, house) {
  const { choose } = await import('../../web/solo/opponents.mjs');
  const hostPage = pages[0];
  const credentials = new Map([[house.your_seat_id, key]]);
  for (const p of pages.slice(1)) {
    const token = await p.evaluate(() => localStorage.getItem('fch_seat_token_v1'));
    const seat = (await api('GET', '/api/house', null, token)).your_seat_id;
    credentials.set(seat, token);
  }
  assert.equal(credentials.size, 5);

  let view = house.active_game;
  for (let turn = 0; !view.finished && turn < 1800; turn++) {
    const token = credentials.get(view.active_seats[0]);
    assert.ok(token, 'A player at the table must own the next move');
    const own = (await api('GET', '/api/house', null, token)).active_game;
    const action = own.phase === 'hand_summary' ? { action: 'next_hand' } : choose(own);
    assert.ok(action, 'Missing move in ' + own.phase);
    ({ view } = await api('POST', '/api/game/action', { action, game_id: house.game_id, expected_version: own.version }, token));
    // Keep the five video renderers caught up with the accelerated game.
    await wait(70);
  }
  assert.ok(view.finished);
  const again = hostPage.locator('.deal-again');
  await again.waitFor();
  const ended = await api('GET', '/api/house');
  assert.equal(ended.history.length, house.history.length + 1);
  assert.equal(ended.online_seat_ids.length, 5);
  for (const p of pages.slice(1)) {
    await p.locator('.pc-victory').waitFor();
    assert.equal(await p.locator('.deal-again').count(), 0);
  }
  await checkCall(pages, muted);
  await capture(hostPage, '09-finish');
  await capture(muted, '09-phone');
  for (const p of pages) await p.evaluate(() => {
    window.connections = [...document.querySelectorAll('.workspace video')].map(v => v.srcObject);
  });
  await again.click();
  await hostPage.locator('.game-card[data-game=tiles]').click();
  await hostPage.locator('#btn-open-game').click();
  await muted.locator('#btn-join-game', { hasText: 'Join Tiles' }).waitFor();
  assert.equal((await api('GET', '/api/house')).playing_seat_ids.length, 1);
  await capture(muted, '10-offer');
  await pages[1].locator('#btn-join-game').click();
  await hostPage.locator('#btn-start-game', {hasText:'Start for 2'}).click();
  for (const p of pages.slice(0, 2)) {
    await p.locator('.tile-rack .tile-piece').first().waitFor();
    assert.equal(await p.locator('.tile-rack .tile-piece').count(), 7);
    assert.equal(await p.locator('#visitors video').count(), 3);
  }
  for (const p of pages.slice(2)) {
    await p.locator('#deal-status', {hasText:'In progress'}).waitFor();
    const token = await p.evaluate(() => localStorage.getItem('fch_seat_token_v1'));
    assert.equal((await api('GET', '/api/house', null, token)).active_game, null);
    assert.equal(await p.locator('.tile-rack, .pc-held').count(), 0);
  }
  await checkCall(pages, muted);
  for (const p of pages) assert.ok(await p.evaluate(() => {
    const current = [...document.querySelectorAll('.workspace video')].map(v => v.srcObject);
    return window.connections.length === 5 && window.connections.every(stream => stream && current.includes(stream));
  }));
  await muted.locator('#vc-mic[aria-pressed=false]').waitFor();
  await capture(hostPage, '11-tiles');
  await capture(pages[1], '11-may');
  await capture(muted, '11-visitor');
  await muted.getByRole('button', { name: 'Leave table and call' }).click();
  await muted.getByRole('button', { name: 'Stay', exact: true }).click();
  await muted.locator('#vc-mic[aria-pressed=false]').waitFor();
  await hostPage.locator('#btn-table-menu').click();
  await hostPage.locator('#menu-score').click();
  const history = hostPage.locator('.past-games details');
  await history.nth(1).waitFor();
  assert.equal(await history.count(), ended.history.length);
  await history.first().locator('summary').click();
  const winner = ended.history.at(-1).results.find(row => row.won);
  assert.equal(await history.first().locator('.won').innerText(), String(winner.score));
  await capture(hostPage, '12-two-scores');
  await hostPage.locator('.paper-done').click();
  await hostPage.locator('#menu-exit').click();
  await hostPage.locator('#confirm-choice .btn').click();
  await hostPage.locator('#btn-open-game').waitFor();
  await checkCall(pages, muted);
  console.log('Pitch finished. Two opted into Tiles. Three kept talking without racks. All five kept the same streams and both scores.');
}

async function secondSunday(saved) {
  const hostPage = await chair('Grandpa');
  await hostPage.goto(base + '/#desktop_token=' + desktop);
  const startButton = hostPage.locator('#btn-start-game');
  const returnButton = hostPage.locator('#btn-return-table');
  await hostPage.locator('#lobby-view').waitFor();
  await hostPage.locator('#rules-summary', { hasText: '13-point to 52' }).waitFor();
  await capture(hostPage, '01-reopened');
  await returnButton.click();
  await capture(hostPage, '01-score');
  await hostPage.locator('#btn-table-menu').click();
  await hostPage.locator('#menu-exit').click();
  await hostPage.locator('#btn-open-game').click();
  await hostPage.locator('#btn-invite').click();
  await hostPage.locator('#host-qr svg').waitFor();
  const invite = await hostPage.locator('#host-invite-url').inputValue();
  assert.ok(invite && invite !== saved.invite_url);
  assert.equal(await hostPage.locator('#host-require-admit').isChecked(), true);
  await hostPage.locator('#invite-count input[value="5"]').check();
  await hostPage.fill('#invite-title', 'Sunday Pitch');
  await hostPage.click('#invite-save');
  await hostPage.locator('#host-link-status', { hasText: 'updated' }).waitFor();
  assert.equal(await hostPage.inputValue('#host-invite-url'), invite);
  await hostPage.locator('#host-dialog .sheet-head button').click();
  await hostPage.locator('#btn-video-toggle').click();
  const pages = [hostPage];
  for (const [name, w, h] of [
    ['May', 1024, 768],
    ['Frank', 1152, 768],
    ['Jo', 390, 844],
  ]) {
    const page = await chair(name, w, h);
    pages.push(page);
    await player(page, invite, name);
    await page.locator('#lobby-view').waitFor();
  }
  await hostPage.locator('#rules-partners', { hasText: 'Fixed partners' }).waitFor();
  assert.equal(await startButton.innerText(), 'Deal for 4');
  await liveCameras(hostPage, 4);
  await capture(hostPage, '02-four');
  await capture(pages.at(-1), '02-phone');
  const late = await chair('Sam', 375, 812);
  await late.goto(invite);
  await late.locator('#door-game', { hasText: 'Sunday Pitch' }).waitFor();
  await late.locator('#door-rules', { hasText: '5 expected · 13-point to 52' }).waitFor();
  assert.equal(await late.locator('#door-art .paper').count(), 3);
  await late.locator('#guest-name').fill('Sam');
  await capture(late, '03-invited');
  await late.locator('#btn-sit').click();
  await late.locator('#door-status', { hasText: 'Waiting' }).waitFor();
  await late.reload();
  await late.locator('#door-status', { hasText: 'Waiting' }).waitFor();
  await capture(late, '03-waiting');
  assert.equal((await api('GET', '/api/house')).pending_admissions.length, 1);
  await hostPage.locator('#admissions-box', { hasText: 'Sam' }).waitFor();
  await capture(hostPage, '03-knock');
  await hostPage.locator('#admissions-box').getByRole('button', { name: 'Let Sam in' }).click();
  await hostPage.locator('#rules-partners', { hasText: 'Call a partner' }).waitFor();
  assert.equal(await startButton.innerText(), 'Deal for 5');
  pages.push(late);
  for (const p of pages) {
    await liveCameras(p, 5);
  }
  console.log('Five seats have five live camera streams before dealing.');
  await capture(hostPage, '04-five');
  await capture(late, '04-phone');
  let deals = 0;
  hostPage.on('request', (r) => {
    if (r.url().endsWith('/api/game/start')) deals++;
  });
  await startButton.dblclick();
  for (const p of pages) {
    await p.locator('.pc-turn').waitFor();
    assert.equal(await p.locator('.pc-held').count(), 9);
  }
  await capture(hostPage, '05-table');
  await hostPage.locator('.pc-scores').click();
  const previous = hostPage.locator('.past-games details').first();
  await previous.locator('summary').click();
  const record = saved.history.at(-1);
  assert.equal(await previous.locator('dd').count(), 5);
  const winner = record.results.find(row => row.won);
  assert.ok((await previous.innerText()).includes(winner.names[0] + ' won'));
  assert.equal(await previous.locator('.won').innerText(), String(winner.score));
  await capture(hostPage, '05-previous');
  await hostPage.locator('.paper-done').click();
  const cards = () => hostPage.locator('.pc-held').evaluateAll((els) => els.map((n) => n.dataset.card));
  const hand = await cards();
  const deal = (await api('GET', '/api/house')).active_game;
  const { seed, ...dealRules } = deal.state.rules;
  assert.ok(seed == null);
  assert.deepEqual(dealRules, saved.saved_rules.pitch);
  assert.equal(deal.state.rules.points_mode, 'thirteen');
  assert.equal(deal.state.rules.target_score, 52);
  assert.equal(deal.state.rules.call_partner, true);
  assert.equal(deal.state.seats.length, 5);
  assert.equal(deals, 1);
  await hostPage.locator('#btn-table-menu').click();
  await capture(hostPage, '06-menu');
  await hostPage.locator('#menu-exit').click();
  await hostPage.locator('#confirm-choice').waitFor();
  await capture(hostPage, '06-end');
  await pages[1].locator('.bid-btn').first().click();
  await hostPage.getByRole('button', { name: 'Keep playing' }).click();
  await hostPage.getByRole('button', { name: 'Back to table' }).click();
  await hostPage.locator('.pc-bid').first().waitFor();
  assert.deepEqual(await cards(), hand);
  const latest = (await api('GET', '/api/house')).active_game;
  assert.equal(latest.version, deal.version + 1);
  assert.equal(deals, 1);
  await capture(hostPage, '07-after-bid');
  const sameCards = async (p) => p.locator('.pc-held').evaluateAll((els) => els.map(n => n.dataset.card));
  const samsHand = await sameCards(late);
  assert.equal(samsHand.length, 9);
  await late.click('#vc-mic');
  await late.locator('#vc-mic[aria-pressed=false]').waitFor();
  await stop();
  const restarted = await start();
  assert.deepEqual(restarted.active_game, latest);
  await checkCall(pages, late);
  await late.locator('#vc-mic[aria-pressed=false]').waitFor();
  assert.deepEqual(await sameCards(late), samsHand);
  await capture(late, '07-returned-muted');
  console.log('Video frames and audio packets are advancing at all five seats after restarting. Sam kept the same nine cards and mute.');
  if (process.argv.includes('--finish')) {
    await finishTogether(pages, late, restarted);
    assert.deepEqual(errors, []);
    return;
  }
  for (const p of pages) await p.close();
  await stop();
  const again = await start();
  assert.deepEqual(again.active_game, latest);
  const resume = await chair('Grandpa');
  await resume.goto(base + '/#desktop_token=' + desktop);
  await resume.locator('.pc-turn').waitFor();
  assert.deepEqual(await resume.locator('.pc-held').evaluateAll((els) => els.map((n) => n.dataset.card)), hand);
  assert.deepEqual(errors, []);
  await capture(resume, '08-restored');
  console.log('One start, nine cards per seat, one bid and the same hand after the second restart.');
}
try {
  browser = await chromium.launch({
    channel: process.platform === 'win32' ? 'msedge' : 'chrome',
    args: ['--mute-audio', '--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'],
  });
  const saved = await firstSunday();
  await secondSunday(saved);
} finally {
  await browser?.close();
  await stop();
  await rm(scratch, { recursive: true, force: true });
}
