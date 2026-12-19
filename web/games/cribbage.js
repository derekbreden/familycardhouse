import { renderCardEl, seatName } from './common.js';

let selectedCribIds = new Set();

export function renderCribbage(root, view, { seats, sendAction }) {
  const st = view.state || {};
  const me = view.seat;
  const myTurn = (view.active_seats || []).includes(me);
  const hand = st.my_hand || st.your_hand || st.hand || [];
  const target = st.rules?.target_score || 121;
  const legal = view.legal_actions || {};

  root.replaceChildren();

  // Phone-readable 121-hole Cribbage pegging board
  const board = document.createElement('div');
  board.className = 'fch-panel crib-track';
  for (const [key, score] of Object.entries(view.scores || {})) {
    const pct = Math.min(100, Math.max(0, (score / target) * 100));
    const lane = document.createElement('div');
    lane.className = 'crib-lane';
    lane.innerHTML = `<strong>${seatName(seats, key)}</strong><div class="crib-bar"><div class="crib-fill" style="width:${pct}%"></div></div><span>${score}/${target}</span>`;
    board.append(lane);
  }
  root.append(board);

  const panel = document.createElement('div');
  panel.className = 'fch-panel';
  panel.style.marginTop = '10px';

  if (st.starter) {
    const sRow = document.createElement('div');
    sRow.className = 'fch-row';
    sRow.style.marginBottom = '10px';
    sRow.innerHTML = `<strong>Starter:</strong>`;
    sRow.append(renderCardEl(st.starter));
    if (view.phase === 'pegging') {
      const cnt = document.createElement('span');
      cnt.innerHTML = `<strong>Running count: ${st.running_count ?? 0} / 31</strong>`;
      sRow.append(cnt);
    }
    panel.append(sRow);
  }

  if (view.phase === 'cut_for_dealer' && myTurn) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'btn primary';
    b.textContent = 'Cut for dealer';
    b.onclick = () => sendAction({ action: 'cut_for_dealer' });
    panel.append(b);
  } else if (view.phase === 'discard_to_crib' && myTurn) {
    const need = legal.required_discards || (seats.length === 2 ? 2 : 1);
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'btn primary';
    b.textContent = `Send ${selectedCribIds.size}/${need} card(s) to crib`;
    b.onclick = () => {
      sendAction({ action: 'discard_to_crib', card_ids: [...selectedCribIds] });
      selectedCribIds.clear();
    };
    panel.append(b);
  } else if (view.phase === 'cut_starter' && myTurn) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'btn primary';
    b.textContent = 'Cut starter card';
    b.onclick = () => sendAction({ action: 'cut_starter' });
    panel.append(b);
  } else if (view.phase === 'pegging') {
    const seq = document.createElement('div');
    seq.className = 'fch-row';
    for (const p of st.pegging_pile || []) seq.append(renderCardEl(p.card || p));
    panel.append(seq);
    if (myTurn && legal.can_go) {
      const goBtn = document.createElement('button');
      goBtn.type = 'button';
      goBtn.className = 'btn subtle';
      goBtn.style.color = '#fff5d7';
      goBtn.style.marginTop = '8px';
      goBtn.textContent = 'Say "Go"';
      goBtn.onclick = () => sendAction({ action: 'go' });
      panel.append(goBtn);
    }
  } else if (view.phase === 'show') {
    const shows = st.scored_shows || [];
    if (shows.length) {
      const last = shows[shows.length - 1];
      if (last?.breakdown?.length) {
        const ul = document.createElement('ul');
        for (const line of last.breakdown) {
          const li = document.createElement('li');
          li.textContent = typeof line === 'string' ? line : `${line.label} (+${line.points})`;
          ul.append(li);
        }
        panel.append(ul);
      }
    }
    if (legal.can_claim_count) {
      const row = document.createElement('div');
      row.className = 'fch-row';
      const inp = document.createElement('input');
      inp.type = 'number';
      inp.min = '0';
      inp.max = '29';
      inp.value = '0';
      const claimBtn = document.createElement('button');
      claimBtn.type = 'button';
      claimBtn.className = 'btn primary';
      claimBtn.textContent = 'Claim count';
      claimBtn.onclick = () => sendAction({ action: 'claim_count', points: Number(inp.value) });
      row.append(inp, claimBtn);
      panel.append(row);
    } else if (legal.can_accept_count) {
      const row = document.createElement('div');
      row.className = 'fch-row';
      const acc = document.createElement('button');
      acc.type = 'button';
      acc.className = 'btn primary';
      acc.textContent = 'Accept count';
      acc.onclick = () => sendAction({ action: 'accept_count' });
      const mug = document.createElement('button');
      mug.type = 'button';
      mug.className = 'btn accent';
      mug.textContent = 'Muggins!';
      mug.onclick = () => sendAction({ action: 'muggins' });
      row.append(acc, mug);
      panel.append(row);
    } else if (myTurn) {
      const adv = document.createElement('button');
      adv.type = 'button';
      adv.className = 'btn primary';
      adv.textContent = 'Count next hand';
      adv.onclick = () => sendAction({ action: 'advance_show' });
      panel.append(adv);
    }
  } else if (view.phase === 'hand_summary' && !view.finished) {
    const next = document.createElement('button');
    next.type = 'button';
    next.className = 'btn primary';
    next.textContent = 'Deal next hand';
    next.onclick = () => sendAction({ action: 'next_hand' });
    panel.append(next);
  }
  root.append(panel);

  const handEl = document.createElement('div');
  handEl.className = 'fch-hand';
  for (const card of hand) {
    const isDiscard = view.phase === 'discard_to_crib' && myTurn;
    const isPeg = view.phase === 'pegging' && myTurn;
    handEl.append(renderCardEl(card, {
      playable: isDiscard || isPeg,
      selected: selectedCribIds.has(card.id),
      onClick: () => {
        if (isDiscard) {
          if (selectedCribIds.has(card.id)) selectedCribIds.delete(card.id);
          else selectedCribIds.add(card.id);
          renderCribbage(root, view, { seats, sendAction });
        } else if (isPeg) {
          sendAction({ action: 'play_card', card_id: card.id });
        }
      },
    }));
  }
  root.append(handEl);
}
