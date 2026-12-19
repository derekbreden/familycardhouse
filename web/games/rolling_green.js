import { renderCardEl, renderScoreBar, seatName } from './common.js';

export function renderRollingGreen(root, view, { seats, sendAction }) {
  const st = view.state || {};
  const me = view.seat;
  const circle = st.circle || st.wash_circle || [];
  const hand = st.your_hand || st.hand || [];
  const tableCards = st.table_cards || st.center_cards || [];

  root.replaceChildren();
  root.append(renderScoreBar(view.scores, seats));

  const head = document.createElement('div');
  head.className = 'fch-panel';
  head.innerHTML = `<div class="fch-row" style="justify-content:space-between"><strong>Rolling Green Shuffle · ${circle.length} face-down cards in circle</strong><span>Wash progress: ${st.wash_energy ?? 0}%</span></div>`;
  const controls = document.createElement('div');
  controls.className = 'fch-row';
  controls.style.marginTop = '8px';

  if (view.phase === 'wash') {
    const quick = document.createElement('button');
    quick.type = 'button';
    quick.className = 'btn';
    quick.textContent = 'Quick wash';
    quick.onclick = () => sendAction({ action: 'quick_wash' });

    const deal = document.createElement('button');
    deal.type = 'button';
    deal.className = 'btn primary';
    deal.textContent = 'Deal hands from circle';
    deal.onclick = () => sendAction({ action: 'start_deal' });
    controls.append(quick, deal);
  } else if (view.phase === 'play') {
    const endRound = document.createElement('button');
    endRound.type = 'button';
    endRound.className = 'btn';
    endRound.textContent = 'Finish round & gather cards';
    endRound.onclick = () => sendAction({ action: 'end_round', round_scores: {} });
    controls.append(endRound);
  } else if (view.phase === 'round_summary') {
    const nextWash = document.createElement('button');
    nextWash.type = 'button';
    nextWash.className = 'btn primary';
    nextWash.textContent = 'Back to the green circle';
    nextWash.onclick = () => sendAction({ action: 'next_wash' });
    controls.append(nextWash);
  }
  head.append(controls);
  root.append(head);

  // Interactive circular felt wash arena (push cards together by dragging!)
  const arena = document.createElement('div');
  arena.className = 'wash-arena';
  let lastPt = null;
  arena.addEventListener('pointerdown', (e) => {
    const r = arena.getBoundingClientRect();
    lastPt = { x: ((e.clientX - r.left) / r.width) * 2 - 1, y: ((e.clientY - r.top) / r.height) * 2 - 1 };
  });
  arena.addEventListener('pointermove', (e) => {
    if (!lastPt || view.phase !== 'wash') return;
    const r = arena.getBoundingClientRect();
    const nx = ((e.clientX - r.left) / r.width) * 2 - 1;
    const ny = ((e.clientY - r.top) / r.height) * 2 - 1;
    const dx = nx - lastPt.x;
    const dy = ny - lastPt.y;
    if (Math.hypot(dx, dy) > 0.06) {
      sendAction({ action: 'push_wash', x: nx, y: ny, dx, dy, radius: 0.32 });
      lastPt = { x: nx, y: ny };
    }
  });
  arena.addEventListener('pointerup', () => { lastPt = null; });
  arena.addEventListener('pointercancel', () => { lastPt = null; });

  for (const c of circle.slice(0, 120)) {
    const node = document.createElement('div');
    node.className = 'wash-card';
    node.style.left = `${((c.x + 1) / 2) * 88 + 4}%`;
    node.style.top = `${((c.y + 1) / 2) * 84 + 4}%`;
    node.style.transform = `rotate(${Math.round(c.angle || 0)}deg)`;
    node.onclick = (e) => {
      e.stopPropagation();
      if (view.phase === 'play' || view.phase === 'wash') {
        sendAction({ action: 'draw_from_circle', card_id: c.id });
      }
    };
    arena.append(node);
  }
  root.append(arena);

  if (tableCards.length > 0) {
    const center = document.createElement('div');
    center.className = 'fch-hand';
    for (const tc of tableCards.slice(-8)) {
      center.append(renderCardEl(tc.card || tc));
    }
    root.append(center);
  }

  if (hand.length > 0) {
    const hEl = document.createElement('div');
    hEl.className = 'fch-hand';
    for (const card of hand) {
      hEl.append(renderCardEl(card, {
        playable: view.phase === 'play',
        onClick: () => sendAction({ action: 'play_to_center', card_id: card.id }),
      }));
    }
    root.append(hEl);
  }
}
