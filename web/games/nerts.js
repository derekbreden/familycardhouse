import { nertsBack, pip } from './pitch-deck.js';
import {
  cardParts,
  renderCardEl,
  renderSeatPod,
  seatsClockwiseFrom,
  seatName,
  cleanSeatLabel,
  renderPaperScorePad,
  renderPeekingScoreEdge,
  openPaperPadOverlay,
  replayOnTable,
  getRootState,
  lockActionButtons,
  attachCardInteractions,
  escapeHtml,
} from './common.js';

function nertsStateFor(root) {
  return getRootState(root, () => ({
    pick: null,
    scaffold: null,
    latest: null,
  }), 'nerts');
}

function sameSource(a, b) {
  if (!a || !b) return false;
  if (a === b) return true;
  return a.work != null && a.work === b.work && (a.count ?? 1) === (b.count ?? 1);
}

function hasAnyLegalMove(source, legal) {
  if (!source || !legal) return false;
  if (legal.foundation_plays?.some((o) => sameSource(o.source, source))) return true;
  if (legal.work_moves?.some((o) => sameSource(o.source, source))) return true;
  return false;
}

function unambiguousFoundationMove(source, legal) {
  if (!source || !legal?.foundation_plays?.length) return null;
  const matches = legal.foundation_plays.filter((o) => sameSource(o.source, source));
  return matches.length ? matches[0] : null;
}

function playTabMarkup(card) {
  const p = cardParts(card);
  return `<span class="fch-play-tab-text">Play ${escapeHtml(p.label)}</span>${pip(p.suitKey)}`;
}

// Patch a mounted .fch-seat-pod in place so <video> elements inside .fch-seat-video-inner NEVER detach!
function patchSeatPod(pod, { isOnline, statText, nertsCount, calloutText }) {
  pod.classList.toggle('is-offline', !isOnline);
  const identity = pod.querySelector('.fch-seat-identity');
  if (identity) {
    let statEl = identity.querySelector('.fch-seat-stat');
    if (statText) {
      if (!statEl) {
        statEl = document.createElement('span');
        statEl.className = 'fch-seat-stat';
        identity.append(statEl);
      }
      if (statEl.textContent !== statText) statEl.textContent = statText;
    } else if (statEl) {
      statEl.remove();
    }
  }
  const frame = pod.querySelector('.fch-seat-video-frame');
  if (frame && nertsCount != null) {
    let nb = frame.querySelector('.fch-nerts-badge');
    if (!nb) {
      nb = document.createElement('span');
      nb.className = 'fch-nerts-badge';
      frame.append(nb);
    }
    nb.classList.toggle('urgent', nertsCount <= 3);
    const txt = String(nertsCount);
    if (nb.textContent !== txt) nb.textContent = txt;
  }
  let chip = pod.querySelector('.fch-callout');
  if (calloutText) {
    if (!chip) {
      chip = document.createElement('span');
      chip.className = 'fch-callout subtle';
      pod.append(chip);
    }
    if (chip.textContent !== calloutText) chip.textContent = calloutText;
  } else if (chip) {
    chip.remove();
  }
}

export function renderNerts(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const players = st.players || [];
  const myBoard = players.find((p) => p.seat_id === me);
  const foundations = st.foundations || [];
  const legal = view.legal_actions || {};
  const nState = nertsStateFor(root);
  const key = JSON.stringify([me, view.phase, st.round]);

  const held = (source, board = myBoard) => {
    if (!source || !board) return null;
    if (source === 'nerts') return board.nerts_top;
    if (source === 'waste') return board.waste_top;
    return board.work_piles?.[source.work]?.at(-source.count);
  };

  if (ctx.newGame) nState.pick = null;
  const pick = nState.pick;
  const selectedSource = pick?.key === key && held(pick.source)?.id === pick.id ? pick.source : null;
  if (!selectedSource) nState.pick = null;

  const orderedIds = players.length ? players.map((p) => p.seat_id) : seats.map((s) => s.id);
  const { opponents } = seatsClockwiseFrom(seats, orderedIds, me);
  const onlineSet = new Set(onlineSeatIds || seats.map((s) => s.id));
  const boardBySeat = new Map(players.map((p) => [p.seat_id, p]));

  const history = (st.round_history && st.round_history.length)
    ? st.round_history
    : (st.last_round_summary ? [st.last_round_summary] : []);

  const buildNertsPad = () => {
    const winnerSet = new Set(st.winners || []);
    const columns = players.map((p) => ({
      id: p.seat_id,
      title: cleanSeatLabel(seats, p.seat_id, me),
      isSelf: p.seat_id === me,
      isWinner: winnerSet.has(p.seat_id),
    }));
    const lastIdx = history.length - 1;
    const rows = history.map((r, idx) => {
      const isLatest = idx === lastIdx;
      const cells = {};
      for (const s of r.seat_scores || []) {
        const called = r.caller_seat === s.seat_id ? '★ ' : '';
        const foundPts = s.foundation_cards ?? 0;
        const nertsPen = (s.remaining_nerts ?? 0) * 2;
        const delta = s.round_delta ?? (foundPts - nertsPen);
        const sign = delta >= 0 ? `+${delta}` : `−${Math.abs(delta)}`;
        cells[s.seat_id] = {
          cumulative: s.cumulative_score,
          note: `${called}+${foundPts} −${nertsPen} (${sign})`,
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && winnerSet.has(s.seat_id),
        };
      }
      return { cells };
    });
    return renderPaperScorePad({ columns, rows });
  };

  const openScore = () => openPaperPadOverlay(buildNertsPad(), ctx.previousGames);
  ctx.setScoreSheet?.(openScore);

  // Store latest handlers/state on nState so preserved DOM sub-trees always dispatch against fresh state
  const latest = {
    view,
    ctx,
    myBoard,
    legal,
    selectedSource,
    choose(source) {
      const cur = nState.latest;
      const card = held(source, cur.myBoard);
      if (!card) return;
      if (sameSource(source, cur.selectedSource)) {
        // 2nd click on selected card: auto-commit unambiguous foundation play, else deselect cleanly
        const fMove = unambiguousFoundationMove(source, cur.legal);
        if (fMove) {
          nState.pick = null;
          cur.ctx.sendAction({ action: 'play_to_foundation', ...fMove });
          return;
        }
        nState.pick = null;
        cur.ctx.rerender();
        return;
      }
      if (!hasAnyLegalMove(source, cur.legal)) {
        if (nState.pick) {
          nState.pick = null;
          cur.ctx.rerender();
        }
        return;
      }
      nState.pick = { key, source, id: card.id };
      cur.ctx.rerender();
    },
    commitFoundation(source) {
      const cur = nState.latest;
      const fMove = unambiguousFoundationMove(source, cur.legal);
      if (!fMove) return;
      nState.pick = null;
      cur.ctx.sendAction({ action: 'play_to_foundation', ...fMove });
    },
    move(option) {
      const cur = nState.latest;
      if (!option || !cur.selectedSource) return;
      nState.pick = null;
      const action = option.dest_col == null ? 'play_to_foundation' : 'move_work';
      cur.ctx.sendAction({ action, ...option });
    },
  };
  nState.latest = latest;

  const rosterKey = JSON.stringify([me, opponents.map((o) => o.id), myBoard?.deck_index ?? null]);
  let sc = nState.scaffold;
  const needScaffold = !sc || ctx.newGame || sc.rosterKey !== rosterKey || !root.contains(sc.bottomRow);

  if (needScaffold) {
    root.replaceChildren();
    const pods = new Map();

    const topRow = document.createElement('div');
    topRow.className = 'fch-perimeter-top nerts-opponents-row';
    for (const seat of opponents) {
      const p = boardBySeat.get(seat.id);
      const pod = renderSeatPod(seat, {
        isTurn: false,
        isOnline: onlineSet.has(seat.id),
        mediaState: video?.getSeatMediaState?.(seat.id),
        statText: `${view.scores?.[seat.id] ?? p?.score ?? 0} pts`,
        nertsCount: p?.nerts_count ?? 13,
        deckIndex: p?.deck_index,
        calloutText: p?.stuck_voted ? 'Stuck' : '',
        calloutKind: 'subtle',
      });
      pods.set(seat.id, pod);
      topRow.append(pod);
    }

    const peekSlot = document.createElement('div');
    peekSlot.className = 'nerts-peek-slot';

    const aceArea = document.createElement('div');
    aceArea.className = 'nerts-ace-area';
    const riverRow = document.createElement('div');
    riverRow.className = 'fch-row nerts-ace-row';
    aceArea.append(riverRow);

    const split = document.createElement('div');
    split.className = 'nerts-board-split';

    const summaryWrap = document.createElement('div');
    summaryWrap.className = 'nerts-summary-wrap';
    summaryWrap.hidden = true;

    const bottomRow = document.createElement('div');
    bottomRow.className = 'fch-row nerts-bottom-row';

    const selfPod = renderSeatPod(
      { id: me, name: seatName(seats, me) },
      {
        isSelf: true,
        isTurn: false,
        isOnline: true,
        mediaState: video?.getSeatMediaState?.(me),
        statText: `${view.scores?.[me] ?? myBoard?.score ?? 0} pts`,
        nertsCount: null,
        deckIndex: myBoard?.deck_index,
      },
    );
    const swGroup = document.createElement('div');
    swGroup.className = 'fch-row nerts-sw-group';
    bottomRow.append(selfPod, swGroup);

    if (opponents.length) root.append(topRow);
    root.append(peekSlot, aceArea, split, summaryWrap, bottomRow);

    sc = {
      rosterKey,
      topRow,
      pods,
      peekSlot,
      aceArea,
      riverRow,
      split,
      summaryWrap,
      bottomRow,
      selfPod,
      swGroup,
      lastAceSig: '',
      lastTableauSig: '',
      lastSwSig: '',
      lastSummarySig: '',
    };
    nState.scaffold = sc;
  } else {
    // Patch opponent & self pods in place without detaching mounted <video> slots
    for (const seat of opponents) {
      const pod = sc.pods.get(seat.id);
      if (!pod) continue;
      const p = boardBySeat.get(seat.id);
      patchSeatPod(pod, {
        isOnline: onlineSet.has(seat.id),
        statText: `${view.scores?.[seat.id] ?? p?.score ?? 0} pts`,
        nertsCount: p?.nerts_count ?? 13,
        calloutText: p?.stuck_voted ? 'Stuck' : '',
      });
    }
    patchSeatPod(sc.selfPod, {
      isOnline: true,
      statText: `${view.scores?.[me] ?? myBoard?.score ?? 0} pts`,
      nertsCount: null,
      calloutText: '',
    });
  }

  const scoring = view.phase === 'round_summary' || view.phase === 'game_over' || Boolean(view.finished);
  if (scoring) {
    sc.peekSlot.replaceChildren();
    sc.aceArea.hidden = true;
    sc.split.hidden = true;
    sc.swGroup.hidden = true;
    sc.summaryWrap.hidden = false;
    sc.bottomRow.classList.add('is-summary');

    const summarySig = JSON.stringify([view.version, view.finished, Boolean(legal.next_round), history.length]);
    if (sc.lastSummarySig !== summarySig) {
      sc.lastSummarySig = summarySig;
      sc.summaryWrap.replaceChildren();
      const latestRound = history[history.length - 1];
      if (latestRound?.caller_seat) {
        const caller = latestRound.caller_seat === me ? 'You' : cleanSeatLabel(seats, latestRound.caller_seat, me);
        const h = document.createElement('h3');
        h.className = 'nerts-round-headline';
        h.textContent = `Round ${latestRound.round ?? st.round ?? ''} · ${caller} called NERTS!`;
        sc.summaryWrap.append(h);
      }
      sc.summaryWrap.append(buildNertsPad());
      if (legal.next_round) {
        const next = document.createElement('button');
        next.type = 'button';
        next.className = 'btn primary';
        next.style.width = '100%';
        next.textContent = 'Deal Next Round';
        next.onclick = () => {
          nState.pick = null;
          lockActionButtons(next);
          nState.latest.ctx.sendAction({ action: 'next_round' });
        };
        sc.summaryWrap.append(next);
      }
      replayOnTable(sc.summaryWrap, view, ctx);
    }
    return;
  }

  // Playing phase
  sc.summaryWrap.hidden = true;
  sc.aceArea.hidden = false;
  sc.split.hidden = false;
  sc.swGroup.hidden = false;
  sc.bottomRow.classList.remove('is-summary');

  // Peeking-Edge Score Sheet
  const priorsFor = (sid) => history
    .map((r) => (r.seat_scores || []).find((s) => s.seat_id === sid)?.cumulative_score)
    .filter((v) => v != null)
    .slice(0, -1)
    .slice(-2);
  const nextOpp = opponents[0];
  sc.peekSlot.replaceChildren(renderPeekingScoreEdge({
    mode: 'individual',
    myLabel: cleanSeatLabel(seats, me, me),
    myScore: view.scores?.[me] ?? myBoard?.score ?? 0,
    myPriorScores: priorsFor(me),
    nextLabel: nextOpp ? cleanSeatLabel(seats, nextOpp.id, me) : '',
    nextScore: nextOpp ? (view.scores?.[nextOpp.id] ?? boardBySeat.get(nextOpp.id)?.score ?? 0) : null,
    nextPriorScores: nextOpp ? priorsFor(nextOpp.id) : [],
    onClick: openScore,
  }));

  const foundationMove = (index) => legal.foundation_plays?.find((option) =>
    option.foundation_index === index && sameSource(option.source, selectedSource));

  // Center Ace Foundations — preserve riverRow.scrollLeft across every opponent tick!
  const aceSig = JSON.stringify([
    foundations.map((f) => [f.index, f.count, f.cards?.[f.cards.length - 1]?.card?.id]),
    st.last_foundation_play?.foundation_index ?? null,
    selectedSource,
    (legal.foundation_plays || []).filter((o) => sameSource(o.source, selectedSource)),
  ]);

  if (sc.lastAceSig !== aceSig) {
    sc.lastAceSig = aceSig;
    const prevScroll = sc.riverRow.scrollLeft;
    sc.riverRow.replaceChildren();

    const newAce = document.createElement('button');
    newAce.type = 'button';
    const ace = foundationMove(null);
    newAce.className = ace ? 'btn primary' : 'btn subtle';
    newAce.disabled = !ace;
    newAce.setAttribute('aria-label', 'Start an ace');
    newAce.innerHTML = '+ A<span>ce</span>';
    newAce.onclick = () => nState.latest.move(ace);
    sc.riverRow.append(newAce);

    const lastPlayIdx = st.last_foundation_play?.foundation_index ?? null;
    const completedBadges = [];
    for (const pile of foundations) {
      const top = pile.cards?.[pile.cards.length - 1]?.card;
      if (!top) continue;
      const pileCount = pile.count ?? pile.cards?.length ?? 0;
      const topParts = cardParts(top);
      const isComplete = pileCount >= 13 || topParts.rankKey === 'king';
      if (isComplete) {
        completedBadges.push({ pile, top, parts: topParts });
        continue;
      }
      const option = foundationMove(pile.index);
      const card = renderCardEl(top, {
        compact: true,
        playable: Boolean(option),
        onClick: option ? () => nState.latest.move(option) : null,
      });
      const owner = players.find((p) => p.deck_index === top.deck_index);
      if (owner) {
        card.insertAdjacentHTML('beforeend', `<span class="nerts-owner">${nertsBack(top.deck_index)}</span>`);
        card.setAttribute('aria-label', `${card.getAttribute('aria-label')}, ${seatName(seats, owner.seat_id)}`);
      }
      if (option) card.classList.add('accepts-card');
      if (lastPlayIdx === pile.index) card.classList.add('just-landed');
      sc.riverRow.append(card);
    }

    if (completedBadges.length) {
      const doneGroup = document.createElement('div');
      doneGroup.className = 'nerts-completed-group';
      doneGroup.setAttribute('aria-label', `${completedBadges.length} completed foundation piles`);
      for (const { parts } of completedBadges) {
        const badge = document.createElement('span');
        badge.className = 'nerts-completed-pile' + (parts.red ? ' red' : '');
        badge.textContent = `✓ K${parts.suit}`;
        doneGroup.append(badge);
      }
      sc.riverRow.append(doneGroup);
    }

    sc.riverRow.scrollLeft = prevScroll;
    // Peers can play at speed without moving a target under the local pointer.
    // Bring a distant destination into reach only when this player selects a card.
    if (selectedSource && sc.focusSource !== selectedSource) {
      const target = ace ? newAce : sc.riverRow.querySelector('.accepts-card');
      if (target) {
        const row = sc.riverRow.getBoundingClientRect();
        const box = target.getBoundingClientRect();
        if (box.left < row.left) sc.riverRow.scrollLeft += box.left - row.left - 4;
        else if (box.right > row.right) sc.riverRow.scrollLeft += box.right - row.right + 4;
      }
    }
    sc.focusSource = selectedSource;
  }

  if (!myBoard) return;

  // Helper to attach stationary Play tab + upward swipe when a card has a foundation move
  const wireNertsCardInput = (cardEl, card, source, isSelected, hasMove, fMove, onClickFallback) => {
    if (!hasMove) return;
    cardEl.classList.add('nerts-has-move');
    if (fMove) {
      cardEl.classList.add('has-play-tab');
      if (!cardEl.querySelector('.fch-play-tab')) {
        const tab = document.createElement('span');
        tab.className = 'fch-play-tab';
        tab.setAttribute('aria-hidden', 'true');
        tab.innerHTML = playTabMarkup(card);
        cardEl.prepend(tab);
      }
      cardEl.onclick = null;
      attachCardInteractions(cardEl, {
        card,
        getSelectedId: () => (sameSource(source, nState.latest.selectedSource) ? card.id : null),
        onSelect: (_id, opts) => {
          if (opts?.preview) return;
          nState.latest.choose(source);
        },
        onCommit: () => nState.latest.commitFoundation(source),
      });
    } else if (onClickFallback) {
      cardEl.onclick = onClickFallback;
    }
    if (isSelected) cardEl.setAttribute('aria-pressed', 'true');
  };

  // Personal Tableau: rebuild only when myBoard, selection, or my legal moves change
  const tableauSig = JSON.stringify([
    myBoard.nerts_count,
    myBoard.nerts_top?.id ?? null,
    myBoard.work_piles?.map((p) => p.map((c) => c.id)),
    selectedSource,
    legal.foundation_plays,
    legal.work_moves,
    Boolean(legal.can_call_nerts),
  ]);

  if (sc.lastTableauSig !== tableauSig) {
    sc.lastTableauSig = tableauSig;
    sc.split.replaceChildren();
    sc.split.classList.add('nerts-hand-focus');

    const nertsCol = document.createElement('div');
    nertsCol.className = 'nerts-work-col';
    nertsCol.innerHTML = `<span class="muted" style="font-weight:800">NERTS · ${myBoard.nerts_count}</span>`;
    if (myBoard.nerts_top) {
      const isSel = selectedSource === 'nerts';
      const hasMove = hasAnyLegalMove('nerts', legal);
      const fMove = unambiguousFoundationMove('nerts', legal);
      const nerts = document.createElement('div');
      nerts.className = 'nerts-pile';
      if (myBoard.nerts_count > 1) nerts.innerHTML = nertsBack(myBoard.deck_index);
      const nCard = renderCardEl(myBoard.nerts_top, {
        compact: true,
        playable: hasMove,
        selected: isSel,
        onClick: hasMove ? () => nState.latest.choose('nerts') : null,
      });
      wireNertsCardInput(nCard, myBoard.nerts_top, 'nerts', isSel, hasMove, fMove, () => nState.latest.choose('nerts'));
      nerts.append(nCard);
      nertsCol.append(nerts);
    } else if (legal.can_call_nerts) {
      const callBtn = document.createElement('button');
      callBtn.type = 'button';
      callBtn.className = 'btn primary';
      callBtn.textContent = 'NERTS!';
      callBtn.onclick = () => {
        lockActionButtons(callBtn);
        nState.latest.ctx.sendAction({ action: 'call_nerts' });
      };
      nertsCol.append(callBtn);
    }
    sc.split.append(nertsCol);

    const workGrid = document.createElement('div');
    workGrid.className = 'nerts-work-grid';
    (myBoard.work_piles || []).slice(0, 4).forEach((pile, colIdx) => {
      const col = document.createElement('div');
      col.className = 'nerts-work-col';

      const drop = legal.work_moves?.find((option) =>
        option.dest_col === colIdx && sameSource(option.source, selectedSource));
      if (!pile.length) {
        const empty = document.createElement('button');
        empty.type = 'button';
        empty.className = 'fch-card cascade-top nerts-empty-work';
        empty.disabled = !drop;
        empty.setAttribute(
          'aria-label',
          drop
            ? `Place selected card in empty work column ${colIdx + 1}`
            : `Empty work column ${colIdx + 1}`,
        );
        if (drop) empty.classList.add('accepts-card');
        empty.onclick = () => nState.latest.move(drop);
        col.append(empty);
      } else {
        const stack = document.createElement('div');
        stack.className = 'nerts-work-stack' + (drop ? ' accepts-drop-col' : '');
        pile.forEach((card, cardIdx) => {
          const countFromHere = pile.length - cardIdx;
          const isBottom = countFromHere === 1;
          const isSel = typeof selectedSource === 'object'
            && selectedSource?.work === colIdx
            && cardIdx >= pile.length - (selectedSource.count || 1);
          const source = { work: colIdx, count: countFromHere };
          const hasMove = hasAnyLegalMove(source, legal);
          const fMove = isBottom ? unambiguousFoundationMove(source, legal) : null;
          const isDropTarget = Boolean(drop);
          const face = renderCardEl(card, {
            displayMode: 'cascadeTop',
            playable: isDropTarget || hasMove,
            selected: isSel,
            onClick: isDropTarget
              ? () => nState.latest.move(drop)
              : (hasMove ? () => nState.latest.choose(source) : null),
          });
          if (isDropTarget) {
            if (isBottom) face.classList.add('accepts-card');
          } else {
            wireNertsCardInput(face, card, source, isSel, hasMove, fMove, () => nState.latest.choose(source));
          }
          stack.append(face);
        });
        col.append(stack);
      }
      workGrid.append(col);
    });
    sc.split.append(workGrid);
  }

  // Stock + Waste + Stuck controls
  const stuckVotes = players.filter((p) => p.stuck_voted).length;
  const swSig = JSON.stringify([
    myBoard.stock_count,
    myBoard.waste_count,
    myBoard.waste_fan?.map((c) => c.id),
    myBoard.waste_top?.id ?? null,
    myBoard.stuck_voted,
    stuckVotes,
    players.length,
    Boolean(legal.can_flip_stock),
    Boolean(legal.can_vote_stuck),
    selectedSource === 'waste',
    hasAnyLegalMove('waste', legal),
    unambiguousFoundationMove('waste', legal)?.foundation_index ?? 'none',
  ]);

  if (sc.lastSwSig !== swSig) {
    sc.lastSwSig = swSig;
    sc.swGroup.replaceChildren();
    sc.swGroup.classList.add('nerts-hand-focus');

    const stockWrap = document.createElement('div');
    stockWrap.className = 'fch-trick-slot';
    const bothEmpty = myBoard.stock_count === 0 && myBoard.waste_count === 0;
    if (myBoard.stock_count > 0) {
      stockWrap.append(renderCardEl(null, {
        back: true,
        compact: true,
        deckIndex: myBoard.deck_index,
        playable: Boolean(legal.can_flip_stock),
        onClick: legal.can_flip_stock
          ? () => {
              nState.pick = null;
              nState.latest.ctx.sendAction({ action: 'flip_stock' });
            }
          : null,
      }));
    } else {
      const rec = document.createElement('button');
      rec.type = 'button';
      rec.className = 'fch-card compact nerts-recycle-slot';
      rec.disabled = bothEmpty || !legal.can_flip_stock;
      rec.textContent = bothEmpty ? '—' : '↻';
      rec.title = bothEmpty ? 'Stock and waste are empty' : 'Recycle waste to stock';
      rec.setAttribute('aria-label', bothEmpty ? 'Stock empty' : 'Recycle waste to stock');
      rec.onclick = (!bothEmpty && legal.can_flip_stock)
        ? () => {
            nState.pick = null;
            nState.latest.ctx.sendAction({ action: 'flip_stock' });
          }
        : null;
      stockWrap.append(rec);
    }
    const stLbl = document.createElement('span');
    stLbl.className = 'muted';
    stLbl.textContent = myBoard.stock_count > 0
      ? `Stock ${myBoard.stock_count}`
      : (bothEmpty ? 'Empty' : 'Recycle');
    stockWrap.append(stLbl);
    sc.swGroup.append(stockWrap);

    const wasteWrap = document.createElement('div');
    wasteWrap.className = 'fch-trick-slot';
    const fan = document.createElement('div');
    fan.className = 'nerts-waste-fan';
    const wasteCards = myBoard.waste_fan?.length ? myBoard.waste_fan : (myBoard.waste_top ? [myBoard.waste_top] : []);
    if (!wasteCards.length) {
      const empty = document.createElement('div');
      empty.className = 'fch-card compact nerts-empty-waste';
      fan.append(empty);
    } else {
      const wasteHasMove = hasAnyLegalMove('waste', legal);
      const wasteFMove = unambiguousFoundationMove('waste', legal);
      wasteCards.forEach((card, idx) => {
        const isTop = idx === wasteCards.length - 1;
        const isSel = isTop && selectedSource === 'waste';
        const el = renderCardEl(card, {
          compact: true,
          playable: isTop && wasteHasMove,
          selected: isSel,
          onClick: isTop && wasteHasMove ? () => nState.latest.choose('waste') : null,
        });
        if (isTop) {
          wireNertsCardInput(el, card, 'waste', isSel, wasteHasMove, wasteFMove, () => nState.latest.choose('waste'));
        }
        fan.append(el);
      });
    }
    wasteWrap.append(fan);
    const wLbl = document.createElement('span');
    wLbl.className = 'muted';
    wLbl.textContent = `Waste ${myBoard.waste_count}`;
    wasteWrap.append(wLbl);
    sc.swGroup.append(wasteWrap);

    const stuckBtn = document.createElement('button');
    stuckBtn.type = 'button';
    stuckBtn.className = myBoard.stuck_voted ? 'pill nerts-stuck-btn' : 'btn subtle nerts-stuck-btn';
    if (myBoard.stuck_voted) {
      stuckBtn.setAttribute('aria-pressed', 'true');
      stuckBtn.disabled = true;
    }
    const voteSuffix = stuckVotes > 0 ? ` ${stuckVotes}/${players.length}` : '';
    stuckBtn.textContent = myBoard.stuck_voted ? `Stuck ✓${voteSuffix}` : `Stuck?${voteSuffix}`;
    stuckBtn.onclick = () => {
      if (myBoard.stuck_voted) return;
      lockActionButtons(stuckBtn);
      nState.latest.ctx.sendAction({ action: 'vote_stuck' });
    };
    sc.swGroup.append(stuckBtn);
  }
}
