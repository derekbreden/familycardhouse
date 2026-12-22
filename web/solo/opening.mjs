import { face, pip, roadBack, RANK_LABELS } from '../games/pitch-deck.js';

const section = document.getElementById('two-tricks');
if (section) {
  section.hidden = false;
  const ranks = Object.fromEntries(Object.entries(RANK_LABELS).map(([rank, text]) => [text, rank]));
  section.querySelector('#replay').insertAdjacentHTML('afterbegin', roadBack);
  const $ = (q) => section.querySelector(q),
    table = $('#played'),
    hand = $('#cards'),
    turn = $('#turn'),
    reset = $('#reset'),
    text = $('.cover p'),
    hint = $('.instruction'),
    label = $('.eyeline');
  const players = ['Grandpa', 'May', 'Frank', 'Jo', 'You'];
  const heartPip = pip('hearts');
  const art = (r) => face({ face: { rank: ranks[r], suit: 'hearts' } }),
    caption = (r) => ranks[r] + ' of hearts';
  const reducedMotion = () =>
    typeof window !== 'undefined' &&
    typeof window.matchMedia === 'function' &&
    window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  let selected,
    first,
    generation = 0,
    busy = false;
  function status(message, active = false) {
    turn.className = active ? 'go' : '';
    turn.textContent = message;
  }
  function place(el, x, y, w, rot, z) {
    for (const [a, b] of Object.entries({ x: x + '%', y: y + '%', w: w + '%', rot: rot + 'deg' }))
      el.style.setProperty('--' + a, b);
    el.style.zIndex = z;
  }
  function locate(el, i, n) {
    const tilt = n === 3 ? [-6, 0, 6] : [-7, -1.8, 3.2, 7];
    const offset = n === 3 ? [5, 1, 5] : [6.6, 1, 1.5, 6.6];
    place(
      el,
      50 + (i - (n - 1) / 2) * 23.3,
      9 + offset[i],
      22.3,
      tilt[i],
      i + 1,
    );
  }
  function card(r, seat, i, n = 4, start = false) {
    let el = document.createElement('div');
    el.className = 'trick';
    el.dataset.owner = players[seat];
    el.innerHTML = '<span class="seat-owner">' + players[seat] + '</span>' + art(r);
    el.setAttribute('role', 'img');
    el.setAttribute('aria-label', players[seat] + ', ' + caption(r));
    if (start)
      place(
        el,
        seat === 4 ? 50 : seat * 20 + 19,
        seat === 4 ? 60 : -4,
        seat === 4 ? 22 : 8,
        seat * 4 - 10,
        10,
      );
    else locate(el, i, n);
    table.append(el);
    if (start) {
      el.getBoundingClientRect();
      locate(el, i, n);
    }
    return el;
  }
  function select(r) {
    selected = r;
    for (const b of hand.children) {
      const on = b.dataset.rank === r;
      b.classList.toggle('picked', on);
      b.setAttribute('aria-label', (on ? 'Play ' : 'Choose ') + caption(b.dataset.rank));
      b.setAttribute('aria-pressed', on);
    }
  }
  function button(r, x) {
    let b = document.createElement('button');
    b.type = 'button';
    b.dataset.rank = r;
    b.className = 'down';
    b.style.setProperty('--x', x + '%');
    b.innerHTML = '<span>Play ' + r + heartPip + '</span>' + art(r);
    hand.append(b);
    let start = null,
      lifted = false,
      block = false,
      clearBlockTimer = null;
    function suppressClick() {
      block = true;
      clearTimeout(clearBlockTimer);
      clearBlockTimer = setTimeout(() => {
        block = false;
      }, 120);
    }
    function resetDrag() {
      start = null;
      lifted = false;
      b.classList.remove('pulling', 'ready');
      b.style.translate = '';
    }
    b.onpointerdown = (e) => {
      if (busy || !e.isPrimary || e.button !== 0) return;
      block = false;
      clearTimeout(clearBlockTimer);
      lifted = false;
      start = { id: e.pointerId, x: e.clientX, y: e.clientY, t: performance.now() };
      b.setPointerCapture(e.pointerId);
    };
    b.onpointermove = (e) => {
      if (!start || e.pointerId !== start.id) return;
      const dx = e.clientX - start.x,
        dy = e.clientY - start.y;
      if (!lifted && dy < -18 && -dy > Math.abs(dx) * 0.6) {
        lifted = true;
        b.classList.add('pulling');
      }
      if (lifted) {
        b.style.translate = '0 ' + Math.max(-140, Math.min(0, dy)) + 'px';
        b.classList.toggle('ready', -dy > 44 && -dy > Math.abs(dx));
      }
    };
    b.onpointerup = (e) => {
      if (!start || e.pointerId !== start.id) return;
      const y = start.y - e.clientY,
        x = Math.abs(e.clientX - start.x),
        elapsed = performance.now() - start.t;
      const wasLifted = lifted;
      start = null;
      lifted = false;
      b.classList.remove('pulling', 'ready');
      if (y > 44 && y > x) {
        suppressClick();
        play(r);
        return;
      }
      b.style.translate = '';
      if (wasLifted && (y > 28 || elapsed > 300)) {
        suppressClick();
      }
    };
    b.onpointercancel = b.onlostpointercapture = resetDrag;
    b.onclick = (e) => {
      clearTimeout(clearBlockTimer);
      if (block && e.detail) {
        block = false;
        return;
      }
      block = false;
      if (!busy) selected === r ? play(r) : select(r);
    };
  }
  function restart() {
    generation++;
    first = selected = null;
    busy = false;
    table.replaceChildren();
    hand.replaceChildren();
    ['K', '10', '9'].forEach((r, i) => card(r, i, i, 4));
    button('A', 34);
    button('4', 66);
    select(null);
    $('#after').hidden = reset.hidden = true;
    text.textContent =
      'You played the jack Grandpa called on the first trick. You’re partners. His king is winning.';
    label.innerHTML = 'Five-handed Pitch <b>' + heartPip + '</b> Two tricks left';
    hint.textContent = 'Choose a card, then tap it again to play.';
    status('Your play', true);
  }
  function wait(ms, reducedMs = Math.min(ms, 320)) {
    return new Promise((res) => setTimeout(res, reducedMotion() ? reducedMs : ms));
  }
  function home(el, b) {
    let a = b.getBoundingClientRect(),
      s = $('#stage').getBoundingClientRect();
    place(
      el,
      (100 * (a.left - s.left + a.width / 2)) / s.width,
      (100 * (a.top - s.top)) / s.height,
      (100 * a.width) / s.width,
      0,
      12,
    );
    el.getBoundingClientRect();
  }
  async function play(r) {
    if (busy) return;
    busy = true;
    const version = generation,
      ok = () => generation === version;
    reset.hidden = false;
    const one = !first,
      win = one ? (r === 'A' ? 4 : 0) : first === 'A' ? 2 : 4;
    if (one) first = r;
    const b = hand.querySelector('[data-rank="' + r + '"]');
    const lead = !one && first === 'A',
      i = lead ? 0 : one ? 3 : 2;
    const c = card(r, 4, i, one ? 4 : 3);
    home(c, b);
    locate(c, i, one ? 4 : 3);
    b.remove();
    for (const btn of hand.children) {
      btn.disabled = true;
      btn.classList.remove('picked');
      btn.style.setProperty('--x', '50%');
    }
    status(lead ? 'You led the four' : 'You played ' + r + '♥\uFE0E');
    hint.textContent = '';
    if (lead) {
      for (const [seat, other] of [[0, '3'], [2, 'Q']]) {
        status(players[seat] + '’s play', true);
        await wait(1150, 260);
        if (!ok()) return;
        card(other, seat, seat === 0 ? 1 : 2, 3, true);
      }
    }
    await wait(1150, 220);
    if (!ok()) return;
    const winner = players[win],
      papers = Array.from(table.children);
    const won = papers.find((el) => el.dataset.owner === winner);
    const result = winner + ' won';
    const last = lead ? 'Frank played Q♥\uFE0E' : 'You played ' + r + '♥\uFE0E';
    status(last + ' · ' + result);
    won.classList.add('won');
    won.insertAdjacentHTML('beforeend', '<span class="tag">' + result + '</span>');
    if (one) {
      text.textContent =
        win === 4
          ? 'You took Grandpa’s king with the ace. That puts you on lead with the four.'
          : 'Grandpa’s king stands. He leads again, and you still have the ace.';
      label.innerHTML = 'Five-handed Pitch <b>' + heartPip + '</b> One trick left';
    }
    await wait(2100, 750);
    if (!ok()) return;
    const cx = win === 0 ? 15 : win === 2 ? 56 : 50;
    papers.forEach((el, j) => {
      el.classList.add('settled');
      place(el, cx + (j - 2) * 0.7, win === 4 ? 21 : 9, 12, (j - 2) * 3, el === won ? 8 : j);
    });
    await wait(1850, 120);
    if (!ok()) return;
    papers.forEach((el) => (el.style.opacity = 0));
    await wait(420, 60);
    if (!ok()) return;
    table.replaceChildren();
    if (one) {
      if (first === '4') {
        for (const [seat, other] of [[0, '3'], [2, 'Q']]) {
          status(players[seat] + '’s play', true);
          await wait(1080, 260);
          if (!ok()) return;
          card(other, seat, seat === 0 ? 0 : 1, 3, true);
        }
      }
      if (first === '4') {
        await wait(630, 160);
        if (!ok()) return;
      }
      status(first === '4' ? 'Your play' : 'Your lead', true);
      hint.textContent = 'Choose your last card, then tap again to play.';
      selected = null;
      busy = false;
      for (const btn of hand.children) btn.disabled = false;
    } else {
      text.textContent =
        first === '4'
          ? 'You saved the ace and caught Grandpa’s three. Together you took all 13 points.'
          : 'Frank caught Grandpa’s three with the queen. You and Grandpa took 10 points.';
      label.innerHTML = 'Five-handed Pitch <b>' + heartPip + '</b> Both tricks played';
      status('');
      turn.className = 'end';
      turn.innerHTML =
        first === '4'
          ? '<strong>You and Grandpa took both.</strong>'
          : '<strong>One trick for each side.</strong>';
      // Keep the winner on top and every corner visible, including the ten and three.
      const kingWins = first === '4';
      const piles = [
        [['10', 1], ['9', 2], ...(kingWins ? [['4', 4], ['K', 0]] : [['K', 0], ['A', 4]])],
        kingWins ? [['3', 0], ['Q', 2], ['A', 4]] : [['4', 4], ['3', 0], ['Q', 2]],
      ];
      piles.forEach((pile, p) => pile.forEach(([rank, seat], index) => {
        const paper = card(rank, seat, index);
        paper.querySelector('.seat-owner').hidden = true;
        const x = p ? 62 + index * 10 : 12 + index * 9;
        place(paper, x, 8 + Math.abs(index - 1.5) * 1.3, 18, index * 4 - 6, index + 1);
      }));
      $('#after').hidden = false;
      reset.hidden = true;
      hint.textContent = 'Try the other card first.';
    }
  }
  reset.onclick = $('#replay').onclick = restart;
  section.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && !busy && selected) select(null);
  });
  $('#stage').addEventListener('pointerdown', (e) => {
    if (!busy && selected && !e.target.closest('button')) select(null);
  });
  restart();
}
