// Run on demand with node tests/windows/pitch-motion.mjs from a Windows checkout.
import { chromium } from 'playwright-core';
import { fileURLToPath } from 'node:url';

async function exercise({ seed = 28, viewer = 'You', skip = 0, plays = 5, declare, live, refresh, reduced, sweep, opening }) {
  const asset = path => new URL('../../../../' + path, location.href);
  const { engine, games } = await import(asset('web/solo/engine.mjs'));
  const { tableSetup } = await import(asset('web/solo/setup.mjs'));
  const { choose } = await import(asset('web/solo/opponents.mjs'));
  const { renderPitch } = await import(asset('web/games/pitch.js'));
  const ask = await engine(await (await fetch(asset('site/solo/solo.wasm'))).arrayBuffer());
  const root = document.querySelector('#game-root');
  const ids = games.pitch.seats;
  const seats = ids.map(id => ({ id, name:id }));
  let view = ask({ kind:'pitch', seats:ids, rules:{ ...tableSetup('pitch').rules, seed } });
  function move(action) {
    const seat = view.active_seats[0];
    view = ask({ seat, version:view.version, action:action || choose(ask({ viewer:seat })) });
  }
  const draw = (newGame = false) => renderPitch(root, ask({viewer}), {
    newGame, mySeatId:viewer, seats, onlineSeatIds:ids, prefs:{},
    video: live ? {} : null, sendAction(action) { move(action); draw(); },
  });
  const check = (condition, what) => {
    if (!condition) throw new Error(`Deal ${seed}, seen by ${viewer}: ${what}`);
  };
  // Sample after layout and resize observers, starting at the first paint.
  // Waiting for the destination to be visible skips exactly the fault under test.
  const painted = () => new Promise(done => requestAnimationFrame(() => setTimeout(done, 0)));
  const all = selector => [...root.querySelectorAll(selector)];
  const center = node => {
    const b = node.getBoundingClientRect();
    return { x:b.left + b.width/2, y:b.top + b.height/2, width:b.width };
  };
  const distance = (a,b) => Math.hypot(a.x-b.x, a.y-b.y);
  const still = (a,b) => distance(a,b) < 1 && Math.abs(a.width-b.width) < 1;
  function cards() {
    const positions = new Map();
    for (const el of all('.pc-held, .pc-trick [data-card]')) {
      const id = Number(el.dataset.card);
      const paper = el.querySelector('.pc-paper') || el;
      check(paper.checkVisibility({ opacityProperty:true, visibilityProperty:true }), `invisible card ${id}`);
      check(!positions.has(id), `duplicate card ${id}`);
      positions.set(id, center(paper));
    }
    return positions;
  }

  if (opening) {
    draw(true);
    await painted();
    for (const deal of root.getAnimations({subtree:true})) deal.finish();
    await painted();
    const tray = () => root.querySelector('.pc-center');
    check(tray().scrollHeight <= tray().clientHeight, 'kitty clipped');
    const hand = cards();
    for (let i = 1; i < ids.length; i++) move(i === 3 ? {action:'bid', amount:9} : {action:'pass'});
    draw();
    await painted();
    const high = root.querySelector('.pc-bid.leading').getBoundingClientRect();
    const bids = root.querySelector('.pc-offers').getBoundingClientRect();
    check(high.bottom < bids.top && tray().scrollHeight <= tray().clientHeight, 'bid choices obscured');
    const held = cards();
    for (const [id, from] of hand) check(still(held.get(id), from), 'bidding moved the hand');
    move({action:'bid',amount:10});
    viewer = 'Grandpa';
    draw(true);
    await painted();
    move({action:'choose_trump',suit:'hearts',call_partner_rank:'jack'});
    draw();
    await painted();
    check(root.querySelector('.pc-hand').inert && !root.querySelector('.pc-turn'), 'lead before exchange');
    return;
  }
  for (let i = 1; i < ids.length; i++) move({ action:'pass' });
  move({ action:'bid', amount:7 });
  move({ action:'choose_trump', suit:'hearts', call_partner_rank:'jack' });
  for (let i = 0; i < skip; i++) move();
  draw(true);
  await painted();
  check(!root.querySelector('.pc-landing'), 'rejoining replayed a move');
  if (declare) {
    const before = cards();
    const prior = ask({viewer});
    const out = root.querySelector('.pc-declare');
    check(view.active_seats[0] === viewer && out && !out.disabled, 'missing turn to go out');
    check(!root.querySelector('.pc-held:enabled'), 'off-suit entered the trick');
    const held = prior.state.your_hand;
    check(held.length === 3 && held.every(c => before.has(c.id)), 'lost the off-suits before going out');
    out.click();
    check(view.phase === 'hand_summary', 'another turn after the last opponent went out');
    const pile = all('.pc-away [data-exposed]');
    check(pile.length === held.length && pile.every(el => before.has(+el.dataset.exposed)), 'wrong discard pile');
    check(all('.pc-open-fan:not(.pc-away)').length === 3, 'remaining hands did not come down');
    const moving = root.querySelector(`[data-lowering="${pile[0].dataset.exposed}"]`);
    check(moving, 'missing journey to the discard pile');
    const from = center(moving);
    const at = before.get(+pile[0].dataset.exposed);
    check(still(at, from), 'discard jumped out of hand');
    await Promise.all(moving.getAnimations().map(a => a.finished));
    check(distance(at, center(pile[0])) > 24, 'discard did not leave the hand');
    const waiting = all('.pitch-point-chip[data-running] .pitch-mark-face');
    check(waiting.length > 0, 'missing point cards');
    const slide = waiting[0].getAnimations().find(a => a.effect.getKeyframes()[0].translate);
    check(slide, 'first point did not slide');
    await slide.ready;
    await new Promise(res => {
      const inspect = () => slide.currentTime < slide.effect.getTiming().delay ? requestAnimationFrame(inspect) : res();
      inspect();
    });
    check(getComputedStyle(waiting[0]).filter === 'none', 'moving card remained in shade');
    return;
  }
  for (let i = 0; i < plays; i++) {
    const actor = view.active_seats[0];
    const action = choose(ask({viewer:actor}));
    check(action.action === 'play_card', 'expected a card, got ' + action.action);
    const id = action.card_id;
    const before = cards();
    const resting = all('.pc-trick [data-card]').map(el => Number(el.dataset.card));
    let from;
    if (viewer === actor) {
      from = before.get(id);
      const button = root.querySelector(`.pc-held[data-card="${id}"]`);
      button.click();
      button.click();
    } else {
      const chair = all('.pc-seats .pc-chair').find(c => c.querySelector('.pc-name').textContent === actor);
      from = center(chair.querySelector('.pc-backs'));
      move(action);
      draw();
    }
    const frames = [];
    const start = performance.now();
    do {
      await painted();
      frames.push(cards());
      if (refresh && frames.length === 4) draw();
      check(performance.now()-start < 2200, `play ${id} never settled`);
    } while (frames.length < 6 || root.getAnimations({subtree:true}).length);

    for (const card of resting)
      check(frames.every(f => still(f.get(card), before.get(card))), `${actor} displaced ${card}`);
    const end = frames.at(-1).get(id);
    if (reduced) {
      check(frames.every(f => still(f.get(id), end)), 'travel with reduced motion');
      continue;
    }
    function follow(card, origin) {
      const target = frames.at(-1).get(card);
      const length = distance(origin, target);
      let remaining = length;
      let between = false;
      for (const frame of frames) {
        const point = frame.get(card);
        const next = distance(point, target);
        check(next <= remaining + 2, `card ${card} reversed or restarted`);
        if (next > 8 && distance(point, origin) > 8) between = true;
        remaining = next;
      }
      if (length > 24) check(between, `card ${card} skipped straight to its destination`);
    }
    // A delayed snap in the remaining hand would pass a release-only check.
    for (const [card, pos] of before) {
      check(still(frames[0].get(card), pos), `card ${card} jumped on release`);
      if (!resting.includes(card)) follow(card, pos);
    }
    check(distance(frames[0].get(id), from) < 2, `${actor} did not start at their hand`);
    if (viewer !== actor) follow(id, from);
  }
  if (!sweep) return;
  const spread = cards();
  const frames = [];
  const start = performance.now();
  while (root.querySelector('.pc-holding')) {
    await painted();
    frames.push(cards());
    check(performance.now()-start < 8000, 'trick never collected');
  }
  const pile = frames.at(-1);
  for (const el of all('.pc-trick [data-card]')) {
    const id = Number(el.dataset.card);
    check(frames.some(f => f.get(id).width < spread.get(id).width - 5 &&
      f.get(id).width > pile.get(id).width + 5), `no visible sweep for ${id}`);
  }
  // The two burns move in with the ace, never disappearing beneath it in one paint.
  const gap = f => distance(f.get(39), f.get(31));
  check(frames.some(f => gap(f) < gap(spread)*.8 && gap(f) > gap(spread)*.3), 'burns snapped shut');
}

const browser = await chromium.launch({ channel:'msedge' });
try {
  const page = await browser.newPage();
  await page.route('http://localhost/**', route => {
    const path = new URL(route.request().url()).pathname;
    if (!/^\/(web\/|docs\/studies\/pitch\/arena\/|site\/solo\/solo\.wasm$)/.test(path)) return route.abort();
    return route.fulfill({ path:fileURLToPath(new URL('../..' + path,import.meta.url)) });
  });
  for (const [width,height, options] of [
    [1470,632, {opening:true}],
    [360,640, {opening:true}],
    [590,744, {sweep:true}],
    [320,568, {seed:19, viewer:'Grandpa', skip:1, plays:1}],
    [1280,800, {viewer:'Jo', live:true, refresh:true}],
    [393,852, {seed:1, skip:12, plays:1}],
    [393,852, {seed:1, skip:16, declare:true}],
    [393,852, {seed:652, skip:19, plays:1}],
    [844,390, {reduced:true}],
  ]) {
    await page.setViewportSize({width,height});
    await page.emulateMedia({reducedMotion:options.reduced ? 'reduce' : 'no-preference'});
    await page.goto('http://localhost/docs/studies/pitch/arena/table.html');
    await page.waitForFunction(() => Boolean(window.study));
    await page.evaluate(exercise, options);
    console.log('Pitch motion passed', width, height, options);
  }
} finally {
  await browser.close();
}
