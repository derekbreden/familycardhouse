import { renderCardEl, renderScoreBar, seatName, SUIT_SYMBOLS } from './common.js';

let selectedDiscardIds = new Set();

export function renderPitch(root, view, { seats, sendAction }) {
  const st = view.state || {};
  const me = view.seat;
  const myTurn = (view.active_seats || []).includes(me);
  const hand = st.hand || st.your_hand || [];
  const trick = st.current_trick || st.trick || [];

  root.replaceChildren();
  root.append(renderScoreBar(view.scores, seats));

  const info = document.createElement('div');
  info.className = 'fch-panel';
  const trump = st.trump ? `${SUIT_SYMBOLS[st.trump] || st.trump}` : 'Not set';
  const auc = st.auction || {};
  const partnerInfo = st.partner_revealed && st.partner_seat
    ? `Partner: ${seatName(seats, st.partner_seat)}`
    : st.called_partner_label
      ? `Called: ${st.called_partner_label}${st.you_are_partner ? ' (You!)' : ' (hidden)'}`
      : '';
  info.innerHTML = `<div class="fch-row" style="justify-content:space-between"><strong>Trump: ${trump} · Bid: ${auc.high_bid ?? '—'} ${auc.high_bidder ? `(${seatName(seats, auc.high_bidder)})` : ''}</strong><span>${partnerInfo}</span></div>`;
  root.append(info);

  // Phase controls
  const controls = document.createElement('div');
  controls.className = 'fch-panel';
  controls.style.marginTop = '10px';

  if (view.phase === 'cut' && myTurn) {
    controls.innerHTML = `<p style="margin:0 0 8px"><strong>Cut the deck?</strong></p>`;
    const row = document.createElement('div');
    row.className = 'fch-row';
    for (const [label, payload] of [
      ['Cut (top half toward dealer)', { action: 'cut', top_half_toward_dealer: true }],
      ['Cut (keep top half on my side)', { action: 'cut', top_half_toward_dealer: false }],
      ['Decline cut', { action: 'decline_cut' }],
    ]) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn';
      b.textContent = label;
      b.onclick = () => sendAction(payload);
      row.append(b);
    }
    controls.append(row);
    root.append(controls);
  } else if (view.phase === 'auction' && myTurn) {
    controls.innerHTML = `<p style="margin:0 0 8px"><strong>Your bid</strong></p>`;
    const row = document.createElement('div');
    row.className = 'fch-row';
    const minBid = Math.max(st.rules?.min_bid || 5, ((st.auction?.high_bid) || 0) + 1);
    const maxBid = st.rules?.max_bid || 13;
    const passBtn = document.createElement('button');
    passBtn.type = 'button';
    passBtn.className = 'btn subtle';
    passBtn.style.color = '#fff5d7';
    passBtn.textContent = 'Pass';
    passBtn.onclick = () => sendAction({ action: 'pass' });
    row.append(passBtn);
    for (let amt = minBid; amt <= maxBid; amt++) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn';
      b.textContent = String(amt);
      b.onclick = () => sendAction({ action: 'bid', amount: amt });
      row.append(b);
    }
    if (st.rules?.allow_moon !== false) {
      const moon = document.createElement('button');
      moon.type = 'button';
      moon.className = 'btn accent';
      moon.textContent = 'Shoot the Moon';
      moon.onclick = () => sendAction({ action: 'moon' });
      row.append(moon);
    }
    controls.append(row);
    root.append(controls);
  } else if ((view.phase === 'choose_trump_and_partner' || view.phase === 'choose_trump') && myTurn) {
    controls.innerHTML = `<p style="margin:0 0 8px"><strong>Choose trump suit &amp; partner call</strong></p>`;
    const row = document.createElement('div');
    row.className = 'fch-row';
    const rankSel = document.createElement('select');
    rankSel.className = 'pill-select';
    for (const r of ['ace', 'king', 'queen', 'jack', 'ten', 'three', 'alone']) {
      const opt = document.createElement('option');
      opt.value = r;
      opt.textContent = r === 'alone' ? 'Go alone' : `Call ${r} of trump`;
      rankSel.append(opt);
    }
    row.append(rankSel);
    for (const suit of ['hearts', 'diamonds', 'clubs', 'spades']) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn';
      b.textContent = `${SUIT_SYMBOLS[suit]} ${suit}`;
      b.onclick = () => sendAction({
        action: 'choose_trump',
        suit,
        call_partner_rank: rankSel.value === 'alone' ? null : rankSel.value,
      });
      row.append(b);
    }
    controls.append(row);
    root.append(controls);
  } else if (view.phase === 'exchange' && myTurn) {
    const keep = st.rules?.keep_cards || 6;
    const needDiscard = Math.max(0, hand.length - keep);
    controls.innerHTML = `<div class="fch-row" style="justify-content:space-between"><strong>Discard ${needDiscard} card(s) to keep ${keep}</strong></div>`;
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'btn primary';
    btn.textContent = `Confirm discard (${selectedDiscardIds.size})`;
    btn.onclick = () => {
      sendAction({ action: 'discard', card_ids: [...selectedDiscardIds] });
      selectedDiscardIds.clear();
    };
    controls.append(btn);
    root.append(controls);
  } else if (view.phase === 'hand_summary') {
    const ledger = st.last_ledger?.awards || st.last_ledger || [];
    controls.innerHTML = `<h3>Hand complete</h3><p>${view.summary || ''}</p>`;
    if (Array.isArray(ledger) && ledger.length) {
      const ul = document.createElement('ul');
      for (const item of ledger) {
        const li = document.createElement('li');
        li.textContent = typeof item === 'string' ? item : `${item.point || item.label}: ${seatName(seats, item.winner || item.seat || '')} (+${item.value ?? item.points ?? 1})`;
        ul.append(li);
      }
      controls.append(ul);
    }
    if (!view.finished) {
      const nextBtn = document.createElement('button');
      nextBtn.type = 'button';
      nextBtn.className = 'btn primary';
      nextBtn.textContent = 'Deal next hand';
      nextBtn.onclick = () => sendAction({ action: 'next_hand' });
      controls.append(nextBtn);
    }
    root.append(controls);
  }

  // Trick center
  if (trick.length > 0) {
    const trickPanel = document.createElement('div');
    trickPanel.className = 'fch-panel';
    trickPanel.style.marginTop = '10px';
    const row = document.createElement('div');
    row.className = 'fch-row';
    row.style.justifyContent = 'center';
    for (const play of trick) {
      const wrap = document.createElement('div');
      wrap.style.textAlign = 'center';
      wrap.innerHTML = `<div class="muted" style="color:#f4d59a;font-size:.8rem;margin-bottom:4px">${seatName(seats, play.seat || play.seat_id)}</div>`;
      wrap.append(renderCardEl(play.card));
      row.append(wrap);
    }
    trickPanel.append(row);
    root.append(trickPanel);
  }

  // Player hand
  const handEl = document.createElement('div');
  handEl.className = 'fch-hand';
  for (const card of hand) {
    const id = card.id;
    const isDiscard = view.phase === 'exchange' && myTurn;
    const isPlay = view.phase === 'play' && myTurn;
    handEl.append(renderCardEl(card, {
      playable: isDiscard || isPlay,
      selected: selectedDiscardIds.has(id),
      onClick: () => {
        if (isDiscard) {
          if (selectedDiscardIds.has(id)) selectedDiscardIds.delete(id);
          else selectedDiscardIds.add(id);
          renderPitch(root, view, { seats, sendAction });
        } else if (isPlay) {
          sendAction({ action: 'play_card', card_id: id });
        }
      },
    }));
  }
  root.append(handEl);
}
