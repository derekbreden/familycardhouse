import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { copyFile, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { chromium } from 'playwright-core';

async function waitForUrl(host) {
  const lines = createInterface({ input: host.stdout });
  for await (const line of lines) {
    const match = line.match(/(http:\/\/127\.0\.0\.1:\d+)/);
    if (match) return match[1];
  }
  throw new Error('House server exited before printing its local URL');
}

async function main() {
  const dir = await mkdtemp(join(tmpdir(), 'Family Card House – Full '));
  const exe = join(dir, 'Family Card House.exe');
  const houseFile = join(dir, 'sunday.fchhouse');
  let host, browser;

  try {
    await copyFile(process.argv[2], exe);
    host = spawn(
      exe,
      [
        'serve',
        '--house', houseFile,
        '--port', '0',
        '--house-name', 'Sunday Windows House',
        '--host-name', 'Grandpa',
        '--offline-services',
      ],
      { cwd: dir, stdio: ['ignore', 'pipe', 'inherit'] },
    );

    const baseUrl = await Promise.race([
      waitForUrl(host),
      once(AbortSignal.timeout(15000), 'abort').then(() => {
        throw new Error('Timed out waiting for full house server URL');
      }),
    ]);

    browser = await chromium.launch({ channel: 'msedge', headless: true });
    console.log('Cloud Windows Full House E2E:', process.arch, 'Edge', browser.version());

    const errors = [];
    const openContextPage = async (viewport) => {
      const ctx = await browser.newContext({ viewport });
      const page = await ctx.newPage();
      page.setDefaultTimeout(15000);
      page.on('pageerror', (e) => errors.push(e.message));
      return { ctx, page };
    };

    // Seat 0: Host opens localhost directly (bootstraps cleanly on loopback)
    const hostSeat = await openContextPage({ width: 1280, height: 860 });
    await hostSeat.page.goto(baseUrl);
    await hostSeat.page.locator('#house-title', { hasText: 'Sunday Windows House' }).waitFor();
    await hostSeat.page.locator('#server-role-note', { hasText: 'This app makes your laptop the server.' }).waitFor();

    // Open host drawer and read invite URL
    await hostSeat.page.locator('#btn-host-drawer').click();
    const inviteUrl = await hostSeat.page.locator('#host-invite-url').inputValue();
    assert.ok(inviteUrl.includes('/join/'), `expected /join/ in ${inviteUrl}`);
    await hostSeat.page.locator('#host-dialog button[type="submit"]').click();

    // Seats 1..4: 4 isolated guests (seat 4 on mobile 360x760!) sit down via invite link
    const guestNames = ['May', 'Frank', 'Jo', 'Sam'];
    const guests = [];
    for (let i = 0; i < guestNames.length; i++) {
      const vp = i === 3 ? { width: 360, height: 760 } : { width: 1280, height: 800 };
      const g = await openContextPage(vp);
      await g.page.goto(inviteUrl);
      await g.page.locator('#doorway').waitFor();
      await g.page.locator('#guest-name').fill(guestNames[i]);
      await g.page.locator('#join-form button[type="submit"]').click();
      await g.page.locator('#app-shell').waitFor();
      guests.push(g);
    }
    console.log('All 5 isolated Edge sessions seated via doorway invite without accounts.');

    // Verify Personal Setup ("My setup") on mobile guest (left-handed + extra large)
    const mobile = guests[3].page;
    await mobile.locator('#btn-prefs').click();
    await mobile.locator('#pref-handedness').selectOption('left');
    await mobile.locator('#pref-index-size').selectOption('extra_large');
    await mobile.locator('#prefs-dialog button[type="submit"]').click();
    assert.equal(await mobile.evaluate(() => document.documentElement.dataset.handedness), 'left');

    // Cycle through all six games and verify calm Table Menu + live render across host + mobile guest!
    const games = ['Pitch', 'Tiles', 'Nerts', 'Rolling Green Shuffle', 'Cribbage', 'Bridge'];
    let verifiedExternalToggle = false;
    for (const gameName of games) {
      if (await hostSeat.page.locator('#btn-table-menu').isVisible()) {
        await hostSeat.page.locator('#btn-table-menu').click();
        if (!verifiedExternalToggle) {
          await hostSeat.page.locator('#menu-external-toggle').check();
          assert.equal(await hostSeat.page.locator('#vc-external-call').getAttribute('aria-pressed'), 'true');
          await hostSeat.page.locator('#menu-external-toggle').uncheck();
          assert.equal(await hostSeat.page.locator('#vc-external-call').getAttribute('aria-pressed'), 'false');
          verifiedExternalToggle = true;
        }
        await hostSeat.page.locator('#btn-back-lobby').click();
      }
      await hostSeat.page.locator('.game-card', { hasText: gameName }).click();
      await hostSeat.page.locator('#btn-start-game').click();
      await hostSeat.page.locator('#active-game-name', { hasText: gameName }).waitFor();
      await mobile.locator('#active-game-name', { hasText: gameName }).waitFor();
      console.log(`Verified live render across desktop + mobile Edge for: ${gameName}`);
    }

    assert.deepEqual(errors, [], `Unexpected page errors: ${errors.join('; ')}`);
    console.log('All 6 games, doorway invites, calm Table Menu, video controls, and personal prefs passed on Windows Edge.');
  } finally {
    await browser?.close();
    if (host?.pid && host.exitCode === null) {
      const stopped = once(host, 'exit');
      host.kill();
      await stopped;
    }
    await rm(dir, { recursive: true, force: true, maxRetries: 3 });
  }
}

main().catch((err) => {
  console.error(String(err.stack || err));
  process.exitCode = 1;
});
