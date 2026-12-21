import { face, roadBack, RANK_LABELS } from '../games/pitch-deck.js';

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
  const art = (r) => face({ face: { rank: ranks[r], suit: 'hearts' } }),
    caption = (r) => ranks[r] + ' of hearts';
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
    const tilt = n === 4 ? [-7, -1.8, 3.2, 7] : [-8, -4, 0.1, 4, 8];
    const offset = n === 4 ? [6.6, 1, 1.5, 6.6] : [6, 1.9, 0, 1.9, 6];
    place(
      el,
      (n === 4 ? 15.1 : 13.3) + i * (n === 4 ? 23.3 : 18.35),
      9 + offset[i],
      n === 4 ? 22.3 : 20.5,
      tilt[i],
      i + 1,
    );
  }
  function card(r, seat, i, n = 5, start = false) {
    let el = document.createElement('div');
    el.className = 'trick';
    el.dataset.owner = players[seat];
    el.innerHTML = '<label>' + players[seat] + '</label>' + art(r);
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
    b.dataset.rank = r;
    b.className = 'down';
    b.style.setProperty('--x', x + '%');
    b.innerHTML = '<span>Play ' + r + '♥</span>' + art(r);
    hand.append(b);
    let start,
      block = false;
    b.onpointerdown = (e) => {
      if (busy || e.button !== 0) return;
      block = false;
      start = [e.clientX, e.clientY];
      b.setPointerCapture(e.pointerId);
    };
    b.onpointermove = (e) => {
      if (!start) return;
      const d = e.clientY - start[1];
      if (d < -10) b.style.translate = '0 ' + Math.max(-140, d) + 'px';
    };
    b.onpointerup = (e) => {
      b.style.translate = '';
      if (!start) return;
      const y = start[1] - e.clientY,
        x = Math.abs(e.clientX - start[0]);
      start = null;
      if (y > 44 && y > x) {
        block = true;
        play(r);
      } else if (Math.abs(y) > 18 || x > 24) block = true;
    };
    b.onpointercancel = () => {
      start = null;
      b.style.translate = '';
    };
    b.onclick = () => {
      if (block) {
        block = false;
        return;
      }
      if (!busy) selected === r ? play(r) : select(r);
    };
  }
  function restart() {
    generation++;
    first = selected = null;
    busy = false;
    table.replaceChildren();
    hand.replaceChildren();
    ['K', '10', '8', '6'].forEach((r, i) => card(r, i, i, 4));
    button('A', 34);
    button('4', 66);
    select(null);
    $('#after').hidden = reset.hidden = true;
    text.textContent =
      'Grandpa called the ace of hearts. You hold it, so you’re partners. His king is winning.';
    label.innerHTML = 'Five-handed Pitch <b>♥</b> Two tricks left';
    hint.textContent = 'Choose a card, then tap it again to play.';
    status('Your play', true);
  }
  function wait(ms) {
    return new Promise((res) => setTimeout(res, ms));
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
    const others = Array.from(table.children);
    if (one) others.forEach((el, i) => locate(el, i, 5));
    const lead = !one && first === 'A',
      i = lead ? 0 : 4;
    const c = card(r, 4, i);
    home(c, b);
    locate(c, i, 5);
    b.remove();
    for (const btn of hand.children) {
      btn.disabled = true;
      btn.classList.remove('picked');
      btn.style.setProperty('--x', '50%');
    }
    status(lead ? 'You led the four' : 'You played ' + r + '♥');
    hint.textContent = '';
    if (lead) {
      for (const [seat, other] of ['9', '5', 'Q', '7'].entries()) {
        status(players[seat] + '’s play', true);
        await wait(1150);
        if (!ok()) return;
        card(other, seat, seat + 1, 5, true);
      }
    }
    await wait(1150);
    if (!ok()) return;
    const winner = players[win],
      papers = Array.from(table.children);
    const won = papers.find((el) => el.dataset.owner === winner);
    const result = winner + ' won';
    const last = lead ? 'Jo played 7♥' : 'You played ' + r + '♥';
    status(last + ' · ' + result);
    won.classList.add('won');
    won.insertAdjacentHTML('beforeend', '<span class="tag">' + result + '</span>');
    if (one) {
      text.textContent =
        win === 4
          ? 'You took Grandpa’s king with the ace. That puts you on lead with the four.'
          : 'Grandpa’s king stands. He leads again, and you still have the ace.';
      label.innerHTML = 'Five-handed Pitch <b>♥</b> One trick left';
    }
    await wait(2100);
    if (!ok()) return;
    const cx = win === 0 ? 15 : win === 2 ? 56 : 50;
    papers.forEach((el, j) => {
      el.classList.add('settled');
      place(el, cx + (j - 2) * 0.7, win === 4 ? 21 : 9, 12, (j - 2) * 3, el === won ? 8 : j);
    });
    await wait(1850);
    if (!ok()) return;
    papers.forEach((el) => (el.style.opacity = 0));
    await wait(420);
    if (!ok()) return;
    table.replaceChildren();
    if (one) {
      if (first === '4') {
        for (const [seat, other] of ['9', '5', 'Q', '7'].entries()) {
          status(players[seat] + '’s play', true);
          await wait(1080);
          if (!ok()) return;
          card(other, seat, seat, 4, true);
        }
      }
      if (first === '4') {
        await wait(630);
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
          ? 'Grandpa’s king took the first trick. You saved the ace for Frank’s queen.'
          : 'Your ace beat Grandpa’s king. When you led the four, Frank’s queen took the last trick.';
      label.innerHTML = 'Five-handed Pitch <b>♥</b> Both tricks played';
      status('');
      turn.className = 'end';
      turn.innerHTML =
        first === '4'
          ? '<strong>You and Grandpa took both.</strong>'
          : '<strong>One trick for each side.</strong>';
      const a = card('K', 0, 0),
        f = card('Q', 2, 1),
        ah = card('A', 4, 2);
      place(a, 29, 6.8, 18, -8, 1);
      place(f, 68, 6.8, 18, 6, 3);
      place(ah, first === '4' ? 78 : 39, 9, 18, first === '4' ? 12 : 2, 5);
      for (const el of [a, f, ah]) el.querySelector('label').hidden = true;
      const four = card('4', 4, 3);
      four.querySelector('label').hidden = true;
      place(four, first === '4' ? 18 : 58, 9, 18, -10, 0);
      $('#after').hidden = false;
      reset.hidden = true;
      hint.textContent = 'Try the other card first.';
    }
  }
  reset.onclick = $('#replay').onclick = restart;
  section.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && !busy) select(null);
  });
  $('#stage').addEventListener('click', (e) => {
    if (!busy && !e.target.closest('button')) select(null);
  });
  restart();
}
