import { nertsBack, pip } from './pitch-deck.js';
import { cardParts, renderCardEl } from './cards.js';
import { attachCardInteractions, bindRootClear } from './hand.js';
import {
  renderPaperScorePad,
  renderPeekingScoreEdge,
  openPaperPadOverlay,
  replayOnTable,
} from './scorepad.js';
import {
  seatsClockwiseFrom,
  seatName,
  cleanSeatLabel,
  getRootState,
  lockActionButtons,
  escapeHtml,
  mountTableScaffold,
  showTableToast,
} from './table.js';

function nertsStateFor(root) {
  return getRootState(root, () => ({
    pick: null,
    latest: null,
    submitting: false,
    submittingVersion: -1,
    submittingUntil: 0,
    unlockSubmit: null,
    deferredRerender: false,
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

export function renderNerts(root, view, ctx) {
  const { seats, onlineSeatIds, mySeatId, video, sendAction, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const players = st.players || [];
  const stuckVotes = players.filter((p) => p.stuck_voted).length;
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

  if (ctx.newGame || view.version !== nState.submittingVersion) {
    nState.submitting = false;
    nState.unlockSubmit?.();
    nState.unlockSubmit = null;
  } else if (nState.submitting && performance.now() >= nState.submittingUntil) {
    nState.submitting = false;
  }
  if (ctx.newGame) {
    nState.pick = null;
    nState.deferredRerender = false;
  }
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

  const isSendLocked = () => Boolean(
    nState.submitting
    && nState.submittingVersion === (nState.latest?.view?.version ?? view.version)
    && performance.now() < nState.submittingUntil,
  );

  // Store latest handlers/state on nState so preserved DOM sub-trees always dispatch against fresh state
  const latest = {
    key,
    view,
    ctx,
    myBoard,
    legal,
    selectedSource,
    syncSelection: null,
    foundationMove(index) {
      const cur = nState.latest;
      return cur.legal.foundation_plays?.find((option) =>
        option.foundation_index === index && sameSource(option.source, cur.selectedSource)) || null;
    },
    workDropFor(colIdx) {
      const cur = nState.latest;
      return cur.legal.work_moves?.find((option) =>
        option.dest_col === colIdx && sameSource(option.source, cur.selectedSource)) || null;
    },
    send(payload) {
      const cur = nState.latest;
      if (isSendLocked()) return false;
      nState.submitting = true;
      nState.submittingVersion = cur.view.version;
      nState.submittingUntil = performance.now() + 900;
      nState.unlockSubmit?.();
      const timer = setTimeout(() => {
        if (nState.submittingVersion === cur.view.version) nState.submitting = false;
      }, 900);
      let observer = null;
      const cleanup = () => {
        clearTimeout(timer);
        observer?.disconnect();
        if (nState.unlockSubmit === cleanup) nState.unlockSubmit = null;
      };
      const fb = typeof document !== 'undefined' ? document.getElementById('table-feedback') : null;
      if (fb && typeof MutationObserver !== 'undefined') {
        observer = new MutationObserver(() => {
          if (fb.textContent && fb.textContent.trim()) {
            nState.submitting = false;
            cleanup();
          }
        });
        observer.observe(fb, { childList: true, characterData: true, subtree: true });
      }
      nState.unlockSubmit = cleanup;
      nState.pick = null;
      cur.selectedSource = null;
      cur.syncSelection?.();
      cur.ctx.sendAction(payload);
      return true;
    },
    choose(source) {
      const cur = nState.latest;
      if (isSendLocked()) return;
      if (cur.selectedSource && typeof source === 'object' && source?.work != null
        && !sameSource(source, cur.selectedSource)) {
        const drop = cur.workDropFor(source.work);
        if (drop) {
          cur.move(drop);
          return;
        }
      }
      const card = held(source, cur.myBoard);
      if (!card) return;
      if (sameSource(source, cur.selectedSource)) {
        // 2nd click on selected card: auto-commit unambiguous foundation play, else deselect cleanly
        const fMove = unambiguousFoundationMove(source, cur.legal);
        if (fMove) {
          cur.send({ action: 'play_to_foundation', ...fMove });
          return;
        }
        nState.pick = null;
        cur.selectedSource = null;
        cur.syncSelection?.();
        return;
      }
      if (!hasAnyLegalMove(source, cur.legal)) {
        if (nState.pick) {
          nState.pick = null;
          cur.selectedSource = null;
          cur.syncSelection?.();
        }
        return;
      }
      nState.pick = { key: cur.key, source, id: card.id };
      cur.selectedSource = source;
      cur.syncSelection?.();
    },
    commitFoundation(source) {
      const cur = nState.latest;
      const fMove = unambiguousFoundationMove(source, cur.legal);
      if (!fMove) return;
      cur.send({ action: 'play_to_foundation', ...fMove });
    },
    move(option) {
      const cur = nState.latest;
      if (!option || !cur.selectedSource) return;
      const action = option.dest_col == null ? 'play_to_foundation' : 'move_work';
      cur.send({ action, ...option });
    },
    flipStock() {
      const cur = nState.latest;
      if (!cur.legal.can_flip_stock) return;
      cur.send({ action: 'flip_stock' });
    },
    flushDeferred() {
      if (nState.deferredRerender) {
        nState.deferredRerender = false;
        nState.latest?.ctx.rerender();
      }
    },
  };
  nState.latest = latest;

  const rosterKey = JSON.stringify([me, opponents.map((o) => o.id)]);
  const sc = mountTableScaffold(root, 'nerts', ({ seatPod }) => {
    const topRow = document.createElement('div');
    topRow.className = 'fch-perimeter-top nerts-opponents-row';
    for (const seat of opponents) {
      const p = boardBySeat.get(seat.id);
      topRow.append(seatPod(seat, {
        isTurn: false,
        isOnline: onlineSet.has(seat.id),
        mediaState: video?.getSeatMediaState?.(seat.id) ?? null,
        statText: `${view.scores?.[seat.id] ?? p?.score ?? 0} pts`,
        nertsCount: p?.nerts_count ?? 13,
        deckIndex: p?.deck_index,
        calloutText: p?.stuck_voted ? 'Stuck' : '',
        calloutKind: 'subtle',
      }));
    }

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

    const selfPod = seatPod(
      { id: me, name: seatName(seats, me) },
      {
        isSelf: true,
        isTurn: false,
        isOnline: true,
        mediaState: video?.getSeatMediaState?.(me) ?? null,
        statText: `${view.scores?.[me] ?? myBoard?.score ?? 0} pts`,
        nertsCount: null,
        deckIndex: myBoard?.deck_index,
      },
    );
    const swGroup = document.createElement('div');
    swGroup.className = 'fch-row nerts-sw-group';
    bottomRow.append(selfPod, swGroup);

    const nodes = opponents.length
      ? [topRow, aceArea, split, summaryWrap, bottomRow]
      : [aceArea, split, summaryWrap, bottomRow];

    return {
      nodes,
      anchor: bottomRow,
      topRow,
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
  }, { key: rosterKey, reset: Boolean(ctx.newGame) });

  if (!sc.mountedFresh) {
    // Patch opponent & self pods in place without detaching mounted <video> slots
    for (const seat of opponents) {
      const p = boardBySeat.get(seat.id);
      sc.patchSeat(seat.id, {
        seat,
        isOnline: onlineSet.has(seat.id),
        mediaState: video?.getSeatMediaState?.(seat.id) ?? null,
        statText: `${view.scores?.[seat.id] ?? p?.score ?? 0} pts`,
        nertsCount: p?.nerts_count ?? 13,
        deckIndex: p?.deck_index,
        calloutText: p?.stuck_voted ? 'Stuck' : '',
        calloutKind: 'subtle',
      });
    }
    sc.patchSeat(me, {
      seat: { id: me, name: seatName(seats, me) },
      isSelf: true,
      isOnline: true,
      mediaState: video?.getSeatMediaState?.(me) ?? null,
      statText: `${view.scores?.[me] ?? myBoard?.score ?? 0} pts`,
      nertsCount: null,
      deckIndex: myBoard?.deck_index,
      calloutText: '',
    });
  }

  const scoring = view.phase === 'round_summary' || view.phase === 'game_over' || Boolean(view.finished);
  if (!scoring && myBoard && ctx.setTableMenuContent) {
    const stuckItem = document.createElement('button');
    stuckItem.type = 'button';
    stuckItem.dataset.menuIcon = 'hand';
    stuckItem.disabled = Boolean(myBoard.stuck_voted || !legal.can_vote_stuck);
    const voteSuffix = stuckVotes > 0 ? ` (${stuckVotes}/${players.length})` : '';
    stuckItem.textContent = myBoard.stuck_voted ? `Voted stuck ✓${voteSuffix}` : 'We’re stuck';
    stuckItem.dataset.menuDetail = myBoard.stuck_voted
      ? 'Waiting on the table to agree'
      : (stuckVotes > 0 ? `${stuckVotes} of ${players.length} voted stuck` : 'Vote to turn everyone’s stock');
    stuckItem.onclick = () => {
      if (myBoard.stuck_voted || !nState.latest.legal?.can_vote_stuck) return;
      ctx.closeTableMenu?.();
      nState.latest.ctx.sendAction({ action: 'vote_stuck' });
    };
    ctx.setTableMenuContent('This Table', [stuckItem]);
  }
  if (!scoring && stuckVotes > 0) {
    showTableToast(root, `${stuckVotes} of ${players.length} voted stuck`, {
      key: `nerts:stuck:${st.round || 1}:${stuckVotes}:${Boolean(myBoard?.stuck_voted)}`,
      detail: myBoard?.stuck_voted ? 'Waiting for the rest of the table' : 'Open Menu if you’re stuck too',
      tone: 'warning',
      duration: 3600,
    });
  }
  if (scoring) {
    bindRootClear(root, () => false);
    sc.syncSlot('scorePeek', null, sc.aceArea);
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
  sc.syncSlot('scorePeek', renderPeekingScoreEdge({
    mode: 'individual',
    myLabel: cleanSeatLabel(seats, me, me),
    myScore: view.scores?.[me] ?? myBoard?.score ?? 0,
    myPriorScores: priorsFor(me),
    nextLabel: nextOpp ? cleanSeatLabel(seats, nextOpp.id, me) : '',
    nextScore: nextOpp ? (view.scores?.[nextOpp.id] ?? boardBySeat.get(nextOpp.id)?.score ?? 0) : null,
    nextPriorScores: nextOpp ? priorsFor(nextOpp.id) : [],
    onClick: openScore,
  }), sc.aceArea);

  const foundationMove = (index) => latest.foundationMove(index);

  // Center Ace Foundations — preserve riverRow.scrollLeft across every opponent tick
  // and patch local selection targets in place without tearing down DOM!
  const aceSig = JSON.stringify([
    foundations.map((f) => [f.index, f.count, f.cards?.[f.cards.length - 1]?.card?.id]),
    st.last_foundation_play?.foundation_index ?? null,
    (legal.foundation_plays || []).map((o) => o.foundation_index),
  ]);

  if (sc.lastAceSig !== aceSig) {
    sc.lastAceSig = aceSig;
    const prevScroll = sc.riverRow.scrollLeft;
    sc.riverRow.replaceChildren();

    const newAce = document.createElement('button');
    newAce.type = 'button';
    newAce.dataset.newAce = '1';
    const ace = foundationMove(null);
    newAce.className = ace ? 'btn primary' : 'btn subtle';
    newAce.disabled = !ace;
    newAce.setAttribute('aria-label', 'Start an ace');
    newAce.innerHTML = '+ A<span>ce</span>';
    newAce.onclick = () => {
      const opt = nState.latest.foundationMove(null);
      if (opt) nState.latest.move(opt);
    };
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
      const canEverAccept = Boolean(legal.foundation_plays?.some((o) => o.foundation_index === pile.index));
      const option = foundationMove(pile.index);
      const card = renderCardEl(top, {
        compact: true,
        playable: Boolean(option),
        onClick: canEverAccept
          ? () => {
              const curOpt = nState.latest.foundationMove(pile.index);
              if (curOpt) nState.latest.move(curOpt);
            }
          : null,
      });
      card.dataset.foundationIndex = String(pile.index);
      if (card.tagName === 'BUTTON') card.disabled = !option;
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
  }

  if (!myBoard) {
    bindRootClear(root, () => false);
    return;
  }

  // Helper to attach stationary Play tab + upward swipe when a card has a foundation move
  const wireNertsCardInput = (cardEl, card, source, isSelected, hasMove, fMove, onClickFallback) => {
    if (!hasMove) return;
    cardEl.classList.add('nerts-has-move');
    if (fMove) {
      cardEl.classList.add('has-play-tab', 'fch-swipeable');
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
          if (opts?.cancelled) {
            nState.latest.flushDeferred();
            return;
          }
          nState.latest.choose(source);
        },
        onCommit: () => nState.latest.commitFoundation(source),
        isLocked: () => isSendLocked(),
      });
    } else if (onClickFallback) {
      cardEl.onclick = onClickFallback;
    }
    cardEl.setAttribute('aria-pressed', String(Boolean(isSelected)));
  };

  // Personal Tableau: rebuild ONLY when myBoard or legal moves change (never on local selection or mid-swipe!)
  const tableauSig = JSON.stringify([
    myBoard.nerts_count,
    myBoard.nerts_top?.id ?? null,
    myBoard.work_piles?.map((p) => p.map((c) => c.id)),
    legal.foundation_plays,
    legal.work_moves,
    Boolean(legal.can_call_nerts),
  ]);

  if (sc.lastTableauSig !== tableauSig) {
    if (sc.split.querySelector('.pulling')) {
      nState.deferredRerender = true;
    } else {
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
        nCard.dataset.nertsSource = 'nerts';
        nCard.dataset.hasMove = hasMove ? '1' : '0';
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

        const drop = latest.workDropFor(colIdx);
        const canEverDrop = Boolean(legal.work_moves?.some((option) => option.dest_col === colIdx));
        if (!pile.length) {
          const empty = document.createElement('button');
          empty.type = 'button';
          empty.dataset.emptyWorkCol = String(colIdx);
          empty.className = 'fch-card cascade-top nerts-empty-work'
            + (drop ? ' playable accepts-card' : '');
          empty.disabled = !drop;
          empty.setAttribute(
            'aria-label',
            drop
              ? `Place selected card in empty work column ${colIdx + 1}`
              : `Empty work column ${colIdx + 1}`,
          );
          empty.onclick = () => {
            const curDrop = nState.latest.workDropFor(colIdx);
            if (curDrop) nState.latest.move(curDrop);
          };
          col.append(empty);
        } else {
          const stack = document.createElement('div');
          stack.dataset.workCol = String(colIdx);
          stack.className = 'nerts-work-stack' + (drop ? ' accepts-drop-col nerts-work-accepts' : '');
          stack.onclick = (e) => {
            if (e.target.closest('button:not(:disabled)')) return;
            const curDrop = nState.latest.workDropFor(colIdx);
            if (curDrop) nState.latest.move(curDrop);
          };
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
            const needButton = hasMove || (isBottom && canEverDrop);
            const face = renderCardEl(card, {
              displayMode: 'cascadeTop',
              playable: (isDropTarget && isBottom) || (!isDropTarget && hasMove),
              selected: !isDropTarget && isSel,
              onClick: needButton
                ? () => {
                    const curDrop = nState.latest.workDropFor(colIdx);
                    if (curDrop) nState.latest.move(curDrop);
                    else if (hasMove) nState.latest.choose(source);
                  }
                : null,
            });
            face.dataset.workCol = String(colIdx);
            face.dataset.workCount = String(countFromHere);
            face.dataset.isBottom = isBottom ? '1' : '0';
            face.dataset.hasMove = hasMove ? '1' : '0';
            face.dataset.baseLabel = face.getAttribute('aria-label') || '';
            if (face.tagName === 'BUTTON') {
              face.disabled = !(hasMove || (isBottom && isDropTarget));
            }
            wireNertsCardInput(face, card, source, !isDropTarget && isSel, hasMove, fMove, () => {
              const curDrop = nState.latest.workDropFor(colIdx);
              if (curDrop) nState.latest.move(curDrop);
              else nState.latest.choose(source);
            });
            if (isDropTarget && isBottom) {
              face.classList.remove('nerts-has-move');
              face.classList.add('nerts-work-accepts', 'accepts-card');
            }
            stack.append(face);
          });
          col.append(stack);
        }
        workGrid.append(col);
      });
      sc.split.append(workGrid);
    }
  }

  // Stock + Waste + Stuck controls — exclude local waste selection so selection never tears down swGroup!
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
    hasAnyLegalMove('waste', legal),
    unambiguousFoundationMove('waste', legal)?.foundation_index ?? 'none',
  ]);

  if (sc.lastSwSig !== swSig) {
    if (sc.swGroup.querySelector('.pulling')) {
      nState.deferredRerender = true;
    } else {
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
          onClick: legal.can_flip_stock ? () => nState.latest.flipStock() : null,
        }));
      } else {
        const rec = document.createElement('button');
        rec.type = 'button';
        rec.className = 'fch-card compact nerts-recycle-slot';
        rec.disabled = bothEmpty || !legal.can_flip_stock;
        rec.textContent = bothEmpty ? '—' : '↻';
        rec.title = bothEmpty ? 'Stock and waste are empty' : 'Recycle waste to stock';
        rec.setAttribute('aria-label', bothEmpty ? 'Stock empty' : 'Recycle waste to stock');
        rec.onclick = (!bothEmpty && legal.can_flip_stock) ? () => nState.latest.flipStock() : null;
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
            el.dataset.nertsSource = 'waste';
            el.dataset.hasMove = wasteHasMove ? '1' : '0';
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
    }
  }

  // Patch local selection classes & drop targets in place across riverRow, split, and swGroup
  const syncSelectionInPlace = () => {
    const cur = nState.latest;
    const sel = cur.selectedSource;

    const newAceBtn = sc.riverRow.querySelector('[data-new-ace="1"]');
    const ace = cur.foundationMove(null);
    if (newAceBtn) {
      newAceBtn.className = ace ? 'btn primary' : 'btn subtle';
      newAceBtn.disabled = !ace;
    }
    for (const fCard of sc.riverRow.querySelectorAll('[data-foundation-index]')) {
      const fIdx = Number(fCard.dataset.foundationIndex);
      const opt = cur.foundationMove(fIdx);
      fCard.classList.toggle('playable', Boolean(opt));
      fCard.classList.toggle('accepts-card', Boolean(opt));
      if (fCard.tagName === 'BUTTON') fCard.disabled = !opt;
    }
    // Peers can play at speed without moving a target under the local pointer.
    // Bring a distant destination into reach only when this player selects a card.
    if (sel && !sameSource(sc.focusSource, sel)) {
      const target = ace ? newAceBtn : sc.riverRow.querySelector('.accepts-card');
      if (target) {
        const row = sc.riverRow.getBoundingClientRect();
        const box = target.getBoundingClientRect();
        if (box.left < row.left) sc.riverRow.scrollLeft += box.left - row.left - 4;
        else if (box.right > row.right) sc.riverRow.scrollLeft += box.right - row.right + 4;
      }
    }
    sc.focusSource = sel;

    const nertsCard = sc.split.querySelector('[data-nerts-source="nerts"]');
    if (nertsCard) {
      const isSel = sel === 'nerts';
      nertsCard.classList.toggle('selected', isSel);
      if (nertsCard.dataset.hasMove === '1') nertsCard.setAttribute('aria-pressed', String(isSel));
    }

    for (const emptyBtn of sc.split.querySelectorAll('[data-empty-work-col]')) {
      const colIdx = Number(emptyBtn.dataset.emptyWorkCol);
      const drop = cur.workDropFor(colIdx);
      const hasDrop = Boolean(drop);
      emptyBtn.disabled = !hasDrop;
      emptyBtn.classList.toggle('playable', hasDrop);
      emptyBtn.classList.toggle('accepts-card', hasDrop);
      emptyBtn.setAttribute(
        'aria-label',
        hasDrop
          ? `Place selected card in empty work column ${colIdx + 1}`
          : `Empty work column ${colIdx + 1}`,
      );
    }

    for (const stack of sc.split.querySelectorAll('.nerts-work-stack[data-work-col]')) {
      const colIdx = Number(stack.dataset.workCol);
      const drop = cur.workDropFor(colIdx);
      const isDropTarget = Boolean(drop);
      stack.classList.toggle('accepts-drop-col', isDropTarget);
      stack.classList.toggle('nerts-work-accepts', isDropTarget);
      for (const face of stack.querySelectorAll('.fch-card[data-work-col]')) {
        const countFromHere = Number(face.dataset.workCount);
        const isBottom = face.dataset.isBottom === '1';
        const hasMove = face.dataset.hasMove === '1';
        const isSel = typeof sel === 'object'
          && sel?.work === colIdx
          && countFromHere <= (sel.count || 1);
        face.classList.toggle('selected', !isDropTarget && isSel);
        face.classList.toggle('nerts-has-move', hasMove && !(isDropTarget && isBottom));
        face.classList.toggle('nerts-work-accepts', isDropTarget && isBottom);
        face.classList.toggle('accepts-card', isDropTarget && isBottom);
        face.classList.toggle('playable', (isDropTarget && isBottom) || (!isDropTarget && hasMove));
        if (face.tagName === 'BUTTON') {
          face.disabled = !(hasMove || (isDropTarget && isBottom));
        }
        if (hasMove) face.setAttribute('aria-pressed', String(!isDropTarget && isSel));
        const baseLabel = face.dataset.baseLabel || '';
        if (baseLabel) {
          face.setAttribute(
            'aria-label',
            isDropTarget && isBottom ? `${baseLabel}, place selected card here` : baseLabel,
          );
        }
      }
    }

    const wasteCard = sc.swGroup.querySelector('[data-nerts-source="waste"]');
    if (wasteCard) {
      const isSel = sel === 'waste';
      wasteCard.classList.toggle('selected', isSel);
      if (wasteCard.dataset.hasMove === '1') wasteCard.setAttribute('aria-pressed', String(isSel));
    }
  };
  latest.syncSelection = syncSelectionInPlace;
  syncSelectionInPlace();

  bindRootClear(root, () => {
    if (!nState.pick) return false;
    nState.pick = null;
    if (nState.latest) {
      nState.latest.selectedSource = null;
      nState.latest.syncSelection?.();
    }
    return true;
  });
}
