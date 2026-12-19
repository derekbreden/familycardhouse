import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { copyFile, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { chromium } from 'playwright-core';

const names = ['Grandpa', 'May', 'Frank', 'Jo', 'Sam'];
const initial = [['King', '9'], ['10', '5'], ['8', 'Queen'], ['6', '7'], ['Ace', '4']];
const button = (page, rank) => page.getByRole('button', { name: 'Play ' + rank + ' of hearts', exact: true });

async function linksFrom(host) {
  const links = [];
  const lines = createInterface({ input: host.stdout });
  for await (const line of lines) {
    const match = line.match(/^(\w+): (http:\/\/127\.0\.0\.1:\d+\/#([a-f0-9]{32}))$/);
    if (!match) continue;
    assert.equal(match[1], names[links.length]);
    links.push(match[2]);
    if (links.length === 5) break;
  }
  assert.equal(new Set(links).size, 5);
  assert.equal(new Set(links.map(link => new URL(link).origin)).size, 1);
  return links;
}

async function expectHand(page, ranks) {
  const labels = await page.locator('.hand .card').evaluateAll(cards =>
    cards.map(card => card.getAttribute('aria-label').replace(/^Play /, '')));
  assert.deepEqual(labels, ranks.map(r => r + ' of hearts'));
}

// Hold a real refresh request until the first click. A click made while the
// host is updating the view must still reach the host once, at its original turn.
async function playDuringRefresh(page) {
  let release;
  const gate = new Promise(resolve => { release = resolve; });
  let signal;
  const entered = new Promise(resolve => { signal = resolve; });
  await page.route('**/api/state', async route => {
    signal();
    await gate;
    await route.continue();
  }, {times: 1});
  const timeout = AbortSignal.timeout(12000);
  try {
    await Promise.race([entered, once(timeout, 'abort').then(() => { throw new Error('Missing refresh'); })]);
    await button(page, 'King').click();
  } finally {
    release();
  }
}

async function play(browser, links) {
  const errors = [];
  const pages = await Promise.all(links.map(async (link, i) => {
    const page = await browser.newPage({ viewport: i === 4
      ? {width: 360, height: 760} : {width: 1280, height: 800} });
    page.setDefaultTimeout(12000);
    page.on('pageerror', error => errors.push(error.message));
    await page.goto(link);
    await page.getByText('Playing as ' + names[i], {exact:true}).waitFor();
    await expectHand(page, initial[i]);
    assert.equal(await page.locator('.hand button').count(), i === 0 ? 2 : 0);
    return page;
  }));
  console.log('All five isolated seats saw their own cards. Only Grandpa could play.');

  const guest = pages[4];
  await guest.context().setOffline(true);
  await guest.locator('#table[data-offline]').waitFor();
  await playDuringRefresh(pages[0]);
  await button(pages[1], '10').waitFor();
  await expectHand(pages[0], ['9']);
  console.log('The king reached the table despite an unfinished refresh.');

  await pages[0].reload();
  await pages[0].getByText('May to play.', {exact:true}).waitFor();
  await expectHand(pages[0], ['9']);
  for (const [seat, rank] of [[1,'10'], [2,'8'], [3,'6']]) {
    await button(pages[seat], rank).click();
  }
  await pages[3].getByText('Sam to play.', {exact:true}).waitFor();
  await guest.context().setOffline(false);
  await button(guest, '4').waitFor();
  await expectHand(guest, initial[4]);
  assert.equal(await guest.locator('.seats .card').count(), 4);
  console.log('The host seat survived reload. The offline guest caught up on all four plays.');

  for (const [seat, rank] of [[4,'4'], [0,'9'], [1,'5'], [2,'Queen'], [3,'7'], [4,'Ace']]) {
    await button(pages[seat], rank).click();
  }
  for (const [seat, page] of pages.entries()) {
    await page.getByText('That’s the hand.', {exact:true}).waitFor();
    assert.deepEqual(await page.locator('.ranks').allTextContents(), ['K  10  8  6  4', '9  5  Q  7  A']);
    assert.deepEqual(await page.locator('.summary b').allTextContents(),
      [0,4].map(winner => (seat === winner ? 'You' : names[winner]) + ' won'));
    assert.equal(await page.locator('.hand button').count(), 0);
  }
  assert.deepEqual(errors, []);
  console.log('Both tricks, winners and end of play agreed in every seat.');
}

async function main() {
  const dir = await mkdtemp(join(tmpdir(), 'Family Card House – Sunday '));
  const exe = join(dir, 'Family Card House.exe');
  let host, browser;
  try {
    await copyFile(process.argv[2], exe);
    host = spawn(exe, [], {cwd:dir, stdio:['ignore','pipe','inherit']});
    const links = await Promise.race([
      linksFrom(host),
      once(AbortSignal.timeout(15000), 'abort').then(() => { throw new Error('Seat links unavailable'); }),
    ]);
    browser = await chromium.launch({channel: 'msedge', headless:true});
    console.log('Cloud Windows', process.arch, 'Edge', browser.version());
    await play(browser, links);
  } finally {
    await browser?.close();
    if (host?.pid && host.exitCode === null) {
      const stopped = once(host, 'exit');
      host.kill();
      await stopped;
    }
    await rm(dir, { recursive:true, force:true, maxRetries:3 });
  }
}

main().catch(error => {
  console.error(String(error.stack || error).replace(/#[0-9a-f]{32}/gi, '#[seat]'));
  process.exitCode = 1;
});
