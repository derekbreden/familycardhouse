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

async function checkCameraNames(page, seats) {
  const cameras = page.locator('#game-root .fch-seat-video-frame');
  await cameras.first().waitFor();
  assert.equal(await cameras.count(), seats);
  const misplaced = await cameras.evaluateAll(frames => frames.flatMap((frame, i) => {
    const video = frame.querySelector('.fch-seat-video-inner').getBoundingClientRect();
    const visible = el => el.checkVisibility({ opacityProperty: true, visibilityProperty: true });
    const islands = [...frame.querySelectorAll('.fch-seat-name')].filter(visible);
    const labels = [...frame.querySelectorAll('.pc-turn, .fch-seat-name-text, .tile-label')].filter(visible);
    if (islands.length !== 1 || labels.length !== 1 || !labels[0].innerText.trim()) return [i + 1];
    const name = islands[0].getBoundingClientRect();
    return name.width > 0 && name.height > 0 && name.top >= video.top &&
      name.left >= video.left - 0.5 && name.right <= video.right + 0.5 &&
      Math.abs(name.bottom - video.bottom) < 0.5 &&
      Math.abs(name.left + name.right - video.left - video.right) < 1 ? [] : [i + 1];
  }));
  assert.deepEqual(misplaced, [], 'Each video needs one centered name flush with its bottom edge');
}

async function playTiles(pages) {
  for (const page of pages) {
    await page.locator('.tiles-score.is-self').waitFor();
    const table = await page.evaluate(() => {
      const box = selector => document.querySelector(selector).getBoundingClientRect();
      const board = box('.tiles-board-wrap'), rack = box('.tile-rack'), bag = box('.tiles-bag');
      const center = (rack.left + bag.right) / 2;
      return {
        slots: document.querySelectorAll('.tiles-slot').length,
        cameras: document.querySelectorAll('.tiles-place .fch-seat-video-inner').length,
        rackUnderBoard: rack.top > board.bottom && Math.abs(center - (board.left + board.right) / 2) < 2,
        bagBesideRack: bag.left > rack.right && bag.top < rack.bottom,
        startClose: box('.tiles-board').width > board.width,
      };
    });
    assert.deepEqual(table, { slots: 7, cameras: 2, rackUnderBoard: true, bagBesideRack: true, startClose: true });
    await page.locator('.tiles-zoom-btn').click();
    await page.waitForFunction(() => {
      const frame = document.querySelector('.tiles-board-window');
      return frame.scrollWidth <= frame.clientWidth + 1 && frame.scrollHeight <= frame.clientHeight + 1;
    });
    await page.locator('.tiles-zoom-btn').click();
  }
  const myTurn = page => page.locator('.tiles-score.is-self[aria-current="true"]');
  const first = (await myTurn(pages[0]).count()) ? 0 : 1;
  for (const player of [first, 1 - first]) {
    await myTurn(pages[player]).waitFor();
    const active = await pages[player].locator('.tiles-score.is-self').getAttribute('data-seat');
    for (const page of pages) {
      await page.locator(`.tiles-score[data-seat="${active}"] .tiles-turn`).waitFor();
      assert.equal(await page.locator('.tiles-turn:visible').count(), 1);
      const inks = await page.locator('.tiles-score').evaluateAll(buttons => buttons.map(button => ({
        active: button.getAttribute('aria-current') === 'true',
        line: getComputedStyle(button.closest('.tiles-place')).borderBottomColor,
        name: getComputedStyle(button.closest('.tiles-place').querySelector('.fch-seat-name')).color,
        score: getComputedStyle(button.querySelector('.tiles-score-total')).color,
      })));
      const waiting = inks.find(s => !s.active);
      assert.equal(waiting.name, waiting.line);
      assert.equal(waiting.score, waiting.line);
      assert.notEqual(inks.find(s => s.active).score, waiting.score);
    }
    if (player === first) {
      await pages[player].locator('#btn-table-menu').click();
      await pages[player].locator('#table-menu-dialog button[data-menu-icon="pass"]').click();
      await pages[player].locator('#confirm-choice button.primary').click();
    }
  }
  for (const page of pages) {
    await page.locator('.tiles-score.is-self').click();
    await page.locator('.paper-pad-backdrop .paper-done').click();
  }
}

async function playPitch(pages) {
  const readyHands = () => Promise.all(pages.map(p => p.evaluate(() => {
    const hand = document.querySelector('.pc-hand');
    if (!hand || getComputedStyle(hand, '::before').content !== 'none') throw Error('Expected plain felt');
    let ready = false;
    for (const card of hand.querySelectorAll('.pc-held')) {
      const legal = !hand.inert && !card.disabled;
      const paper = card.querySelector('.pc-paper');
      const edge = getComputedStyle(paper, '::before').content !== 'none';
      const tab = getComputedStyle(card.querySelector('.pc-play')).display !== 'none';
      const chosen = card.classList.contains('chosen');
      const burning = card.classList.contains('pc-burning');
      const dashed = getComputedStyle(paper, '::after').borderTopStyle === 'dashed';
      const brightness = burning ? 0.72 : legal ? 1.028 : 0.855;
      if (edge !== (legal && !chosen) || tab !== (legal && chosen) ||
          dashed !== burning || (burning && (!card.disabled || chosen)) ||
          !getComputedStyle(paper).filter.includes(`brightness(${brightness})`)) {
        throw Error('Wrong cue for ' + card.getAttribute('aria-label'));
      }
      ready ||= legal;
    }
    return ready;
  })));
  const active = selector => Promise.any(pages.map(async page => {
    const button = page.locator(selector).first();
    await button.waitFor();
    return button;
  })).catch(async error => {
    const turns = await Promise.all(pages.map(page => page.evaluate(() => ({
      phase: document.querySelector('.pitch-surface')?.dataset.phase,
      turn: document.querySelector('.pc-turn')?.textContent,
      choices: [...document.querySelectorAll('.pc-center button:enabled')].map(b => b.textContent.trim()),
    }))));
    throw new Error(`No active ${selector} in ${JSON.stringify(turns)}`, { cause: error });
  });
  for (const page of pages) {
    await page.locator('.pc-turn').waitFor();
    await page.locator('.pc-held').first().waitFor();
    await page.waitForFunction(() => document.querySelector('.pc-held')?.clientHeight > 0);
    assert.equal(await page.locator('.pc-seats > .pc-chair:last-child.pc-video-self').count(), 1);
    await checkCameraNames(page, pages.length);
    const geometry = await page.evaluate(() => {
      const boxes = selector => Array.from(document.querySelectorAll(selector), el => el.getBoundingClientRect())
        .filter(b => b.width > 0 && b.height > 0);
      const frames = boxes('.pc-seats .fch-seat-video-inner');
      const labels = boxes('.pc-name:not(.pc-caption *),.pc-turn:not(.pc-caption *),.pc-bid,.pc-slip,.pc-backs:not(.pc-seats *),.pc-scores');
      // On wide seats the backs share the caption. On phones they peek out behind the video.
      const misplaced = [...document.querySelectorAll('.pc-seats .pc-backs')].some(fan => {
        const box = fan.getBoundingClientRect();
        const chair = fan.closest('.pc-chair');
        const frame = chair.querySelector('.fch-seat-video-inner').getBoundingClientRect();
        const caption = fan.closest('.pc-caption')?.getBoundingClientRect();
        if (caption) return box.top < caption.top || box.left < caption.left ||
          box.right > caption.right || box.bottom > caption.bottom;
        return box.bottom <= frame.bottom || (box.top < frame.bottom &&
          Number(getComputedStyle(fan).zIndex) >= Number(getComputedStyle(chair.querySelector('.fch-seat-pod')).zIndex));
      });
      return {
        cameras: frames.length, shapes: new Set(frames.map(f => [f.width, f.height].join('/'))).size,
        obscured: misplaced || frames.some(f => labels.some(l => l.left < f.right && f.left < l.right && l.top < f.bottom && f.top < l.bottom)),
        backs: boxes('.pc-backs .back').length, hands: boxes('.pc-held').length,
      };
    });
    assert.deepEqual(geometry, { cameras: 5, shapes: 1, obscured: false, backs: 36, hands: 9 });
  }
  assert.deepEqual(await readyHands(), pages.map(() => false));
  for (let bid = 0; bid < 5; bid++) {
    const button = await active(bid === 0 ? '.bid-btn' : '.bid-pass-btn');
    await button.click();
    await button.waitFor({state:'detached'});
  }
  const hearts = await active('.pc-suits button:nth-child(3)');
  const bidder = hearts.page();
  await hearts.click();
  const commit = bidder.locator('.pc-commit');
  await commit.click();
  await bidder.locator('.pc-rank').first().click();
  await commit.click();
  await commit.waitFor({state:'detached'});
  // A deal with more protected trumps than slots pauses for a discard.
  const discard = '.pitch-surface:has(.pitch-two-tier) .bid-well button.primary:enabled';
  let card = await active(`.pc-held:enabled, ${discard}`);
  for (let i = 0; i < pages.length && await card.evaluate(b => b.matches('button.primary')); ++i) {
    await card.click();
    await card.waitFor({state:'detached'});
    card = await active(`.pc-held:enabled, ${discard}`);
  }
  assert.ok(await card.evaluate(b => b.classList.contains('pc-held')));
  const page = card.page();
  await page.locator('.pc-hand:not([inert]) .pc-held:enabled').first().waitFor();
  await page.waitForFunction(() => getComputedStyle(document.querySelector('.pc-held:enabled .pc-paper'))
    .filter.includes('brightness(1.028)'));
  assert.deepEqual(await readyHands(), pages.map(p => p === page));
  const original = await card.boundingBox();
  const x = original.x + original.width * 0.16, y = original.y + original.width * 0.22;
  const target = await card.getAttribute('data-card');
  await page.mouse.click(x, y);
  const picked = page.locator('.pc-held.chosen');
  await picked.locator('.pc-play').waitFor();
  const id = await picked.getAttribute('data-card');
  assert.equal(id, target, 'The exposed top-left corner must select its own card');
  await page.locator('#btn-table-menu').click();
  const menu = page.locator('#table-menu-dialog');
  await menu.getByRole('button', { name: 'Score sheet', exact: true }).click();
  await page.locator('.paper-done').click();
  await menu.getByRole('button', { name: 'Back to table' }).click();
  assert.equal(await picked.getAttribute('data-card'), id);
  await page.waitForTimeout(1700);
  assert.deepEqual(await picked.boundingBox(), original);
  assert.deepEqual(await readyHands(), pages.map(p => p === page));
  await page.mouse.click(x, y);
  for (const guest of pages) await guest.locator(`.pt-spot[data-card="${id}"]`).waitFor();
  // A player who received no trumps has no place in the trick.
  const played = [id];
  while (played.length < pages.length) {
    const next = await active('.pc-hand:not([inert]) .pc-held:enabled, .pc-holding .pc-trick, .pc-collected');
    if (!(await next.evaluate(el => el.classList.contains('pc-held')))) break;
    const cardId = await next.getAttribute('data-card');
    assert.ok(!played.includes(cardId));
    await next.dblclick();
    played.push(cardId);
    for (const guest of pages) await guest.locator(`.pt-spot[data-card="${cardId}"]`).waitFor();
  }
  const pile = page.locator('.pc-open-trick');
  await pile.click();
  const review = page.getByRole('dialog', { name: 'Tricks this hand' });
  await review.getByText(/won trick 1/).waitFor();
  assert.deepEqual(await review.locator('.pt-spot').evaluateAll(els => els.map(el => el.dataset.card)), played);
  await review.getByRole('button', { name: 'Done' }).click();
  console.log('Pitch auction, partner call, camera order, slow second click and trick review passed.');
}

// Inspect the actual paper sent to the browser, independent of the chosen playing hand.
async function printedFace(card) {
  return card.evaluate(el => {
    const paper = el.querySelector('i + i');
    const image = getComputedStyle(paper).backgroundImage;
    const svg = decodeURIComponent(image.slice(image.indexOf(',') + 1, image.lastIndexOf('"')));
    const proof = document.createElement('div');
    proof.style.cssText = 'position:fixed;left:-500px;top:0;width:180px;visibility:hidden';
    proof.innerHTML = svg;
    document.body.append(proof);
    try {
      const ends = proof.querySelector('.pc-indices').children;
      if (ends.length !== 2) throw new Error('A card must carry both corners');
      const marks = Array.from(ends, end => end.querySelector('text, path'));
      const [a, b] = marks.map(mark => mark.getCTM());
      const box = marks[0].getBBox();
      const center = new DOMPoint(box.x + box.width / 2, box.y + box.height / 2).matrixTransform(a);
      if (center.x >= 60 || center.y >= 82) throw new Error('Missing top-left index');
      const sum = ['a', 'b', 'c', 'd', 'e', 'f'].map(key => a[key] + b[key]);
      if (sum.some((n, i) => Math.abs(n - [0, 0, 0, 0, 180, 252][i]) > 0.01)) {
        throw new Error('The opposite index must be an exact half-turn of the first');
      }
      return svg;
    } finally {
      proof.remove();
    }
  });
}

async function playRollingGreen(pages, capture = false) {
  await pages[0].getByRole('button', { name: 'Deal 3 each' }).click();
  const top = '.rg-card[data-zone=top]:enabled';
  const mine = '.rg-card[data-zone=mine]';
  const drawn = mine + '[aria-label$="just drawn"]';
  await Promise.all(pages.map(p => p.locator(mine).nth(2).waitFor()));
  const player = (await pages[0].locator(top).count()) ? pages[0] : pages[1];
  const other = pages.find(p => p !== player);
  const print = await printedFace(player.locator(top));
  await player.locator(top).click();
  await player.locator('.rg-press', { hasText: 'Take' }).click();
  await player.locator(drawn).waitFor();
  assert.equal(await printedFace(player.locator(drawn)), print, 'Drawing must preserve the face');
  for (const card of await player.locator(mine).all()) await printedFace(card);
  assert.equal(await player.locator(mine).count(), 4);
  assert.equal(await other.locator(drawn).count(), 0);
  assert.equal(await other.locator(mine + ':disabled').count(), 3);
  await player.locator(mine + ':not([aria-label$="just drawn"])').first().click();
  const discard = player.locator('.rg-press', { hasText: 'Discard' });
  await discard.waitFor();
  await player.locator(drawn).click();
  const lifted = player.locator(drawn + '[aria-pressed=true]');
  await lifted.waitFor();
  assert.equal(await printedFace(lifted), print, 'A raised card keeps both corners');
  assert.equal(await player.locator(mine + '[aria-pressed=true]').count(), 1);
  const name = (await lifted.getAttribute('aria-label')).split(',')[0];
  assert.equal(await discard.getAttribute('aria-label'), 'Discard ' + name);
  await player.waitForTimeout(700);
  if (capture) await player.screenshot({ path: 'artifacts/rolling/choice.png' });
  const button = await discard.boundingBox();
  for (const card of await player.locator(mine).all()) {
    assert.ok((await card.boundingBox()).y > button.y + button.height);
  }
  await lifted.click();
  await other.locator(top).waitFor();
  assert.equal(await printedFace(player.locator('.rg-card[data-zone=top]')), print, 'Discarding must preserve the face');
  assert.equal(await other.locator(top).getAttribute('aria-label'), 'Take ' + name + ' from the middle');
  if (capture) {
    await other.waitForTimeout(650);
    await other.screenshot({ path: 'artifacts/rolling/next-seat.png' });
  }
  await player.locator(drawn).waitFor({ state: 'detached' });
  assert.equal(await player.locator(mine + ':disabled').count(), 3);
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

    const channel = process.platform === 'darwin' ? 'chrome' : 'msedge';
    browser = await chromium.launch({ channel, headless: true });
    const rolling = process.argv.includes('--rolling');
    console.log(rolling ? 'Rolling Green rehearsal' : 'Five-seat rehearsal', process.platform, process.arch, channel, browser.version());

    const errors = [];
    const openContextPage = async (viewport) => {
      const ctx = await browser.newContext({ viewport });
      if (rolling) await ctx.addInitScript(() => {
        localStorage.setItem('fch_personal_prefs_v1', JSON.stringify({ handedness: 'left', index_size: 'extra_large' }));
      });
      const page = await ctx.newPage();
      page.setDefaultTimeout(15000);
      page.on('pageerror', (e) => errors.push(e.message));
      return { ctx, page };
    };

    // Seat 0: Host opens localhost directly (bootstraps cleanly on loopback)
    const hostSeat = await openContextPage({ width: 1280, height: 860 });
    await hostSeat.page.goto(baseUrl);
    await hostSeat.page.locator('#house-title', { hasText: 'Sunday Windows House' }).waitFor();
    if (rolling) await hostSeat.page.locator('.game-card', { hasText: 'Rolling Green Shuffle' }).click();
    await hostSeat.page.locator('#btn-open-game').click();
    await hostSeat.page.locator('#btn-invite').click();
    await hostSeat.page.locator('#server-role-note', { hasText: 'host computer awake' }).waitFor();
    await hostSeat.page.locator('#host-qr svg').waitFor();
    const inviteUrl = await hostSeat.page.locator('#host-invite-url').inputValue();
    assert.ok(inviteUrl.includes('/join/'), 'Expected a guest invite');
    await hostSeat.page.locator('#host-dialog').getByRole('button', { name: 'Done' }).click();

    // The last guest joins on a phone.
    const guestNames = rolling ? ['May'] : ['May', 'Frank', 'Jo', 'Sam'];
    const guests = [];
    for (let i = 0; i < guestNames.length; i++) {
      const vp = i === guestNames.length - 1 ? { width: 360, height: 760 } : { width: 1280, height: 800 };
      const g = await openContextPage(vp);
      await g.page.goto(inviteUrl);
      await g.page.locator('#doorway').waitFor();
      await g.page.locator('#guest-name').fill(guestNames[i]);
      await g.page.locator('#door-auto-audio').uncheck();
      await g.page.locator('#door-auto-video').uncheck();
      await g.page.locator('#btn-sit').click();
      await g.page.locator('#app-shell').waitFor();
      guests.push(g);
    }
    if (rolling) {
      await hostSeat.page.locator('#btn-start-game', { hasText: 'for 2' }).click();
      await playRollingGreen([hostSeat.page, guests[0].page], true);
      assert.deepEqual(errors, []);
      console.log('Rolling Green draw, change of mind, slow second click and handoff passed.');
      return;
    }
    console.log('All five people joined through the invitation.');

    const mobile = guests[3].page;
    const deck = mobile.locator('#prefs-dialog');
    const viewport = mobile.viewportSize();
    await mobile.setViewportSize({ ...viewport, width: 320 });
    await mobile.locator('#btn-prefs').click();
    await deck.getByRole('radio', { name: 'Extra Large' }).check();
    const preview = deck.locator('.deck-preview');
    const previewPrint = () => preview.evaluate(async fan => {
      await Promise.all(fan.getAnimations({ subtree: true }).map(a => a.finished));
      const felt = fan.getBoundingClientRect();
      return Array.from(fan.querySelectorAll('.fch-card'), card => {
        const box = card.getBoundingClientRect();
        if (box.left < felt.left || box.right > felt.right || box.top < felt.top || box.bottom > felt.bottom) {
          throw new Error('Settings clipped the ' + card.getAttribute('aria-label'));
        }
        return card.querySelector('.paper').outerHTML;
      });
    });
    const before = await previewPrint();
    assert.equal(before.length, 5);
    await deck.getByRole('radio', { name: 'Left' }).check();
    assert.deepEqual(await previewPrint(), before, 'Changing hands must preserve the preview deck');
    await mobile.setViewportSize(viewport);
    await deck.getByRole('radio', { name: '4-Color' }).check();
    await deck.locator('input[name=appearance][value=dark]').check();
    await deck.getByRole('button', { name: 'Done' }).click();
    await mobile.locator('html[data-handedness=left][data-index-size=extra_large][data-contrast=true][data-theme=dark]').waitFor({ state: 'attached' });
    await mobile.locator('#btn-toggle-rules').click();
    const guestRules = mobile.locator('#rules-dialog');
    await guestRules.locator('summary').click();
    assert.equal(await guestRules.locator('input').count(), 0);
    await guestRules.getByRole('button', { name: 'Done' }).click();

    const desk = hostSeat.page;
    const menu = desk.locator('#table-menu-dialog');
    async function setPitchRules(mode, expected, target) {
      await desk.locator('#btn-toggle-rules').click();
      const sheet = desk.locator('#rules-dialog');
      await sheet.locator('label.choice', { has: desk.locator(`input[name=points_mode][value=${mode}]`) }).click();
      assert.equal(await sheet.locator('#pr-points').inputValue(), String(target));
      assert.equal(await sheet.locator('.pitch-settings').getAttribute('data-mode'), String(expected));
      await sheet.getByRole('button', { name: 'Save', exact: true }).click();
      await sheet.waitFor({ state: 'hidden' });
      await desk.locator('#rules-summary', { hasText: `${expected}-point to ${target}` }).waitFor();
    }
    const confirm = desk.locator('#confirm-choice .primary');
    async function endGame() {
      await menu.locator('#menu-exit').click();
      await confirm.click();
      await desk.locator('#btn-open-game').waitFor();
      for (const { page } of guests) {
        await page.locator('#lobby-view').waitFor();
        assert.equal(await page.locator('#game-root > *').count(), 0);
      }
    }
    const games = [['Pitch', 5], ['Tiles', 2], ['Nerts', 5], ['Rolling Green Shuffle', 2], ['Cribbage', 2], ['Bridge', 4]];
    for (const [gameName, count] of games) {
      if (gameName !== 'Pitch') {
        await desk.locator('.game-card', { hasText: gameName }).click();
        await desk.locator('#btn-open-game').click();
        assert.ok(await desk.locator('#btn-start-game').isHidden());
        for (const { page } of guests.slice(0, count - 1)) {
          await page.locator('#btn-join-game', { hasText: 'Join ' + gameName }).click();
          await page.locator('#btn-join-game', { hasText: 'Sit out' }).waitFor();
        }
        await desk.locator('#btn-start-game', { hasText: 'for ' + count }).waitFor();
      }
      if (gameName === 'Pitch') {
        await setPitchRules('three', 4, 11);
        assert.ok(await mobile.locator('#game-grid').isHidden());
        await mobile.locator('#rules-summary', { hasText: '4-point to 11' }).waitFor();
        await mobile.locator('#btn-toggle-rules').click();
        await guestRules.locator('.pitch-settings[data-mode="4"] .classic').waitFor();
        assert.equal(await guestRules.locator('input').count(), 0);
        await guestRules.getByRole('button', { name: 'Done' }).click();
        await setPitchRules('ten', 10, 52);
      }
      await desk.locator('#btn-start-game').click();
      await desk.locator('#active-game-name', { hasText: gameName }).waitFor();
      if (count === guests.length + 1) {
        await mobile.locator('#active-game-name', { hasText: gameName }).waitFor();
      } else {
        await mobile.locator('#deal-status', { hasText: 'In progress' }).waitFor();
        assert.ok(await mobile.locator('#table-view').isHidden());
        assert.equal(await mobile.locator('#game-root > *').count(), 0);
      }
      if (gameName !== 'Pitch') {
        await checkCameraNames(desk, count);
        if (gameName === 'Nerts') await checkCameraNames(mobile, count);
      }
      if (gameName === 'Tiles') await playTiles([desk, guests[0].page]);
      if (gameName === 'Rolling Green Shuffle') await playRollingGreen([desk, guests[0].page]);
      if (gameName === 'Pitch') await playPitch([desk, ...guests.map(g => g.page)]);
      await desk.locator('#btn-table-menu').click();
      await menu.getByRole('button', { name: 'Back to table', exact: true }).waitFor();
      assert.ok((await menu.locator('#menu-rules').innerText()).trim());
      if (gameName === 'Pitch') {
        assert.ok(await menu.getByRole('button', { name: /^The House/ }).isVisible());
        await mobile.locator('#btn-table-menu').click();
        const guestMenu = mobile.locator('#table-menu-dialog');
        await guestMenu.getByRole('button', { name: 'Back to table' }).waitFor();
        assert.ok(await guestMenu.locator('#menu-open-host').isHidden());
        for (const label of ['Score sheet', 'House Rules', 'How to play', 'Settings', 'Leave table']) {
          assert.ok((await guestMenu.innerText()).includes(label), 'Missing phone menu item ' + label);
        }
        await guestMenu.locator('#menu-open-rules').click();
        assert.equal(await guestRules.locator('input').count(), 0);
        await guestRules.getByRole('button', { name: 'Done' }).click();
        await guestMenu.getByRole('button', { name: 'Back to table' }).click();
        await menu.locator('#menu-open-prefs').click();
        const hostDeck = desk.locator('#prefs-dialog');
        assert.equal(await hostDeck.locator('input[name=video_layout]:checked').inputValue(), 'around_table');
        await hostDeck.locator('input[name=video_layout][value=external_call]').check();
        assert.equal(await desk.locator('#btn-video-toggle').innerText(), 'On another call');
        await hostDeck.locator('input[name=video_layout][value=around_table]').check();
        assert.equal(await desk.locator('#btn-video-toggle').innerText(), 'Join video');
        await hostDeck.getByRole('button', { name: 'Done' }).click();
        await menu.locator('#menu-exit').click();
        await desk.getByRole('button', {name:'Keep playing'}).click();
        await menu.locator('#menu-game-title', { hasText: 'Pitch' }).waitFor();
      }
      await endGame();
      console.log('Verified the live table and return path for', gameName);
    }

    assert.deepEqual(errors, [], `Unexpected page errors: ${errors.join('; ')}`);
    console.log('All six games, invitations, Table Menu and Settings passed on', channel);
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
