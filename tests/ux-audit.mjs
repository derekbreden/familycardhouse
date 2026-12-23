#!/usr/bin/env node
// Live WebKit (Safari engine) + Chrome UX, Focus, Spacing, Typography, and Motion Audit
// against the published Solo bundle (`site/solo/`).
//
// Usage:
//   node tests/ux-audit.mjs [--out <dir>] [--webkit-only | --chrome-only]
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SITE_DIR = path.join(ROOT, 'site');
const require = createRequire(import.meta.url);
const { webkit, chromium } = require(path.join(ROOT, 'tests/windows/node_modules/playwright-core'));

const args = process.argv.slice(2);
const outIdx = args.indexOf('--out');
const OUT_DIR = outIdx >= 0 ? args[outIdx + 1] : null;
if (OUT_DIR) fs.mkdirSync(OUT_DIR, { recursive: true });
const webkitOnly = args.includes('--webkit-only');
const chromeOnly = args.includes('--chrome-only');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.wasm': 'application/wasm',
  '.json': 'application/json',
};

function startServer() {
  return new Promise((resolve) => {
    const server = http.createServer((req, res) => {
      const urlPath = decodeURIComponent((req.url || '/').split('?')[0]);
      let filePath = path.join(SITE_DIR, urlPath === '/' ? 'index.html' : urlPath);
      if (fs.existsSync(filePath) && fs.statSync(filePath).isDirectory()) {
        filePath = path.join(filePath, 'index.html');
      }
      if (!fs.existsSync(filePath)) {
        res.writeHead(404);
        res.end('Not found');
        return;
      }
      const ext = path.extname(filePath);
      res.writeHead(200, { 'Content-Type': MIME[ext] || 'application/octet-stream' });
      fs.createReadStream(filePath).pipe(res);
    });
    server.listen(0, '127.0.0.1', () => resolve(server));
  });
}

async function runBrowserAudit(browserName, browserType) {
  const server = await startServer();
  const baseUrl = `http://127.0.0.1:${server.address().port}`;
  const launchOpts = browserName === 'chrome'
    ? { executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: true }
    : { headless: true };
  const browser = await browserType.launch(launchOpts);
  const report = { browser: browserName, checks: {} };

  try {
    // Default Dark mode first (matching Derek's dark parlor screenshot), then Light mode verification.
    const context = await browser.newContext({
      viewport: { width: 1470, height: 830 },
      deviceScaleFactor: 2,
      colorScheme: 'dark',
    });
    const page = await context.newPage();

    await page.goto(`${baseUrl}/solo/index.html?game=pitch`, { waitUntil: 'networkidle' });
    await page.waitForSelector('.pitch-surface', { timeout: 15000 });

    // Frame-by-frame motion tracker during Trick 1 collapse & resume
    await page.evaluate(() => {
      window.__motionLog = [];
      let tracking = true;
      const step = () => {
        if (!tracking) return;
        const t = performance.now();
        const surface = document.querySelector('.pitch-surface');
        const holding = surface?.classList.contains('pc-holding') || false;
        const collected = document.querySelector('.pc-trick')?.classList.contains('pc-collected') || false;
        const spots = [...document.querySelectorAll('.pc-trick .pt-spot')].map((el) => {
          const r = el.getBoundingClientRect();
          return { card: el.dataset.card, x: r.left, y: r.top, w: r.width };
        });
        window.__motionLog.push({ t, holding, collected, spots });
        requestAnimationFrame(step);
      };
      requestAnimationFrame(step);
      window.__stopTrack = () => { tracking = false; return window.__motionLog; };
    });

    const deadline = Date.now() + 90000;
    while (Date.now() < deadline) {
      const hasOpenTrick = await page.locator('.pc-open-trick').count();
      const isHolding = await page.locator('.pitch-surface.pc-holding').count();
      if (hasOpenTrick > 0 && isHolding === 0) break;

      const passBtn = page.locator('.pc-offers button:enabled, .bid-well button:enabled', { hasText: /^Pass$/i }).first();
      const bidBtn = page.locator('.pc-offers button:enabled, .bid-well button:enabled').first();
      const decisionBtn = page.locator('.pc-decision button:enabled').first();
      const kittyBtn = page.locator('.pc-kitty button:enabled').first();
      const discardBtn = page.locator('.pitch-two-tier button.btn.primary:enabled').first();
      const heldCard = page.locator('.pc-hand:not([inert]) .pc-held:enabled').first();

      if (await passBtn.count() && await passBtn.isVisible()) {
        await passBtn.click();
      } else if (await bidBtn.count() && await bidBtn.isVisible()) {
        await bidBtn.click();
      } else if (await decisionBtn.count() && await decisionBtn.isVisible()) {
        await decisionBtn.click();
      } else if (await kittyBtn.count() && await kittyBtn.isVisible()) {
        await kittyBtn.click();
      } else if (await discardBtn.count() && await discardBtn.isVisible()) {
        await discardBtn.click();
      } else if (await heldCard.count() && await heldCard.isVisible()) {
        const chosen = page.locator('.pc-hand:not([inert]) .pc-held.chosen');
        if (await chosen.count()) {
          await chosen.first().click();
        } else {
          const nonJoker = page.locator('.pc-hand:not([inert]) .pc-held:enabled:not(:has(.is-joker))').first();
          const target = (await nonJoker.count()) ? nonJoker : heldCard;
          await target.click();
          if (!report.checks.playTab) {
            await page.waitForTimeout(80);
            report.checks.playTab = await page.evaluate(() => {
              const tab = document.querySelector('.pc-held.chosen .pc-play');
              if (!tab) return null;
              const verb = tab.querySelector('.fch-action-verb');
              const rank = tab.querySelector('.fch-card-rank, .pc-play-full, .pc-play-short');
              const pip = tab.querySelector('.pip');
              const vr = verb?.getBoundingClientRect();
              const rr = rank?.getBoundingClientRect();
              const pr = pip?.getBoundingClientRect();
              const slipToken = document.querySelector('.pc-slip .fch-card-token');
              const slipRank = slipToken?.querySelector('.fch-card-rank')?.getBoundingClientRect();
              const slipPip = slipToken?.querySelector('.pip')?.getBoundingClientRect();
              const slipCallB = document.querySelector('.pc-medallion .pc-slip .pc-c-call b, .pc-medallion .pc-slip .pc-c-partner b');
              const slipCallStyle = slipCallB ? getComputedStyle(slipCallB) : null;
              const dockOut = document.querySelector('.pitch-surface[data-card-dock="dock"] .pc-caption > .pc-dock-out');
              const dockOutName = dockOut?.parentElement?.querySelector('.pc-name');
              const dockOutGap = dockOut && dockOutName
                ? +(dockOut.getBoundingClientRect().left - dockOutName.getBoundingClientRect().right).toFixed(2)
                : null;
              return {
                text: tab.textContent,
                verbToRankGap: vr && rr ? +(rr.left - vr.right).toFixed(2) : null,
                rankToPipGap: rr && pr ? +(pr.left - rr.right).toFixed(2) : null,
                pipCenterDeltaY: rr && pr ? +((pr.top + pr.height / 2) - (rr.top + rr.height / 2)).toFixed(2) : null,
                slipInlineDeltaY: slipRank && slipPip ? +Math.abs((slipPip.top + slipPip.height / 2) - (slipRank.top + slipRank.height / 2)).toFixed(2) : null,
                slipTokenGap: slipRank && slipPip ? +(slipPip.left - slipRank.right).toFixed(2) : null,
                slipBFontSize: slipCallStyle ? parseFloat(slipCallStyle.fontSize) : null,
                dockOutGap,
              };
            });
            if (OUT_DIR) await page.screenshot({ path: path.join(OUT_DIR, `${browserName}-pitch-primed.png`) });
          }
          await page.locator('.pc-hand:not([inert]) .pc-held.chosen').first().click();
        }
      }
      await page.waitForTimeout(160);
    }

    await page.waitForTimeout(300);
    const frames = await page.evaluate(() => window.__stopTrack());
    let resumeJump = { dx: 0, dy: 0, dw: 0 };
    let gatherFrame0 = { dx: 0, dy: 0, dw: 0 };
    for (let i = 1; i < frames.length; i++) {
      const prev = frames[i - 1];
      const cur = frames[i];
      if (!prev.collected && cur.collected) {
        for (const s of cur.spots) {
          const ps = prev.spots.find((x) => x.card === s.card);
          if (!ps) continue;
          gatherFrame0.dx = Math.max(gatherFrame0.dx, Math.abs(s.x - ps.x));
          gatherFrame0.dy = Math.max(gatherFrame0.dy, Math.abs(s.y - ps.y));
          gatherFrame0.dw = Math.max(gatherFrame0.dw, Math.abs(s.w - ps.w));
        }
      }
      if (prev.collected && cur.collected && prev.holding && !cur.holding) {
        for (const s of cur.spots) {
          const ps = prev.spots.find((x) => x.card === s.card);
          if (!ps) continue;
          resumeJump.dx = Math.max(resumeJump.dx, Math.abs(s.x - ps.x));
          resumeJump.dy = Math.max(resumeJump.dy, Math.abs(s.y - ps.y));
          resumeJump.dw = Math.max(resumeJump.dw, Math.abs(s.w - ps.w));
        }
      }
    }
    report.checks.motion = {
      gatherFrame0: { dx: +gatherFrame0.dx.toFixed(1), dy: +gatherFrame0.dy.toFixed(1), dw: +gatherFrame0.dw.toFixed(1) },
      resumeJump: { dx: +resumeJump.dx.toFixed(1), dy: +resumeJump.dy.toFixed(1), dw: +resumeJump.dw.toFixed(1) },
    };

    // Assertions for Play tab
    if (report.checks.playTab) {
      assert.ok(report.checks.playTab.verbToRankGap >= 3, `${browserName}: Play tab verb-to-rank gap too small (${report.checks.playTab.verbToRankGap}px)`);
      if (report.checks.playTab.rankToPipGap != null) {
        assert.ok(report.checks.playTab.rankToPipGap >= 1, `${browserName}: Play tab rank-to-pip gap too small (${report.checks.playTab.rankToPipGap}px)`);
      }
      if (report.checks.playTab.slipInlineDeltaY != null) {
        assert.ok(report.checks.playTab.slipInlineDeltaY < 4, `${browserName}: Bid slip Call rank+pip stacked vertically (dy=${report.checks.playTab.slipInlineDeltaY}px)`);
      }
      if (report.checks.playTab.slipTokenGap != null) {
        assert.ok(report.checks.playTab.slipTokenGap >= 1.5, `${browserName}: Contract Medallion card token rank-to-pip gap too tight (${report.checks.playTab.slipTokenGap}px)`);
      }
      if (report.checks.playTab.slipBFontSize != null) {
        assert.ok(report.checks.playTab.slipBFontSize <= 14.5, `${browserName}: Legacy 1.3em .pc-slip b leaked into Contract Medallion (${report.checks.playTab.slipBFontSize}px)`);
      }
      if (report.checks.playTab.dockOutGap != null) {
        assert.ok(report.checks.playTab.dockOutGap < 20, `${browserName}: Docked Out badge drifted away from seat name (${report.checks.playTab.dockOutGap}px)`);
      }
    }
    assert.ok(gatherFrame0.dx < 3 && gatherFrame0.dy < 3, `${browserName}: gather frame-0 jump (${JSON.stringify(gatherFrame0)})`);
    assert.ok(resumeJump.dx < 3 && resumeJump.dy < 3 && resumeJump.dw < 2, `${browserName}: resume geometry jump (${JSON.stringify(resumeJump)})`);

    // Prime a card if our turn, then open Hand 1 Trick Book in DARK mode
    const readyCard = page.locator('.pc-hand:not([inert]) .pc-held:enabled').first();
    if (await readyCard.count()) {
      await readyCard.click();
      await page.waitForTimeout(80);
    }

    const openTrick = page.locator('.pc-open-trick').first();
    if (await openTrick.count()) await openTrick.click();
    else {
      await page.locator('#menu').click();
      await page.locator('#pause button', { hasText: /Tricks this hand/i }).first().click();
    }
    await page.waitForSelector('dialog.pt-book[open]', { timeout: 5000 });
    await page.waitForTimeout(100);

    const checkBook = async (themeLabel) => {
      const m = await page.evaluate(() => {
        const book = document.querySelector('dialog.pt-book[open]');
        const ae = document.activeElement;
        const aeStyle = ae ? getComputedStyle(ae) : null;
        const h2 = book.querySelector('h2');
        const done = book.querySelector('.pt-book-head button');
        const pages = book.querySelector('.pt-pages');
        const owner = book.querySelector('.pt-spot:not(.pt-won) .pt-owner');
        const dr = done?.getBoundingClientRect();
        const pr = pages?.getBoundingClientRect();
        return {
          activeTag: ae?.tagName,
          outlineStyle: aeStyle?.outlineStyle,
          h2TabIndex: h2?.getAttribute('tabindex'),
          doneToPagesGap: dr && pr ? +(pr.top - dr.bottom).toFixed(2) : null,
          ownerColor: owner ? getComputedStyle(owner).color : null,
          bookBg: getComputedStyle(book).backgroundColor,
        };
      });
      assert.notEqual(m.activeTag, 'H2', `${browserName} (${themeLabel}): Trick Book focused static H2`);
      assert.equal(m.outlineStyle, 'none', `${browserName} (${themeLabel}): Trick Book showed focus outline (${m.outlineStyle})`);
      assert.equal(m.h2TabIndex, null, `${browserName} (${themeLabel}): H2 must not have tabindex`);
      assert.ok(m.doneToPagesGap >= 10, `${browserName} (${themeLabel}): Done button too close to trick tabs (${m.doneToPagesGap}px)`);
      if (OUT_DIR) await page.screenshot({ path: path.join(OUT_DIR, `${browserName}-pitch-book-${themeLabel}.png`) });
      return m;
    };

    report.checks.ptBookDark = await checkBook('dark');
    await page.evaluate(() => { document.documentElement.dataset.theme = 'light'; });
    await page.waitForTimeout(80);
    report.checks.ptBookLight = await checkBook('light');
    // Verify Light Mode non-winner owner text isn't pale white on cream
    if (report.checks.ptBookLight.ownerColor) {
      assert.notEqual(report.checks.ptBookLight.ownerColor, 'rgb(246, 244, 233)', `${browserName}: Light Mode Trick Book owner caption is invisible white-on-cream!`);
    }

    await page.locator('dialog.pt-book[open] .pt-book-head button').click();
    await page.waitForTimeout(80);
    const afterClose = await page.evaluate(() => ({
      tag: document.activeElement?.tagName,
      outlineStyle: document.activeElement ? getComputedStyle(document.activeElement).outlineStyle : 'none',
    }));
    assert.equal(afterClose.outlineStyle, 'none', `${browserName}: lingering focus ring after closing Trick Book`);
    report.checks.ptBookAfterClose = afterClose;

    // Check Table Menu in Light Mode
    await page.locator('#menu').click();
    await page.waitForSelector('#pause[open]', { timeout: 5000 });
    const menuCheck = await page.evaluate(() => ({
      activeTag: document.activeElement?.tagName,
      outlineStyle: document.activeElement ? getComputedStyle(document.activeElement).outlineStyle : 'none',
    }));
    assert.notEqual(menuCheck.activeTag, 'H2', `${browserName}: Table Menu focused static H2`);
    assert.equal(menuCheck.outlineStyle, 'none', `${browserName}: Table Menu showed focus ring on pointer open`);
    if (OUT_DIR) await page.screenshot({ path: path.join(OUT_DIR, `${browserName}-menu-light.png`) });
    await page.locator('#pause[open] .sheet-head button').click();
    report.checks.tableMenu = menuCheck;

    // Phone tight-mode Parlor Medallion check (375×667): discard clearance, sizing & >= 44px Stage 4 touch targets
    const phoneCtx = await browser.newContext({
      viewport: { width: 375, height: 667 },
      deviceScaleFactor: 2,
      colorScheme: 'dark',
    });
    const phonePage = await phoneCtx.newPage();
    try {
      await phonePage.goto(`${baseUrl}/solo/index.html?game=pitch`, { waitUntil: 'networkidle' });
      await phonePage.waitForSelector('.pitch-surface', { timeout: 15000 });
      let phoneStage3 = null;
      let phoneStage4 = null;
      const phoneDeadline = Date.now() + 90000;
      while (Date.now() < phoneDeadline) {
        const phase = await phonePage.locator('.pitch-surface').getAttribute('data-phase');
        if (phase === 'play' && !phoneStage3) {
          await phonePage.waitForFunction(() => {
            const m = document.querySelector('.pc-medallion');
            return m && m.dataset.pose === 'playing' && m.getAnimations().length === 0;
          }, { timeout: 3000 }).catch(() => {});
          await phonePage.waitForTimeout(120);
          phoneStage3 = await phonePage.evaluate(() => {
            const surface = document.querySelector('.pitch-surface');
            const med = document.querySelector('.pc-medallion');
            const waste = document.querySelector('.pc-waste');
            const self = document.querySelector('.pc-self');
            const mr = med?.getBoundingClientRect();
            const wr = waste?.getBoundingClientRect();
            const sr = self?.getBoundingClientRect();
            const overlaps = (a, b) => Boolean(
              a && b && a.width > 0 && b.width > 0
              && a.left < b.right && a.right > b.left && a.top < b.bottom && a.bottom > b.top
            );
            return {
              dock: surface?.dataset.medallionDock || '',
              medW: mr ? Math.round(mr.width) : 0,
              overlapsWaste: overlaps(mr, wr),
              overlapsSelf: overlaps(mr, sr),
            };
          });
          if (OUT_DIR) await phonePage.screenshot({ path: path.join(OUT_DIR, `${browserName}-phone-stage3.png`) });
        }
        if (phase === 'score') {
          const matCount = await phonePage.locator('.pc-scoring-mat').count();
          if (matCount > 0) {
            await phonePage.waitForFunction(() => {
              const p = document.querySelector('button.pc-won-pile');
              const m = document.querySelector('.pc-medallion');
              return (!p || p.getAnimations().length === 0) && (!m || m.getAnimations().length === 0);
            }, { timeout: 3000 }).catch(() => {});
            await phonePage.waitForTimeout(120);
            phoneStage4 = await phonePage.evaluate(() => {
              const wonBtn = document.querySelector('button.pc-won-pile');
              const chipBtn = document.querySelector('button.pitch-point-chip');
              const wr = wonBtn?.getBoundingClientRect();
              const cr = chipBtn?.getBoundingClientRect();
              return {
                wonW: wr ? Math.round(wr.width) : null,
                wonH: wr ? Math.round(wr.height) : null,
                chipW: cr ? Math.round(cr.width) : null,
                chipH: cr ? Math.round(cr.height) : null,
              };
            });
            if (OUT_DIR) await phonePage.screenshot({ path: path.join(OUT_DIR, `${browserName}-phone-stage4.png`) });
            break;
          }
        }
        const passBtn = phonePage.locator('.pc-offers button:enabled, .bid-well button:enabled', { hasText: /^Pass$/i }).first();
        const bidBtn = phonePage.locator('.pc-offers button:enabled, .bid-well button:enabled').first();
        const decisionBtn = phonePage.locator('.pc-decision button:enabled').first();
        const kittyBtn = phonePage.locator('.pc-kitty button:enabled').first();
        const discardBtn = phonePage.locator('.pitch-two-tier button.btn.primary:enabled').first();
        const declareBtn = phonePage.locator('.pc-declare:enabled').first();
        const heldCard = phonePage.locator('.pc-hand:not([inert]) .pc-held:enabled').first();

        if (await passBtn.count() && await passBtn.isVisible()) await passBtn.click();
        else if (await bidBtn.count() && await bidBtn.isVisible()) await bidBtn.click();
        else if (await decisionBtn.count() && await decisionBtn.isVisible()) await decisionBtn.click();
        else if (await kittyBtn.count() && await kittyBtn.isVisible()) await kittyBtn.click();
        else if (await discardBtn.count() && await discardBtn.isVisible()) await discardBtn.click();
        else if (await declareBtn.count() && await declareBtn.isVisible()) await declareBtn.click();
        else if (await heldCard.count() && await heldCard.isVisible()) {
          const chosen = phonePage.locator('.pc-hand:not([inert]) .pc-held.chosen');
          if (await chosen.count()) await chosen.first().click();
          else {
            await heldCard.click();
            const nowChosen = phonePage.locator('.pc-hand:not([inert]) .pc-held.chosen');
            if (await nowChosen.count()) await nowChosen.first().click();
          }
        }
        await phonePage.waitForTimeout(140);
      }
      if (phoneStage3) {
        assert.equal(phoneStage3.overlapsWaste, false, `${browserName}: Phone Contract Medallion overlaps .pc-waste discard pile!`);
        assert.equal(phoneStage3.overlapsSelf, false, `${browserName}: Phone Contract Medallion overlaps .pc-self!`);
        assert.ok(phoneStage3.medW <= 240, `${browserName}: Phone Contract Medallion oversized (${phoneStage3.medW}px)`);
      }
      if (phoneStage4) {
        if (phoneStage4.wonW != null) {
          assert.ok(phoneStage4.wonW >= 44 && phoneStage4.wonH >= 44, `${browserName}: Phone Won tricks button below 44px target (${phoneStage4.wonW}x${phoneStage4.wonH})`);
        }
        if (phoneStage4.chipW != null) {
          assert.ok(phoneStage4.chipW >= 44 && phoneStage4.chipH >= 44, `${browserName}: Phone point chip button below 44px target (${phoneStage4.chipW}x${phoneStage4.chipH})`);
        }
      }
      report.checks.phoneMedallion = { stage3: phoneStage3, stage4: phoneStage4 };
    } finally {
      await phoneCtx.close();
    }
  } finally {
    await browser.close();
    server.close();
  }
  return report;
}

const out = {};
if (!chromeOnly) out.webkit = await runBrowserAudit('webkit', webkit);
if (!webkitOnly) out.chrome = await runBrowserAudit('chrome', chromium);
console.log(JSON.stringify(out, null, 2));
