import { renderCardEl, renderScoreBar, seatName, SUIT_SYMBOLS } from './common.js';

export function renderBridge(root, view, { seats, sendAction }) {
  const st = view.state || {};
  const me = view.seat;
  const myTurn = (view.active_seats || []).includes(me);
  const hand = st.your_hand || st.hand || [];
  const dummyHand = st.dummy_hand || [];
  const trick = st.current_trick || [];

  root.replaceChildren();
  root.append(renderScoreBar(view.scores, seats));

  const contractObj = st.contract || null;
  const declarerSeat = contractObj?.declarer || st.declarer;
  const dummySeat = contractObj?.dummy || st.dummy_seat;
  const tricksWon = st.tricks_won || {};
  const header = document.createElement('div');
  header.className = 'fch-panel';
  const contract = contractObj
    ? `${contractObj.level}${SUIT_SYMBOLS[contractObj.strain] || 'NT'}${contractObj.redoubled ? 'XX' : contractObj.doubled ? 'X' : ''} by ${seatName(seats, declarerSeat)}`
    : 'Auction in progress';
  header.innerHTML = `<div class="fch-row" style="justify-content:space-between"><strong>Contract: ${contract}</strong><span>Tricks: NS ${tricksWon.NS ?? 0} · EW ${tricksWon.EW ?? 0}</span></div>`;
  root.append(header);

  if (view.phase === 'auction' && myTurn) {
    const bidBox = document.createElement('div');
    bidBox.className = 'fch-panel';
    bidBox.style.marginTop = '10px';
    const row = document.createElement('div');
    row.className = 'fch-row';
    const passBtn = document.createElement('button');
    passBtn.type = 'button';
    passBtn.className = 'btn subtle';
    passBtn.style.color = '#fff5d7';
    passBtn.textContent = 'Pass';
    passBtn.onclick = () => sendAction({ action: 'pass' });
    row.append(passBtn);

    const levelSel = document.createElement('select');
    levelSel.className = 'pill-select';
    for (let l = 1; l <= 7; l++) {
      const opt = document.createElement('option');
      opt.value = String(l);
      opt.textContent = `Level ${l}`;
      levelSel.append(opt);
    }
    row.append(levelSel);

    for (const [strain, label] of [['clubs', '♣'], ['diamonds', '♦'], ['hearts', '♥'], ['spades', '♠'], ['notrump', 'NT']]) {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn';
      b.textContent = label;
      b.onclick = () => sendAction({ action: 'bid', level: Number(levelSel.value), strain });
      row.append(b);
    }
    const dbl = document.createElement('button');
    dbl.type = 'button';
    dbl.className = 'btn accent';
    dbl.textContent = 'Double';
    dbl.onclick = () => sendAction({ action: 'double' });
    row.append(dbl);

    bidBox.append(row);
    root.append(bidBox);
  }

  // Exposed dummy (visible to ALL after opening lead, playable ONLY by declarer!)
  const turnHandSeat = st.turn_hand_seat || st.turn_seat;
  if (st.dummy_exposed && dummyHand.length > 0) {
    const dBox = document.createElement('div');
    dBox.className = 'fch-panel';
    dBox.style.marginTop = '10px';
    const canPlayDummy = view.phase === 'play' && myTurn && turnHandSeat === dummySeat && me === declarerSeat;
    dBox.innerHTML = `<strong>Dummy (${seatName(seats, dummySeat)})${canPlayDummy ? ' — your play from dummy' : ''}</strong>`;
    const dHand = document.createElement('div');
    dHand.className = 'fch-hand';
    for (const card of dummyHand) {
      dHand.append(renderCardEl(card, {
        playable: canPlayDummy,
        onClick: canPlayDummy ? () => sendAction({ action: 'play_card', card_id: card.id }) : null,
      }));
    }
    dBox.append(dHand);
    root.append(dBox);
  }

  if (trick.length > 0) {
    const tBox = document.createElement('div');
    tBox.className = 'fch-panel';
    tBox.style.marginTop = '10px';
    const row = document.createElement('div');
    row.className = 'fch-row';
    row.style.justifyContent = 'center';
    for (const p of trick) {
      const w = document.createElement('div');
      w.style.textAlign = 'center';
      w.innerHTML = `<div class="muted" style="color:#f4d59a;font-size:.8rem">${seatName(seats, p.seat || p.seat_id)}</div>`;
      w.append(renderCardEl(p.card));
      row.append(w);
    }
    tBox.append(row);
    root.append(tBox);
  }

  if (view.phase === 'hand_summary' && !view.finished) {
    const sBox = document.createElement('div');
    sBox.className = 'fch-panel';
    sBox.style.marginTop = '10px';
    sBox.innerHTML = `<h3>Deal complete</h3><p>${view.summary || ''}</p>`;
    const next = document.createElement('button');
    next.type = 'button';
    next.className = 'btn primary';
    next.textContent = 'Deal next board';
    next.onclick = () => sendAction({ action: 'next_hand' });
    sBox.append(next);
    root.append(sBox);
  }

  const canPlayOwn = view.phase === 'play' && myTurn && turnHandSeat === me && me !== dummySeat;
  const handEl = document.createElement('div');
  handEl.className = 'fch-hand';
  for (const card of hand) {
    handEl.append(renderCardEl(card, {
      playable: canPlayOwn,
      onClick: canPlayOwn ? () => sendAction({ action: 'play_card', card_id: card.id }) : null,
    }));
  }
  root.append(handEl);
}
