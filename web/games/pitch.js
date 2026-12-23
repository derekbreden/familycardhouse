import { focusIfKeyboard, openModalDialog } from '../settings.js';
import { applyPlayerNameSizing, playerNameSpan } from '../player-name.js';
import { back, pip } from './pitch-deck.js';
import { mountPitch, pitchFace, pitchPace } from './pitch-table.js';
import {
  SUIT_SYMBOLS,
  SUIT_TEXT_SYMBOLS,
  SUIT_NAMES,
  cardParts,
  sameColorSuit,
  orderPitchHand,
  pitchExchangePartition,
  pitchCardRole,
  suitChipHtml,
  withTextPresentation,
  jesterHatSvg,
} from './cards.js';
import { renderHeldFan, prefersReducedMotion } from './hand.js';
import { renderPaperScorePad, openPaperPadOverlay } from './scorepad.js';
import { cleanupBetweenHands } from './between.js';
import {
  MEDALLION_EASE,
  captureMedallionSnapshot,
  captureWonPileRect,
  cleanupMedallion,
  createDealMedallionButton,
  createWonTricksPile,
  runScoringSequence,
} from './medallion.js';
import {
  seatsClockwiseFrom,
  seatName,
  cleanSeatLabel,
  getRootState,
  lockActionButtons,
  element,
  showTableToast,
} from './table.js';

const mountedTables = new WeakMap();

function pitchStateFor(root) {
  return getRootState(root, () => ({
    selectedDiscardIds: new Set(),
    previewTrumpSuit: null,
    chosenSuit: null,
    partnerStepActive: false,
    chosenPartnerRank: null,
    lastHandVersionKey: '',
    bookDialog: null,
    deferredRender: null,
    waitingSwipeFlush: false,
    renderedVersion: -1,
  }), 'pitch');
}

function getAllowedAction(view, name) {
  const allowed = view.legal_actions?.allowed;
  if (!Array.isArray(allowed)) return null;
  return allowed.find((a) => a.action === name) || null;
}

function partnerCardOptions(suit, hand, pointsMode = 'thirteen', firstJokerHigh = true, allowCallJoker = false) {
  const offSuit = sameColorSuit(suit);
  const hasStd = (s, r) => hand.some((c) => {
    const p = cardParts(c);
    return !p.isJoker && p.suitKey === s && p.rankKey === r;
  });
  const hasJoker = (hi) => hand.some((c) => {
    const p = cardParts(c);
    return p.isJoker && p.isHighJoker === hi;
  });
  const jokerCount = hand.filter((c) => cardParts(c).isJoker).length;
  const std = (key, label, rankKey, cardSuit = suit) => ({
    key, rank: label, suit: cardSuit, name: rankKey + ' of ' + SUIT_NAMES[cardSuit],
    label: `${label}${SUIT_SYMBOLS[cardSuit] || ''}`,
    red: cardSuit === 'hearts' || cardSuit === 'diamonds',
    held: hasStd(cardSuit, rankKey),
  });
  const opts = [
    std('ace', 'A', 'ace'),
    std('king', 'K', 'king'),
    std('queen', 'Q', 'queen'),
    std('jack', 'J', 'jack'),
  ];
  if (pointsMode !== 'three') {
    opts.push(std('off_jack', 'J', 'jack', offSuit));
    if (firstJokerHigh) {
      if (allowCallJoker) {
        opts.push({ key: 'joker', label: 'Joker', joker: 'high', red: false, held: jokerCount >= 2 });
      }
    } else {
      opts.push({ key: 'high_joker', label: 'High Joker', joker: 'high', red: false, held: hasJoker(true) });
      opts.push({ key: 'low_joker', label: 'Low Joker', joker: 'low', red: false, held: hasJoker(false) });
    }
  }
  opts.push(
    std('ten', '10', 'ten'),
    std('nine', '9', 'nine'),
    std('eight', '8', 'eight'),
    std('seven', '7', 'seven'),
    std('six', '6', 'six'),
    std('five', '5', 'five'),
    std('four', '4', 'four'),
    std('three', '3', 'three'),
  );
  if (pointsMode === 'thirteen') {
    opts.push(std('off_three', '3', 'three', offSuit));
  }
  opts.push(std('two', '2', 'two'));
  return opts;
}

const pendingChoices = new WeakMap();

function buildTrumpChoice(root, view, ctx, callPartner, options, pState, onSuitPick) {
  const calling = callPartner && pState.partnerStepActive && pState.chosenSuit;
  const well = document.createElement('div');
  well.className = 'bid-well pc-decision';
  const heading = document.createElement('div');
  heading.className = 'pc-decision-head';
  const group = document.createElement('div');
  group.className = calling ? 'pc-options' : 'pc-suits';
  group.setAttribute('role', 'group');
  group.setAttribute('aria-label', calling ? 'Call a card or play alone' : 'Trump suit');
  well.append(heading, group);

  function button(cls, label, click) {
    const control = document.createElement('button');
    control.type = 'button';
    control.className = 'btn ' + cls;
    control.textContent = label;
    control.onclick = click;
    return control;
  }
  function redraw(event, select) {
    ctx.rerender();
    if (!event.detail) root.querySelector(select)?.focus({ preventScroll: true });
  }
  function lock() {
    well.setAttribute('aria-busy', 'true');
    for (const control of well.querySelectorAll('button')) control.disabled = true;
  }
  const commit = button('primary pc-commit', '', event => {
    if (!pState.chosenSuit || pendingChoices.has(root) || !well.isConnected) return;
    if (callPartner && !calling) {
      pState.partnerStepActive = true;
      pState.chosenPartnerRank = null;
      redraw(event, '.pc-options button');
      return;
    }
    if (calling && !pState.chosenPartnerRank) return;
    const action = { action: 'choose_trump', suit: pState.chosenSuit };
    if (calling) action.call_partner_rank = pState.chosenPartnerRank;
    lock();
    pendingChoices.set(root, view.version);
    ctx.sendAction(action);
  });
  function updateCall() {
    const selected = options.find(opt => opt.key === pState.chosenPartnerRank);
    const alone = pState.chosenPartnerRank === 'alone';
    commit.disabled = !selected && !alone;
    if (alone) {
      commit.textContent = 'Play alone';
    } else if (selected && !selected.joker && selected.suit && selected.rank) {
      commit.innerHTML = `<span class="fch-action-card"><span class="fch-action-verb">Call</span>${suitChipHtml(selected.rank, selected.suit)}</span>`;
    } else if (selected) {
      commit.textContent = 'Call ' + withTextPresentation(selected.label);
    } else {
      commit.textContent = 'Call a card';
    }
    if (selected && !selected.joker) commit.setAttribute('aria-label', 'Call ' + selected.name);
    else commit.removeAttribute('aria-label');
    for (const b of group.children) b.setAttribute('aria-pressed', String(b.value === pState.chosenPartnerRank));
  }
  if (calling) {
    const suit = document.createElement('span');
    suit.className = 'pc-trump-name';
    suit.innerHTML = pip(pState.chosenSuit);
    const name = document.createElement('span');
    name.textContent = SUIT_NAMES[pState.chosenSuit];
    suit.append(name);
    const change = button('pc-change', 'Change', event => {
      pState.chosenPartnerRank = pState.chosenSuit = pState.previewTrumpSuit = null;
      pState.partnerStepActive = false;
      redraw(event, '.pc-suits button');
    });
    change.setAttribute('aria-label', 'Change trump suit');
    heading.append(suit, change);
    const select = event => {
      pState.chosenPartnerRank = event.currentTarget.value;
      updateCall();
    };
    for (const opt of options) {
      const card = button('pc-rank', '', select);
      card.value = opt.key;
      card.setAttribute('aria-label', opt.name || opt.label);
      if (opt.joker) {
        card.classList.add('pc-joker');
        card.innerHTML = '<b>' + (opt.key === 'joker' ? 'Jkr' : opt.joker === 'high' ? 'Hi' : 'Lo') + '</b>' + jesterHatSvg(opt.joker === 'high');
      } else {
        if (opt.red) card.classList.add('pc-red');
        card.innerHTML = '<b>' + opt.rank + '</b>' + pip(opt.suit);
      }
      group.append(card);
    }
    const alone = button('pc-alone', 'Alone', select);
    alone.value = 'alone';
    group.append(alone);
    const footer = document.createElement('div');
    footer.className = 'fch-row';
    footer.append(commit);
    well.append(footer);
    updateCall();
  } else {
    for (const suit of ['clubs', 'diamonds', 'hearts', 'spades']) {
      const option = button('pc-suit', '', () => {
        pState.chosenSuit = suit;
        pState.chosenPartnerRank = null;
        for (const b of group.children) {
          b.setAttribute('aria-pressed', String(b.value === suit));
        }
        commit.disabled = false;
        commit.textContent = callPartner
          ? 'Choose a card'
          : 'Make ' + SUIT_NAMES[suit].toLowerCase() + ' trump';
        root.querySelector('.pitch-surface')?._medallion?.updateSuitPreview?.(suit);
        if (!onSuitPick?.(suit)) ctx.rerender();
      });
      option.value = suit;
      option.innerHTML = pip(suit);
      option.append(SUIT_NAMES[suit]);
      option.setAttribute('aria-pressed', String(pState.chosenSuit === suit));
      group.append(option);
    }
    commit.disabled = !pState.chosenSuit;
    commit.textContent = callPartner ? 'Choose a card' : pState.chosenSuit
      ? 'Make ' + SUIT_NAMES[pState.chosenSuit].toLowerCase() + ' trump' : 'Choose trump';
    well.append(commit);
  }
  if (pendingChoices.has(root)) lock();
  return well;
}


function prestageOffSuitDiscards(targetSet, hand, trumpSuit, pointsMode, discardAction) {
  targetSet.clear();
  if (!discardAction) return;
  const discardable = new Set(discardAction.discardable_card_ids || hand.map((c) => c.id));
  const mandatory = new Set(discardAction.mandatory_discard_card_ids || []);
  const minDiscard = discardAction.min_cards ?? 0;
  const maxDiscard = discardAction.max_cards ?? discardable.size;

  for (const c of hand) {
    if (discardable.has(c.id) && mandatory.has(c.id)) {
      targetSet.add(c.id);
    }
  }

  const offSuits = hand
    .filter((c) => discardable.has(c.id) && !targetSet.has(c.id) && !pitchCardRole(c, trumpSuit, pointsMode).isTrump)
    .sort((a, b) => (a.id || 0) - (b.id || 0));

  const target = Math.max(minDiscard, Math.min(maxDiscard, targetSet.size + offSuits.length));
  for (const c of offSuits) {
    if (targetSet.size >= target) break;
    targetSet.add(c.id);
  }
}

const signedPoints = n => n < 0 ? '−' + -n : '+' + n;
const countPoints = n => n + (n === 1 ? ' point' : ' points');

// Physical cards in trump order. Low belongs to its ledger recipient, which can
// differ from the trick winner. Game is a single award for the most pips.
export function pitchScoreSides(state) {
  const {last_ledger: ledger, seats, rules = {}, completed_tricks: tricks} = state;
  const fixed = seats.length === 4 || seats.length === 6;
  const pairs = seats.length === 6 && rules.six_player_teams === '2v2v2';
  const bidder = ledger.high_bidder;
  const others = seats.filter(id => id !== bidder);
  const mates = fixed
    ? others.filter(id => (seats.indexOf(id) - seats.indexOf(bidder)) % (pairs ? 3 : 2) === 0)
    : [ledger.partner].filter(Boolean);
  const rest = others.filter(id => !mates.includes(id));
  const defenders = pairs ? rest.slice(0, 2).map(id => [id, seats[seats.indexOf(id) + 3]]) : [rest];
  const game = ledger.awards.some(a => a.category === 'game') && tricks?.length;
  const values = {ten:10, ace:4, king:3, queen:2, jack:1};
  const order = !fixed && rules.points_mode === 'thirteen'
    ? ['three','off_three','high','jack','off_jack','high_joker','low_joker','ten','low']
    : ['high','jack','off_jack','high_joker','low_joker','ten','three','off_three','low','game'];
  return [[bidder, ...mates], ...defenders].map(members => {
    const awards = ledger.awards.filter(a => members.includes(a.won_by))
      .sort((a,b) => order.indexOf(a.category) - order.indexOf(b.category));
    const pips = game ? tricks.filter(t => members.includes(t.winner)).reduce((sum,t) =>
      sum + t.plays.reduce((n,p) => n + (values[cardParts(p.card).rankKey] || 0), 0), 0) : null;
    // A single Jack can also be the highest or lowest trump in classic Pitch.
    const byCard = new Map();
    for (const award of awards) {
      const key = award.card?.id ?? award.category;
      if (!byCard.has(key)) byCard.set(key, []);
      byCard.get(key).push(award);
    }
    return {members, awards, marks: [...byCard.values()], pips, points: awards.reduce((sum,a) => sum + a.points, 0)};
  });
}

export function renderPitch(root, view, ctx) {
  const { seats, mySeatId, sendAction, prefs, rerender } = ctx;
  const st = view.state || {};
  const me = view.seat || mySeatId;
  const activeSeats = view.active_seats || [];
  const scoring = view.phase === 'hand_summary' || view.phase === 'game_over';
  const myTurn = !scoring && activeSeats.includes(me);
  const handRaw = st.your_hand || st.hand || [];
  const auc = st.auction || {};
  const scores = view.scores || {};
  const rules = st.rules || {};
  const pointsMode = rules.points_mode || 'thirteen';
  const firstJokerHigh = rules.first_joker_high ?? true;
  const allowCallJoker = rules.allow_call_joker ?? false;

  const pState = pitchStateFor(root);
  // Never tear down the Pitch surface while the player is actively holding/swiping a card upward.
  const activeSwipe = !ctx.newGame && root.querySelector('.pc-hand:not([data-submitting="true"]) .pc-held.pulling');
  if (activeSwipe) {
    pState.deferredRender = { view, ctx };
    if (!pState.waitingSwipeFlush) {
      pState.waitingSwipeFlush = true;
      const flush = () => {
        window.removeEventListener('pointerup', flush, true);
        window.removeEventListener('pointercancel', flush, true);
        setTimeout(() => {
          pState.waitingSwipeFlush = false;
          const pending = pState.deferredRender;
          if (!pending) return;
          if (root.querySelector('.pc-hand:not([data-submitting="true"]) .pc-held.pulling')) return;
          const submittingHand = root.querySelector('.pc-hand[data-submitting="true"]');
          if (submittingHand && pending.view.version <= pState.renderedVersion) {
            pState.deferredRender = null;
            return;
          }
          pState.deferredRender = null;
          renderPitch(root, pending.view, pending.ctx);
        }, 0);
      };
      window.addEventListener('pointerup', flush, true);
      window.addEventListener('pointercancel', flush, true);
    }
    return;
  }
  pState.deferredRender = null;
  pState.renderedVersion = view.version;

  const reorderHandInPlace = (nextTrumpSuit) => {
    const surface = root.querySelector('.pitch-surface');
    if (surface?._reorderHand) {
      const nextOrdered = orderPitchHand(handRaw, { trumpSuit: nextTrumpSuit, pointsMode, firstJokerHigh });
      return Boolean(surface._reorderHand(nextOrdered, nextTrumpSuit));
    }
    return false;
  };
  const handKey = `${me}:${st.hand_number || 0}:${st.dealer || ''}:${view.phase}`;
  if (ctx.newGame) pState.previewTrumpSuit = null;
  if (ctx.newGame || handKey !== pState.lastHandVersionKey) {
    pState.lastHandVersionKey = handKey;
    if (view.phase === 'auction') {
      pState.previewTrumpSuit = null;
    }
    if (view.phase === 'choose_trump' || view.phase === 'choose_trump_and_partner') {
      pState.chosenSuit = pState.previewTrumpSuit;
      pState.partnerStepActive = false;
      pState.chosenPartnerRank = null;
    }
    if (view.phase === 'exchange') {
      prestageOffSuitDiscards(pState.selectedDiscardIds, handRaw, st.trump, pointsMode, getAllowedAction(view, 'discard'));
    } else {
      pState.selectedDiscardIds.clear();
      if (view.phase === 'play' || view.phase === 'cut') {
        pState.previewTrumpSuit = null;
        pState.chosenSuit = null;
        pState.partnerStepActive = false;
        pState.chosenPartnerRank = null;
      }
    }
  }

  const isChooseTrumpPhase = view.phase === 'choose_trump' || view.phase === 'choose_trump_and_partner';
  if (ctx.newGame || !isChooseTrumpPhase || pendingChoices.get(root) !== view.version) pendingChoices.delete(root);
  const activeSortTrump = st.trump
    || (isChooseTrumpPhase && myTurn ? pState.chosenSuit : null)
    || pState.previewTrumpSuit;
  const orderedHand = orderPitchHand(handRaw, { trumpSuit: activeSortTrump, pointsMode, firstJokerHigh });

  const lastBidBySeat = new Map();
  for (const entry of auc.history || []) {
    const sid = entry.seat || entry.seat_id;
    if (!sid) continue;
    const b = entry.bid && typeof entry.bid === 'object' ? entry.bid : entry;
    const kind = String(b.kind || '').toLowerCase();
    if (kind === 'moon' || entry.moon) {
      lastBidBySeat.set(sid, { text: 'Moon', kind: 'alert' });
    } else if (kind === 'pass' || entry.pass || (b.amount == null && typeof entry.bid !== 'number')) {
      lastBidBySeat.set(sid, { text: 'Pass', kind: 'subtle' });
    } else {
      lastBidBySeat.set(sid, { text: `Bid ${b.amount ?? entry.bid}`, kind: 'brass' });
    }
  }

  const tricks = pitchTricks(root, view, ctx, pState);
  captureMedallionSnapshot(root);
  mountedTables.get(root)?.();
  cleanupBetweenHands(root);
  root.replaceChildren();

  const seatList = st.seats || seats.map((s) => s.id);
  const isFixedTeams = seatList.length === 4 || seatList.length === 6;
  const isThreePairs = isFixedTeams && seatList.length === 6 && st.rules?.six_player_teams === '2v2v2';
  const teamForSeat = (sid) => {
    const idx = seatList.indexOf(sid);
    if (!isFixedTeams || idx < 0) return [sid];
    const mod = isThreePairs ? 3 : 2;
    return seatList.filter((_, i) => i % mod === idx % mod);
  };
  const joinNames = (ids) => {
    const list = ids.map((sid) => cleanSeatLabel(seats, sid, me));
    if (list.length <= 2) return list.join(' & ');
    return list.slice(0, -1).join(', ') + ' & ' + list.at(-1);
  };
  const history = (st.ledger_history && st.ledger_history.length)
    ? st.ledger_history
    : (st.last_ledger ? [st.last_ledger] : []);

  const buildPitchPad = (summary = false) => {
    let columns = [];
    let teamMembers = {};
    if (isThreePairs) {
      const pairs = [0, 1, 2].map((g) => seatList.filter((_, i) => i % 3 === g));
      const selfGroupIdx = Math.max(0, pairs.findIndex((p) => p.includes(me)));
      const ordered = [pairs[selfGroupIdx], ...pairs.filter((_, i) => i !== selfGroupIdx)];
      columns = ordered.map((members, idx) => {
        const id = `pair_${idx}`;
        teamMembers[id] = members;
        const labels = members.map((s) => cleanSeatLabel(seats, s, me));
        return {
          id,
          title: idx === 0 ? 'We' : labels.join(' · '),
          subtitle: idx === 0 ? labels.join(' · ') : '',
          isSelf: idx === 0,
          isWinner: Boolean(st.winner && members.includes(st.winner)),
        };
      });
    } else if (isFixedTeams) {
      const teamA = seatList.filter((_, i) => i % 2 === 0);
      const teamB = seatList.filter((_, i) => i % 2 === 1);
      const selfInA = teamA.includes(me);
      const we = selfInA ? teamA : teamB;
      const they = selfInA ? teamB : teamA;
      columns = [
        { id: 'we', title: 'We', subtitle: we.map((s) => cleanSeatLabel(seats, s, me)).join(' · '), isSelf: true, isWinner: Boolean(st.winner && we.includes(st.winner)) },
        { id: 'they', title: 'They', subtitle: they.map((s) => cleanSeatLabel(seats, s, me)).join(' · '), isSelf: false, isWinner: Boolean(st.winner && they.includes(st.winner)) },
      ];
      teamMembers = { we, they };
    } else {
      columns = seatList.map((sid) => ({
        id: sid,
        title: cleanSeatLabel(seats, sid, me),
        isSelf: sid === me,
        isWinner: st.winner === sid,
      }));
      for (const sid of seatList) teamMembers[sid] = [sid];
    }

    const lastIdx = history.length - 1;
    const rows = (summary ? history.slice(-1) : history).map((ledger, idx) => {
      const isLatest = summary || idx === lastIdx;
      const cells = {};
      for (const col of columns) {
        const rep = teamMembers[col.id]?.[0];
        if (!rep) continue;
        const delta = ledger.score_deltas?.[rep];
        cells[col.id] = {
          cumulative: ledger.cumulative_scores?.[rep] ?? scores[rep] ?? 0,
          note: summary && delta != null ? signedPoints(delta) : null,
          isCrossedOff: !isLatest,
          isWinnerScore: isLatest && col.isWinner,
        };
      }
      return { cells };
    });

    if (!rows.length) {
      const cells = Object.fromEntries(columns.map(({id}) => [id, {cumulative:scores[teamMembers[id][0]] ?? 0}]));
      rows.push({cells});
    }
    if (summary && history.length) {
      const ledger = history.at(-1);
      const cells = {};
      for (const {id} of columns) {
        const rep = teamMembers[id][0];
        const cum = ledger.cumulative_scores?.[rep] ?? scores[rep] ?? 0;
        const delta = ledger.score_deltas?.[rep] ?? 0;
        cells[id] = {cumulative: cum - delta, isCrossedOff:true};
      }
      rows.unshift({cells});
    }
    const sheet = renderPaperScorePad({ columns, rows });
    sheet.classList.add('pitch-score-sheet');
    if (summary) {
      sheet.querySelectorAll('tbody tr:last-child td').forEach((cell, i) => {
        const { id } = columns[i];
        if ((history.at(-1)?.score_deltas?.[teamMembers[id][0]] ?? 0) < 0) cell.classList.add('pitch-minus');
      });
    }
    return sheet;
  };
  const openScore = () => openPaperPadOverlay(buildPitchPad(), ctx.previousGames);
  ctx.setScoreSheet?.(openScore);

  const buildPitchFeltSummary = (ledger, { sides, wonPileCtrl }) => {
    if (!ledger) return null;
    const wrap = document.createElement('div');
    wrap.className = 'pitch-felt-summary pc-scoring-mat'
      + (pointsMode === 'three' ? ' pitch-score-classic' : '')
      + (sides.length >= 3 ? ' has-three-sides' : '');

    const name = id => cleanSeatLabel(seats, id, me);

    // Top Dual-Convergence Row: Parlor Medallion Verdict Slot + Physical Won Tricks Stack
    const convergeRow = element('div', 'pc-score-converge-row');
    const medSlot = element('div', 'pc-medallion-slot');
    medSlot.dataset.slot = 'scoring';
    medSlot.setAttribute('aria-hidden', 'true');
    convergeRow.append(medSlot);
    if (wonPileCtrl?.wrap) convergeRow.append(wonPileCtrl.wrap);
    wrap.append(convergeRow);

    const family = st.seats.length === 5 && pointsMode === 'thirteen';
    if (family && st.laid_hands?.length) {
      const down = element('div', 'pc-hands-down');
      const out = st.out_hands?.at(-1);
      for (const pile of [out, ...st.laid_hands]) {
        if (!pile?.cards?.length) continue;
        const fan = element('div', 'pc-open-fan');
        if (pile === out) fan.classList.add('pc-away');
        const papers = element('div','pc-spread');
        for (const card of pile.cards) {
          const paper = pitchFace(card, firstJokerHigh);
          paper.dataset.exposed = card.id;
          papers.append(paper);
        }
        papers.setAttribute('role', 'img');
        papers.setAttribute('aria-label', pile.cards.map(c => cardParts(c).label + ' ' + (cardParts(c).suitKey || 'joker')).join(', '));
        const cap = element('small');
        cap.append(playerNameSpan(name(pile.seat)));
        if (pile === out) cap.append(' · Out');
        fan.append(papers, cap);
        down.append(fan);
      }
      if (down.children.length) wrap.append(down);
    }

    const sidesRow = element('div', 'pc-score-sides');
    sides.forEach((side, sideIdx) => {
      if (sideIdx > 0) {
        const div = element('div', 'pc-score-divider');
        div.setAttribute('aria-hidden', 'true');
        sidesRow.append(div);
      }
      const group = element('section', 'pitch-felt-group');
      const line = element('div','pitch-felt-line');
      const membersEl = element('span');
      const sideLabels = side.members.map(name);
      sideLabels.forEach((lbl, idx) => {
        if (idx > 0) membersEl.append(idx === sideLabels.length - 1 ? ' & ' : ', ');
        membersEl.append(playerNameSpan(lbl));
      });
      line.append(membersEl, element('b','',countPoints(side.points)));
      group.append(line);
      const marks = element('div','pitch-felt-marks');
      let total = 0;
      const isSetBiddingSide = sideIdx === 0 && !ledger.bid_made;
      for (const credits of side.marks) {
        const a = credits[0];
        const card = a.card && cardParts(a.card);
        const mark = element('span','pitch-point-chip');
        const faceEl = element('span','pitch-mark-face');
        if (card) {
          mark.dataset.card = a.card.id;
          mark.dataset.category = a.category;
          faceEl.append(pitchFace(a.card, firstJokerHigh));
        } else {
          faceEl.append(element('span', '', a.label || 'Game'));
          mark.classList.add('pitch-game-point');
        }
        mark.append(faceEl);
        if (credits.length > 1) mark.classList.add('pitch-combined');
        const pts = credits.reduce((n, credit) => n + credit.points, 0);
        const values = element('span', 'pitch-mark-value');
        for (const credit of credits) {
          const prefix = pointsMode === 'three' && card
            ? credit.label + ' '
            : (isSetBiddingSide ? '' : '+');
          values.append(element('span', '', prefix + credit.points));
        }
        total += pts;
        mark.dataset.points = String(pts);
        mark.dataset.running = String(total);
        mark.setAttribute('aria-label', (a.label || 'Point') + ', ' + countPoints(total) + ' so far');
        mark.append(values);
        marks.append(mark);
      }
      if (side.awards.length) group.append(marks);
      const notes = [];
      const low = side.awards.find(a => a.category === 'low');
      if (low) notes.push(name(low.won_by) + (rules.low_to_captor ? ' took Low' : ' kept Low'));
      if (side.pips != null) notes.push(side.pips + (side.pips === 1 ? ' pip' : ' pips'));
      if (notes.length) group.append(element('div','pitch-felt-note',notes.join(' · ')));
      sidesRow.append(group);
    });
    wrap.append(sidesRow);

    const dead = ledger.awards.filter(a => !a.won_by);
    if (dead.length) wrap.append(element('div','pitch-felt-note',
      'Unclaimed · ' + dead.map(a => a.label + ' (' + a.points + ')').join(', ')));
    tricks.linkAwards(wrap);
    return wrap;
  };

  const centerEl = document.createElement('div');
  centerEl.style.width = '100%';
  centerEl.style.display = 'flex';
  centerEl.style.flexDirection = 'column';
  centerEl.style.alignItems = 'center';
  let extra = null;
  let onScoringVisible = null;

  if (view.phase === 'cut') {
    const well = document.createElement('div');
    well.className = 'fch-panel bid-well';
    well.style.textAlign = 'center';
    if (myTurn) {
      well.innerHTML = '<h3 style="margin-bottom:10px">Cut the Deck</h3>';
      const row = document.createElement('div');
      row.className = 'fch-row';
      row.style.justifyContent = 'center';
      for (const [label, cls, payload] of [
        ['Cut Deck', 'btn primary', { action: 'cut', top_half_toward_dealer: true }],
        ['Tap (No Cut)', 'btn subtle', { action: 'decline' }],
      ]) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = cls;
        b.textContent = label;
        b.onclick = () => {
          if (well.getAttribute('aria-busy') === 'true') return;
          lockActionButtons(well);
          sendAction(payload);
        };
        row.append(b);
      }
      well.append(row);
      centerEl.append(well);
    } else {
      showTableToast(root, `${seatName(seats, st.cutter || activeSeats[0])} to cut`, {
        key: `pitch:cut:${st.hand_number || 1}:${st.cutter || activeSeats[0]}`,
        duration: 3600,
      });
    }
  } else if (view.phase === 'auction') {
    const bidSlot = element('div', 'pc-medallion-slot');
    bidSlot.dataset.slot = 'bidding';
    bidSlot.setAttribute('aria-hidden', 'true');
    centerEl.append(bidSlot);

    const bidAction = getAllowedAction(view, 'bid');
    const passAction = getAllowedAction(view, 'pass');
    const moonAction = getAllowedAction(view, 'moon');
    if (myTurn && (bidAction || passAction)) {
      const well = document.createElement('div');
      well.className = 'pc-offers';
      const submitOffer = (payload) => {
        if (well.getAttribute('aria-busy') === 'true' || !well.isConnected) return;
        lockActionButtons(well);
        sendAction(payload);
      };
      const grid = document.createElement('div');
      grid.className = 'bid-grid';
      const legalMin = bidAction?.min_amount ?? 99;
      const legalMax = bidAction?.max_amount ?? -1;
      for (let amt = legalMin; amt <= legalMax; amt++) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'btn bid-btn';
        b.textContent = String(amt);
        b.setAttribute('aria-label','Bid ' + amt);
        b.onclick = () => submitOffer({ action: 'bid', amount: amt });
        grid.append(b);
      }
      well.append(grid);

      if (passAction || moonAction) {
        const bottomRow = document.createElement('div');
        bottomRow.className = 'bid-bottom-actions';
        if (passAction) {
          const pBtn = document.createElement('button');
          pBtn.type = 'button';
          pBtn.className = 'btn bid-pass-btn';
          pBtn.textContent = 'Pass';
          pBtn.onclick = () => submitOffer({ action: 'pass' });
          bottomRow.append(pBtn);
        }
        if (moonAction) {
          const mBtn = document.createElement('button');
          mBtn.type = 'button';
          mBtn.className = 'btn bid-moon-btn';
          mBtn.textContent = 'Shoot the Moon';
          mBtn.onclick = () => submitOffer({ action: 'moon' });
          bottomRow.append(mBtn);
        }
        well.append(bottomRow);
      }
      centerEl.append(well);
    }
  } else if (isChooseTrumpPhase) {
    const chooseAction = getAllowedAction(view, 'choose_trump');
    const slot = element('div', 'pc-medallion-slot');
    slot.dataset.slot = (myTurn && chooseAction) ? 'choosing-me' : 'choosing-wait';
    slot.setAttribute('aria-hidden', 'true');
    centerEl.append(slot);
    if (myTurn && chooseAction) {
      const options = pState.partnerStepActive && pState.chosenSuit
        ? partnerCardOptions(pState.chosenSuit, handRaw, pointsMode, firstJokerHigh, allowCallJoker).filter(opt => !opt.held)
        : [];
      centerEl.append(buildTrumpChoice(root, view, ctx, chooseAction.call_partner, options, pState, reorderHandInPlace));
    }
  } else if (view.phase === 'kitty') {
    const kit = document.createElement('div');
    kit.className = 'pc-kitty';
    const current = st.kitty || {};
    const count = current.remaining ?? st.stock_count ?? 0;
    const label = document.createElement('span');
    label.className = 'pc-kitty-count';
    // The handoff describes this decision only. The next voluntary look,
    // even a miss with no new log entry, belongs to the new holder.
    const log = st.exchange_log || [];
    const last = log.at(-1);
    const end = log.length - (last?.kind === 'kitty_auto_fill' ? 2 : 1);
    const pass = log[end];
    if (pass?.kind === 'kitty_pass' && last.kitty_remaining === count) {
      const { from, to } = pass;
      const who = from === me ? 'You' : seatName(seats, from);
      const prior = log.slice(0, end);
      const returned = to === me && prior.some(e => e.kind === 'kitty_pass' && e.from === me);
      const kept = myTurn
        ? prior.slice(prior.findLastIndex(e => e.kind === 'kitty_pass') + 1)
          .reduce((n, e) => n + (e.drew_trumps || Number(e.found_trump === true)), 0)
        : 0;
      const keptNote = kept && kept <= 6 ? ` kept ${kept} and` : '';
      const passMsg = `${who}${keptNote}${returned ? ' passed back' : ' passed to ' + (to === me ? 'you' : seatName(seats, to))}`;
      showTableToast(root, passMsg, {
        key: `pitch:kpass:${st.hand_number || 1}:${log.length}:${from}:${to}`,
        detail: `${count} left in kitty`,
        duration: 3800,
      });
    }
    const number = document.createElement('span');
    number.className = 'pc-remaining';
    number.textContent = count;
    const stock = document.createElement('span');
    stock.append(number, ' left in the kitty');
    label.append(stock);
    kit.append(label);
    if (myTurn) {
      const actions = document.createElement('div');
      actions.className = 'pc-kitty-actions';
      function option(label, action, prominent = false) {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = 'btn' + (prominent ? ' primary' : '');
        button.textContent = label;
        button.onclick = () => {
          if (actions.getAttribute('aria-busy') === 'true' || !actions.isConnected) return;
          lockActionButtons(actions);
          sendAction(action);
        };
        actions.append(button);
      }
      const pass = getAllowedAction(view,'kitty_pass');
      for (const target of pass?.targets?.length ? pass.targets : pass?.to ? [{seat:pass.to}] : [])
        option('Pass to ' + seatName(seats,target.seat), {action:'kitty_pass',to:target.seat});
      if (getAllowedAction(view,'kitty_draw')) option('Look at next card', {action:'kitty_draw'}, true);
      if (getAllowedAction(view,'kitty_done')) option('Done', {action:'kitty_done'},true);
      kit.append(actions);
    }
    centerEl.append(kit);
  } else if (view.phase === 'exchange') {
    const discAction = getAllowedAction(view, 'discard');
    if (myTurn && discAction) {
      const minD = discAction.min_cards ?? 0;
      const maxD = discAction.max_cards ?? handRaw.length;
      const keepTarget = discAction.keep_cards ?? rules.keep_cards ?? 6;
      const remaining = handRaw.length - pState.selectedDiscardIds.size;
      const stockAvail = discAction.stock_available ?? st.stock_count ?? 0;
      const drawCount = Math.min(stockAvail, Math.max(0, (rules.keep_cards ?? 6) - remaining));
      const effectiveTrumpOnly = (rules.trump_only ?? true) && pointsMode !== 'three';
      const kittyAloneNote = st.going_alone
        && auc.high_bidder === me
        && st.called_partner_label
        && String(st.called_partner_label).toLowerCase() !== 'going alone'
        ? `${withTextPresentation(st.called_partner_label)} was in the kitty`
        : '';
      if (kittyAloneNote) {
        showTableToast(root, kittyAloneNote, {
          key: `pitch:alone:${st.hand_number || 1}`,
          detail: 'Playing alone',
          tone: 'warning',
          duration: 4500,
        });
      }

      const well = document.createElement('div');
      well.className = 'fch-panel bid-well';
      well.innerHTML = `
        <div class="bid-well-head">
          <h3>Keep ${remaining} · Discard ${pState.selectedDiscardIds.size}</h3>
          ${drawCount > 0 ? `<span class="muted">Draw ${drawCount} from kitty</span>` : ''}
        </div>
      `;
      const actions = document.createElement('div');
      actions.className = 'fch-row';

      const commit = document.createElement('button');
      commit.type = 'button';
      commit.className = 'btn primary';
      commit.style.flex = '1';
      commit.disabled = pState.selectedDiscardIds.size < minD || pState.selectedDiscardIds.size > maxD;
      commit.textContent = pState.selectedDiscardIds.size === 0
        ? `Keep All ${handRaw.length}`
        : (drawCount > 0
          ? `Discard ${pState.selectedDiscardIds.size} & Draw ${drawCount}`
          : (remaining === 0
            ? 'Discard All (No Trump)'
            : (effectiveTrumpOnly && remaining < (rules.keep_cards ?? 6)
              ? `Confirm ${remaining} ${remaining === 1 ? 'Trump' : 'Trumps'}`
              : `Confirm ${keepTarget}-Card Hand`)));
      commit.onclick = () => {
        if (well.getAttribute('aria-busy') === 'true' || !well.isConnected) return;
        if (extra) extra.inert = true;
        lockActionButtons(well, {
          timeout: 1500,
          onUnlock: () => { if (extra?.isConnected) extra.inert = false; },
        });
        sendAction({ action: 'discard', card_ids: [...pState.selectedDiscardIds] });
      };

      actions.append(commit);

      const defaultSet = new Set();
      prestageOffSuitDiscards(defaultSet, handRaw, st.trump, pointsMode, discAction);
      const differs = defaultSet.size !== pState.selectedDiscardIds.size
        || [...defaultSet].some((id) => !pState.selectedDiscardIds.has(id));
      if (differs && ctx.setTableMenuContent) {
        const dropOff = document.createElement('button');
        dropOff.type = 'button';
        dropOff.className = 'btn subtle menu-row-btn';
        dropOff.dataset.menuIcon = 'hand';
        dropOff.dataset.menuDetail = 'Restore default off-suit discards';
        dropOff.textContent = 'Reset off-suit discards';
        dropOff.onclick = () => {
          prestageOffSuitDiscards(pState.selectedDiscardIds, handRaw, st.trump, pointsMode, discAction);
          ctx.closeTableMenu?.();
          rerender();
        };
        ctx.setTableMenuContent('This Hand', [dropOff]);
      }

      well.append(actions);
      centerEl.append(well);
    } else {
      showTableToast(root, 'Waiting for other players to discard', {
        key: `pitch:discwait:${st.hand_number || 1}`,
        duration: 3400,
      });
    }
  } else if (scoring) {
    const ledger = st.last_ledger;
    const summaryStack = document.createElement('div');
    summaryStack.className = 'paper-summary-stack';
    if (st.winner) {
      const winningSeats = teamForSeat(st.winner);
      summaryStack.append(element('h2', 'pc-victory pc-victory-pill', joinNames(winningSeats) + ' won the game'));
    }

    const canNextHand = Boolean(!view.finished && getAllowedAction(view, 'next_hand'));
    const nextHandNum = (st.hand_number || 1) + 1;
    const dealerIdx = seatList.indexOf(st.dealer);
    const nextDealerId = seatList.length
      ? seatList[(dealerIdx >= 0 ? dealerIdx + 1 : 0) % seatList.length]
      : me;
    const nextDealerName = cleanSeatLabel(seats, nextDealerId, me);
    const nextLabel = nextDealerId === me
      ? `You deal Hand ${nextHandNum}`
      : `${nextDealerName} deals Hand ${nextHandNum}`;
    const onlineSet = new Set(ctx.onlineSeatIds || []);
    const shouldLeadAdvance = !ctx.video || nextDealerId === me || !onlineSet.has(nextDealerId);
    const interactivePile = canNextHand && !ctx.nextHandLabel;

    const wonPileCtrl = createWonTricksPile({
      interactive: interactivePile,
      caption: 'Won tricks',
      ariaLabel: interactivePile ? `${nextLabel}. Tap to shuffle and deal now.` : 'Won tricks',
      showProgress: interactivePile,
      extraClass: interactivePile ? 'pitch-next-hand-btn' : '',
    });

    const sides = ledger ? pitchScoreSides(st) : [];
    const feltSummary = buildPitchFeltSummary(ledger, { sides, wonPileCtrl });
    if (feltSummary) summaryStack.append(feltSummary);

    if (canNextHand && ctx.nextHandLabel) {
      const next = document.createElement('button');
      next.type = 'button';
      next.className = 'btn primary pitch-next-hand-btn';
      next.textContent = ctx.nextHandLabel;
      next.onclick = () => {
        if (next.disabled || next.dataset.pending === 'true' || !next.isConnected) return;
        lockActionButtons(next);
        sendAction({ action: 'next_hand' });
      };
      summaryStack.append(next);
    } else if (view.finished && ctx.playAgain && (!ctx.video || ctx.isAdmin)) {
      const label = ctx.video ? 'Next game' : 'Play again';
      summaryStack.append(createDealMedallionButton({
        word: 'Deal',
        sub: label,
        ariaLabel: label,
        className: 'deal-again',
        reducedMotion: Boolean(prefs?.reduced_motion),
        onClick: ctx.playAgain,
      }));
    }

    onScoringVisible = ({ countStartDelayMs, fresh, handsDown }) => {
      if (!feltSummary?.isConnected) return;
      const surface = feltSummary.closest('.pitch-surface');
      if (!surface || surface.classList.contains('pc-holding') || !surface._medallion) return;
      runScoringSequence(root, surface, {
        view,
        ctx,
        me,
        medallion: surface._medallion,
        summaryStack,
        scoringMat: feltSummary,
        wonPileCtrl,
        sides,
        countStartDelayMs,
        fresh,
        handsDown,
        canNextHand: interactivePile,
        nextHandNum,
        nextLabel,
        shouldLeadAdvance,
        onAdvance: () => sendAction({ action: 'next_hand' }),
      });
    };

    centerEl.append(summaryStack);
  }

  const playableSet = new Set(view.phase === 'play' && myTurn
    ? getAllowedAction(view, 'play_card')?.playable_card_ids ?? getAllowedAction(view, 'show_off_card')?.card_ids : []);

  if (view.phase === 'auction') {
    const bar = document.createElement('div');
    bar.className = 'pitch-preview-bar above-fan';
    bar.innerHTML = '<small>Sort as</small>';
    const row = document.createElement('div');
    row.className = 'pitch-preview-suits';
    for (const s of ['spades', 'hearts', 'clubs', 'diamonds']) {
      const b = document.createElement('button');
      b.type = 'button';
      b.dataset.suit = s;
      b.className = 'pitch-suit-dot ' + s + ((s === 'hearts' || s === 'diamonds') ? ' red' : '') + (pState.previewTrumpSuit === s ? ' active' : '');
      b.setAttribute('aria-pressed', String(pState.previewTrumpSuit === s));
      b.textContent = SUIT_TEXT_SYMBOLS[s] || SUIT_SYMBOLS[s];
      b.title = `Preview ${SUIT_NAMES[s]} as trump`;
      b.onclick = () => {
        pState.previewTrumpSuit = pState.previewTrumpSuit === s ? null : s;
        for (const dot of row.querySelectorAll('.pitch-suit-dot')) {
          const active = dot.dataset.suit === pState.previewTrumpSuit;
          dot.classList.toggle('active', active);
          dot.setAttribute('aria-pressed', String(active));
        }
        if (!reorderHandInPlace(pState.previewTrumpSuit)) rerender();
      };
      row.append(b);
    }
    bar.append(row);
    extra = bar;
  }

  const discAction = getAllowedAction(view, 'discard');
  if (view.phase === 'exchange' && myTurn && discAction) {
    const discardableSet = new Set(discAction.discardable_card_ids || handRaw.map((c) => c.id));
    const mandatoryDiscardSet = new Set(discAction.mandatory_discard_card_ids || []);
    const mandatorySet = new Set(handRaw.map((c) => c.id).filter((id) => !discardableSet.has(id)));
    const maxD = discAction.max_cards ?? discardableSet.size;
    const part = pitchExchangePartition(handRaw, { trumpSuit: st.trump, pointsMode, firstJokerHigh });
    const choices = new Set([...discardableSet].filter(id => !mandatoryDiscardSet.has(id) &&
      (pState.selectedDiscardIds.has(id) || pState.selectedDiscardIds.size < maxD)));
    const fan = {
      prefs, equalJokers: firstJokerHigh, trumpSuitForAccent: st.trump,
      playableIds: choices, markedDiscardIds: pState.selectedDiscardIds, mandatoryKeeperIds: mandatorySet,
      compactTier: true, allowPreselect: false,
      onCardClick(card) {
        if (extra?.inert || !extra?.isConnected) return;
        if (!pState.selectedDiscardIds.delete(card.id)) pState.selectedDiscardIds.add(card.id);
        rerender();
      },
    };

    const twoTier = document.createElement('div');
    twoTier.className = 'pitch-two-tier';
    if (part.trumpKeepers.length) {
      const lbl = document.createElement('span');
      lbl.className = 'pitch-tier-label';
      lbl.textContent = `Trump (${part.trumpKeepers.length})`;
      twoTier.append(lbl);
      twoTier.append(renderHeldFan(part.trumpKeepers, fan));
    }
    if (part.offSuitPool.length) twoTier.append(renderHeldFan(part.offSuitPool, fan));
    extra = twoTier;
  }

  const unmount = mountPitch(root, view, ctx, {
    center: centerEl, ordered: orderedHand, legal: playableSet, trump: activeSortTrump,
    bids: lastBidBySeat, partnerStep: pState.partnerStepActive, chosenSuit: pState.chosenSuit,
    extra, openScore, holding: tricks.holding,
  });
  // Live WebSocket sends finish before the server accepts or rejects the move.
  const feedback = isChooseTrumpPhase && myTurn && document.getElementById('table-feedback');
  const rejected = feedback && new MutationObserver(() => {
    if (feedback.textContent && pendingChoices.delete(root)) ctx.rerender();
  });
  if (feedback) rejected.observe(feedback, {childList: true});
  mountedTables.set(root, () => {
    if (rejected) rejected.disconnect();
    cleanupBetweenHands(root);
    cleanupMedallion(root);
    unmount();
  });
  tricks.mount(centerEl, onScoringVisible);
}

// A closing play moves straight from the player's hand into completed_tricks.
// Keep the public result on the felt independently of the host's next turn.
const pitchTables = new WeakMap();

const trickKey = t => t && [t.number, ...t.plays.map(p => p.card.id)].join('/');
const playKey = p => p && p.card.id;

function trickButton(label, action, cls = '') {
  const b = element('button', 'pt-btn ' + cls, label);
  b.type = 'button';
  b.onclick = action;
  return b;
}

// Capture the physical paper, including any distance already covered by a swipe.
// The clipped button and a full card have different centers on a short table.
function position(node) {
  const b = node?.getBoundingClientRect();
  return b?.width ? { x:b.left + b.width/2, y:b.top + b.height/2, width:b.width } : null;
}

const handDetails = ['.pc-home .pc-backs', '.pc-home .pc-name'];

function releasePositions(root, play, place) {
  const papers = new Map();
  const details = new Map();
  const homeBacks = [];
  if (!place) {
    const lower = [...root.querySelectorAll('.pc-held:not(.pc-upper)')].map(el => el.getBoundingClientRect());
    for (const tile of root.querySelectorAll('.pc-held')) {
      const from = position(tile.querySelector('.pc-paper'));
      if (from && tile.matches('.pc-upper:not(.pulling)')) {
        const edge = lower.filter(b => Math.abs(b.left + b.width/2 - from.x) < from.width);
        from.covered = Math.max(0, from.y + from.width*.7 - Math.min(...edge.map(b => b.top)));
      }
      papers.set(Number(tile.dataset.card), from);
    }
    for (const selector of handDetails) details.set(selector, position(root.querySelector(selector)));
    for (const backEl of root.querySelectorAll('.pc-home .pc-backs .back')) {
      homeBacks.push(position(backEl));
    }
  } else {
    const backs = root.querySelector('.pc-chair[data-place="' + place + '"] .pc-backs');
    const sourceEl = (backs && backs.clientWidth > 0)
      ? backs
      : root.querySelector('.pc-chair[data-place="' + place + '"] .fch-seat-video-frame');
    const from = position(sourceEl);
    if (from) {
      from.width = backs?.classList.contains('pc-dock-fan')
        ? (parseFloat(backs.style.getPropertyValue('--dock-card-w')) || 21)
        : (sourceEl === backs ? backs.clientHeight / 1.55 : 24);
      for (const card of [play.card, ...play.burned_cards || []]) papers.set(card.id, from);
    }
  }
  return { papers, details, homeBacks, start:document.timeline.currentTime };
}

// A view can be replaced by another seat's play or an ordinary refresh while a
// card is moving. Keep the original journey on the document's animation clock.
function landPlay(spot, flight, table, hand) {
  const elapsed = document.timeline.currentTime - flight.start;
  const under = [...spot.querySelectorAll('.pc-under')];
  const gap = under.length ? Math.min(150, 490 / under.length) : 0;
  const travel = under.length ? 760 : 620;
  const end = travel + gap * under.length;
  if (elapsed >= end) return [];
  const animations = [];
  function run(node, frames, at, duration) {
    if (elapsed >= at + duration) return;
    animations.push(node.animate(frames, {
      delay:at - elapsed, duration, fill:'backwards', easing:MEDALLION_EASE.cardPlay,
    }));
  }
  const angle = parseFloat(getComputedStyle(spot).rotate) || 0;
  function bring(node, id, delay) {
    const from = flight.papers.get(Number(id));
    const to = position(node);
    if (!from || !to) return;
    // Cancel the spot's tilt before translating in screen coordinates.
    const scale = from.width / parseFloat(getComputedStyle(node).width);
    const transform = `rotate(${-angle}deg) translate(${from.x-to.x}px,${from.y-to.y}px) scale(${scale})`;
    run(node, [{transform}, {transform:'none'}], delay, travel);
    if (from.covered > 0) {
      const clipPath = `inset(0 0 ${from.covered / scale}px)`;
      run(node, [{clipPath}, {clipPath:'inset(0)'}], delay, travel*.22);
    }
  }
  bring(spot.firstElementChild, spot.dataset.card, 0);
  under.forEach((node,i) => bring(node, node.dataset.card, gap*(i+1)));
  run(spot.querySelector('.pc-player'), [{opacity:0},{opacity:1}], end-120, 120);

  // Slide across into the open columns before lowering an upper row. A
  // delayed first keyframe holds every survivor still until the burns lift.
  const close = under.length ? 500 : 110;
  function slide(node, from, target = node) {
    const to = position(target);
    if (!from || !to) return;
    const x = from.x - to.x, y = from.y - to.y;
    if (Math.hypot(x,y) < .5) return;
    const frames = [{transform:`translate(${x}px,${y}px)`}];
    if (y < -40) frames.push({transform:`translate(${x*.18}px,${y*.78}px)`,offset:.48});
    run(node, [...frames, {transform:'none'}], close, end-close);
  }
  if (flight.details.size) {
    for (const tile of hand?.querySelectorAll('.pc-held') || [])
      slide(tile, flight.papers.get(Number(tile.dataset.card)), tile.querySelector('.pc-paper'));
    for (const [selector,from] of flight.details) slide(table.querySelector(selector), from);
    if (flight.homeBacks?.length) {
      const nextBacks = [...table.querySelectorAll('.pc-home .pc-backs .back')];
      nextBacks.forEach((backEl, i) => {
        const prevPos = flight.homeBacks[i];
        if (prevPos) slide(backEl, prevPos);
      });
    }
  }
  return animations;
}

function pitchTricks(root, view, ctx, pState) {
  const s = view.state;
  const me = view.seat || ctx.mySeatId;
  const handKey = JSON.stringify([me, s.seats, s.hand_number, s.dealer]);
  const inPlay = view.phase === 'play';
  const scoring = ['hand_summary', 'game_over'].includes(view.phase);
  const prior = pitchTables.get(root);
  if (prior) clearTimeout(prior.timer);
  const closeBookDialog = () => {
    if (pState.bookDialog) {
      const dlg = pState.bookDialog;
      pState.bookDialog = null;
      if (dlg.open) dlg.close();
      dlg.remove();
    }
  };
  if (!inPlay && !scoring) {
    pitchTables.delete(root);
    closeBookDialog();
    return { mount() {}, linkAwards() {}, holding: false };
  }
  const previous = prior?.handKey === handKey && !ctx.seek && !ctx.newGame ? prior : null;
  if (!previous) closeBookDialog();
  const history = s.completed_tricks ?? (s.last_trick ? [s.last_trick] : []);
  const current = s.current_trick || [];
  const last = history.at(-1);
  const key = trickKey(last);
  const now = performance.now();
  const motion = !prefersReducedMotion();
  // A card already led to the next trick always takes precedence.
  const handsDown = scoring && s.laid_hands?.length;
  const fresh = !handsDown && previous && last && last.number > previous.number && !current.length;
  const landMs = motion ? pitchPace.land : 0;
  const readMs = motion ? pitchPace.read : 900;
  const SWEEP_MS = 820;
  const sweepMs = motion ? SWEEP_MS : 0;
  const lingerMs = scoring ? (motion ? 1400 : 700) : 0;
  const collecting = landMs + readMs;
  const duration = collecting + sweepMs + lingerMs;
  let holdUntil = 0;
  if (fresh || (previous?.paused && !ctx.holdResult && !current.length)) holdUntil = now + duration;
  else if (last && !current.length && previous?.key === key) holdUntil = previous.holdUntil;
  const holding = !handsDown && last && !current.length && (ctx.holdResult || holdUntil > now || inPlay);
  const snapshot = {
    handKey, key, number: last?.number || 0, holdUntil, paused: ctx.holdResult,
    scoring, shown: s.showing_off?.card.id, out: s.out_hands?.length || 0,
    countAt: previous?.countAt ?? (previous && !previous.scoring && scoring && motion
      ? now + (handsDown ? 1350 : fresh ? duration + 2450 : 2450) : null),
    countStarted: Boolean(previous?.countStarted),
    freshScoring: Boolean(previous && !previous.scoring && scoring),
    review: previous?.review, current: current.map(playKey), flights: new Map(),
    sweep: previous?.key === key ? previous?.sweep : null,
    trickId: previous?.trickId ?? null,
    trickPlaces: previous?.trickPlaces ?? 0,
  };
  pitchTables.set(root, snapshot);
  const isSeated = (s.seats || []).includes(me);
  const name = seat => seat === me ? 'You' : seatName(ctx.seats, seat);
  const joinTeamNames = (ids) => {
    const list = ids.map(name);
    if (list.length <= 2) return list.join(' & ');
    return list.slice(0, -1).join(', ') + ' & ' + list.at(-1);
  };
  const { opponents } = seatsClockwiseFrom(ctx.seats, s.seats, me);
  const order = isSeated ? [me, ...opponents.map(o => o.id)] : opponents.map(o => o.id);
  const arriving = fresh ? last.plays.at(-1) : current.at(-1);
  const entering = previous && arriving && !previous.current.includes(playKey(arriving));
  if (motion && entering) {
    const place = isSeated ? order.indexOf(arriving.seat) : order.indexOf(arriving.seat) + 1;
    snapshot.flights.set(arriving.card.id, releasePositions(root, arriving, place));
  }
  // Capture the visible sources before this seat view replaces the old table.
  const exposed = new Map();
  if (motion && previous) {
    function reveal(seat, card, delay) {
      const place = isSeated ? order.indexOf(seat) : order.indexOf(seat) + 1;
      const rawFrom = previous.shown === card.id ? root.querySelector('.pc-off-ace .pc-paper')
        : place ? root.querySelector('.pc-chair[data-place="' + place + '"] .pc-backs')
        : root.querySelector('.pc-held[data-card="' + card.id + '"] .pc-paper');
      const from = (rawFrom && rawFrom.clientWidth === 0 && place)
        ? root.querySelector('.pc-chair[data-place="' + place + '"] .fch-seat-video-frame')
        : rawFrom;
      const origin = position(from);
      if (!origin) return;
      if (from.classList.contains('pc-dock-fan')) {
        origin.width = parseFloat(from.style.getPropertyValue('--dock-card-w')) || 22;
      } else if (from.classList.contains('pc-backs')) {
        origin.width = from.clientHeight / 1.55;
      } else if (from.classList.contains('fch-seat-video-frame')) {
        origin.width = 24;
      }
      exposed.set(card.id, {origin, delay});
    }
    if (s.showing_off && previous.shown !== snapshot.shown)
      reveal(s.showing_off.seat, s.showing_off.card, 0);
    if (snapshot.out > previous.out) {
      const out = s.out_hands.at(-1);
      for (const card of out.cards) reveal(out.seat, card, 0);
    }
    if (handsDown && !previous.scoring) {
      for (const pile of s.laid_hands) for (const card of pile.cards) reveal(pile.seat, card, 540);
    }
  }
  function lowerHands(table) {
    if (!exposed.size) return;
    // A paper moving inside the scrolling score sheet would resize and clip it.
    const frame = table.getBoundingClientRect();
    for (const paper of table.querySelectorAll('[data-exposed]')) {
      const flight = exposed.get(Number(paper.dataset.exposed));
      const target = position(paper);
      if (!flight || !target) continue;
      const {origin, delay} = flight;
      const style = getComputedStyle(paper);
      const width = parseFloat(style.width), height = parseFloat(style.height);
      const angle = (parseFloat(style.rotate) || 0) + (parseFloat(getComputedStyle(paper.parentElement).rotate) || 0);
      const moving = paper.cloneNode(true);
      moving.removeAttribute('data-exposed');
      moving.setAttribute('aria-hidden','true');
      moving.dataset.lowering = paper.dataset.exposed;
      Object.assign(moving.style, {
        position: 'absolute', pointerEvents: 'none', zIndex: '3', width: style.width, height: style.height,
        left: (target.x - width/2 - frame.left) + 'px', top: (target.y - height/2 - frame.top) + 'px',
        boxShadow: style.boxShadow,
      });
      table.append(moving);
      paper.style.opacity = '0';
      const transform = `translate(${origin.x-target.x}px,${origin.y-target.y}px) scale(${origin.width/width})`;
      const animation = moving.animate([{transform}, {transform:`rotate(${angle}deg)`}],
        {delay, duration:520, fill:'both', easing:'cubic-bezier(.32,.1,.22,1)'});
      const settle = () => {
        paper.style.opacity = '';
        moving.remove();
      };
      animation.finished.then(settle, settle);
    }
  }
  const ledger = scoring ? s.last_ledger : null;
  const awards = ledger?.awards || [];
  const describe = card => {
    const p = cardParts(card);
    const eqJ = s.rules?.first_joker_high ?? true;
    return p.isJoker
      ? (eqJ ? 'Joker' : (p.isHighJoker ? 'High joker' : 'Low joker'))
      : p.label + (SUIT_TEXT_SYMBOLS[p.suitKey] || p.suit);
  };

  function spot(play, i, winner, review) {
    const el = element('div', 'pt-spot');
    el.dataset.player = play.seat;
    el.dataset.card = play.card.id;
    const who = name(play.seat);
    const won = winner === play.seat;
    const eqJ = s.rules?.first_joker_high ?? true;
    const paper = ctx.trickFace?.(play.card) || pitchFace(play.card, eqJ);
    const flags = [i === 0 && 'led', won && 'won'].filter(Boolean);
    const under = play.burned_cards || [];
    if (under.length) flags.push('burned ' + under.map(describe).join(', '));
    el.setAttribute('role', 'img');
    el.setAttribute('aria-label', [who, describe(play.card), ...flags].join(', '));
    const tag = element('span', 'pt-owner fch-player-name', who);
    tag.title = who;
    applyPlayerNameSizing(tag, who);
    if (won) el.classList.add('pt-won');
    if (i === 0) el.classList.add('pt-led');
    el.append(paper);
    if (under.length) {
      el.style.setProperty('--tucked',under.length);
      under.forEach((card, j) => {
        const sheet = pitchFace(card, eqJ);
        sheet.classList.add('pc-under');
        sheet.dataset.card = card.id;
        sheet.style.setProperty('--depth',under.length - j);
        el.append(sheet);
      });
    }
    if (review) el.append(tag);
    if (!review) {
      const playerLabel = element('span', 'pc-player');
      playerLabel.append(element('span', 'pc-player-name', who));
      if (i === 0) playerLabel.append(element('span', 'pc-led-tag', ' led'));
      applyPlayerNameSizing(playerLabel, who);
      el.append(playerLabel);
    }
    if (review) {
      const earned = awards.filter(a => a.card?.id === play.card.id && a.won_by);
      for (const a of earned) {
        const note = `${a.label} · ${a.points}${a.won_by !== winner ? ' to ' + name(a.won_by) : ''}`;
        const credit = element('small', 'pt-credit');
        credit.textContent = (earned.length > 1 ? a.label + ' ' : '') + `+${a.points} ${a.points === 1 ? 'pt' : 'pts'}`;
        if (a.won_by !== winner) credit.append(' to ', playerNameSpan(name(a.won_by)));
        el.append(credit);
        el.setAttribute('aria-label', el.getAttribute('aria-label') + ', ' + note);
      }
    }
    return el;
  }

  const trickFor = card => card && history.find(t => t.plays.some(p => p.card.id === card.id));
  function openBook(number, selected, source = null) {
    const existing = pState.bookDialog && pState.bookDialog.isConnected && pState.bookDialog.open
      ? pState.bookDialog : null;
    const savedScroll = existing ? existing.scrollTop : 0;
    const book = existing || document.createElement('dialog');
    if (!existing) {
      book.className = 'pt-book';
      book.setAttribute('aria-label', 'Tricks this hand');
    }
    const close = trickButton('Done', () => book.close());
    const header = element('div', 'pt-book-head');
    const heading = element('h2', '', 'Hand ' + s.hand_number);
    header.append(heading, close);
    const pages = element('div', 'pt-pages');
    const detail = element('div', 'pt-detail');
    detail.setAttribute('aria-live', 'polite');
    const left = element('div', 'pt-overview');
    const tally = element('div', 'pt-tally');
    function read(t, cardId) {
      if (!t) return;
      snapshot.review = { number: t.number, cardId };
      for (const b of pages.children) b.setAttribute('aria-pressed', String(b.value === String(t.number)));
      for (const b of tally.querySelectorAll('button')) {
        b.setAttribute('aria-pressed', String(cardId != null && b.value === String(cardId)));
      }
      const line = element('div', 'pt-line');
      line.style.setProperty('--extras', countUnder(t.plays));
      line.style.setProperty('--seats',t.plays.length);
      t.plays.forEach((p, i) => {
        const el = spot(p, i, t.winner, true);
        if (p.card.id === cardId) el.classList.add('pt-picked');
        line.append(el);
      });
      const winner = `${name(t.winner)} won trick ${t.number}`;
      detail.replaceChildren(element('h3', '', winner), line);
      const next = history.find(n => n.number === t.number + 1)?.plays[0]?.seat
        ?? current[0]?.seat ?? (inPlay ? view.active_seats[0] : null);
      if (next && next !== t.winner) detail.append(element('p', 'pt-next', name(next) + (next === me ? ' lead next' : ' leads next')));
    }
    history.forEach(t => {
      const button = trickButton(String(t.number), () => read(t));
      button.value = t.number;
      button.setAttribute('aria-label', `Trick ${t.number}, won by ${name(t.winner)}`);
      pages.append(button);
    });
    left.append(pages, detail);
    const bodyNodes = [header, left];
    if (ledger) {
      const total = ledger.bidding_team_points;
      const points = total === 1 ? '1 point' : total + ' points';
      const delta = ledger.score_deltas?.[ledger.high_bidder];
      const bookSeats = s.seats || [];
      const fixedBook = !s.rules?.call_partner && (bookSeats.length === 4 || bookSeats.length === 6);
      const bookMod = bookSeats.length === 6 && s.rules?.six_player_teams === '2v2v2' ? 3 : 2;
      const bIdx = bookSeats.indexOf(ledger.high_bidder);
      const teamIds = fixedBook && bIdx >= 0
        ? bookSeats.filter((_, i) => i % bookMod === bIdx % bookMod)
        : [ledger.high_bidder, ledger.partner].filter(Boolean);
      const team = joinTeamNames(teamIds);
      const contract = ledger.bid_moon ? 'Moon' : 'Bid ' + ledger.bid_amount;
      const result = ledger.bid_made ? 'Made' : 'Set';
      const summary = element('div', 'pt-contract');
      summary.append(element('span', '', team + '  ·  ' + contract),
        element('b', '', `${points}  ·  ${result}${delta == null ? '' : '  ' + (delta >= 0 ? '+' : '−') + Math.abs(delta)}`));
      left.append(summary);
      const sides = pitchScoreSides(s);
      const tallyTitle = sides.length > 2
        ? sides.map(side => `${joinTeamNames(side.members)} ${side.points}`).join('  ·  ')
        : `Bidders ${total}  ·  Defenders ${ledger.defending_team_points}`;
      tally.append(element('b', '', tallyTitle));
      for (const a of awards) {
        const found = trickFor(a.card);
        const down = a.card && s.laid_hands?.find(p => p.cards.some(c => c.id === a.card.id));
        const text = a.card && !cardParts(a.card).isJoker ? `${a.label} ${describe(a.card)}` : a.label;
        const item = found ? trickButton('', () => {
          read(found, a.card.id);
          if (detail.getBoundingClientRect().top < book.getBoundingClientRect().top) {
            book.scrollTop = 0;
            focusIfKeyboard(pages.querySelector('[aria-pressed=true]'), { preventScroll: true });
          }
        }, 'pt-award') : element('div', 'pt-award');
        if (found) item.value = a.card.id;
        const winnerSpan = element('span');
        if (a.won_by) winnerSpan.append(playerNameSpan(name(a.won_by)));
        else winnerSpan.textContent = 'Unclaimed';
        item.append(element('span', '', text),
          winnerSpan,
          element('b', '', a.won_by ? '+' + a.points : '–'),
          element('span', '', found ? `Trick ${found.number} ›` : down ? name(down.seat) + ' · Hand' : ''));
        tally.append(item);
      }
      bodyNodes.push(tally);
    }
    book.replaceChildren(...bodyNodes);
    read(history.find(t => t.number === number) || last, selected);
    const returnFocusTo = source ?? book._source ?? null;
    book._source = returnFocusTo;
    const handleBookClose = () => {
      snapshot.review = null;
      if (pState.bookDialog === book) pState.bookDialog = null;
      book.remove();
      if (book._source?.isConnected) focusIfKeyboard(book._source, { preventScroll: true });
    };
    pState.bookDialog = book;
    if (existing) {
      book._fchOnModalClose = handleBookClose;
      book.scrollTop = savedScroll;
    } else {
      document.body.append(book);
      openModalDialog(book, {
        dismissible: true,
        initialFocus: close,
        onClose: handleBookClose,
      });
    }
  }

  function countUnder(plays) {
    return plays.reduce((n, p) => n + (p.burned_cards?.length || 0), 0);
  }

  function mount(center, onScoreVisible = null) {
    const content = Array.from(center.childNodes);
    if (last) {
      if (ctx.setTableMenuContent) {
        const menuTricksBtn = document.createElement('button');
        menuTricksBtn.type = 'button';
        menuTricksBtn.className = 'btn subtle menu-row-btn';
        menuTricksBtn.textContent = scoring ? 'Points and tricks' : 'Tricks this hand (' + history.length + ')';
        menuTricksBtn.onclick = () => {
          openBook(last.number, null, menuTricksBtn);
        };
        ctx.setTableMenuContent('This Hand', [menuTricksBtn]);
      }
      if (snapshot.review) openBook(snapshot.review.number, snapshot.review.cardId);
    }
    const stage = element('div', 'pt-stage');
    stage.setAttribute('aria-live', 'polite');
    const table = center.closest('.pitch-surface');
    const hand = table.querySelector('.pc-hand');
    function show(plays, won) {
      if (won && hand) hand.inert = true;
      const field = element('div', 'pc-trick');
      const number = won ? last.number : s.trick_number;
      const trickId = `${s.hand_number || 1}:${number}`;
      const pending = won ? [] : order.filter(seat =>
        s.hand_counts?.[seat] > 0 && !plays.some(p => p.seat === seat));
      const livePlaces = plays.length + pending.length;
      // Keep the trick's opening seat count stable while cards rest on the felt so an
      // opponent declaring Out mid-trick never teleports already-played cards sideways.
      const places = previous?.trickId === trickId && previous.trickPlaces
        ? Math.max(livePlaces, previous.trickPlaces)
        : livePlaces;
      snapshot.trickId = trickId;
      snapshot.trickPlaces = places;
      field.style.setProperty('--steps', Math.max(1, places - 1));
      if (won) {
        const wonByMe = isSeated && last.winner === me;
        const chairPlace = opponents.findIndex(o => o.id === last.winner) + 1;
        field.classList.toggle('pc-mine', wonByMe);
        const oppChairs = [...root.querySelectorAll('.pc-seats > .pc-chair:not(.pc-video-self)')];
        const position = oppChairs.findIndex(chair => Number(chair.dataset.place) === chairPlace);
        const denom = Math.max(1, oppChairs.length);
        field.style.setProperty('--toward', wonByMe ? 0 : position < 0
          ? (chairPlace - .5) / Math.max(1, opponents.length) - .5
          : (position + .5) / denom - .5);
      }
      field.setAttribute('aria-label', 'Trick ' + number);
      field.setAttribute('role', 'group');
      // Reserve space for all surplus cards from public hand counts, even
      // when the player who must burn is the last one to follow.
      const keep = s.rules?.keep_cards ?? 6;
      const extra = pending.reduce((n, seat) => n + Math.max(0, s.hand_counts[seat] - keep), countUnder(plays));
      field.classList.toggle('pc-tucked', extra > 0);
      field.style.setProperty('--extras', extra);
      let shift = -extra / 2;
      plays.forEach((p, i) => {
        const el = spot(p, i, null, false);
        shift += p.burned_cards?.length || 0;
        el.style.setProperty('--shift', shift);
        el.style.setProperty('--delta', i - (places - 1) / 2);
        el.classList.toggle('pc-end', i === places - 1);
        el.dataset.place = order.indexOf(p.seat);
        field.append(el);
      });
      stage.replaceChildren(field);
      center.replaceChildren(stage);
      if (entering) ctx.onCardLand?.();
      if (!motion) return;
      const moving = [];
      for (const spot of field.children) {
        const id = Number(spot.dataset.card);
        const flight = snapshot.flights.get(id) || previous?.flights.get(id);
        if (!flight) continue;
        const animations = landPlay(spot, flight, table, hand);
        if (animations.length) snapshot.flights.set(id, flight);
        moving.push(...animations);
      }
      if (moving.length) {
        table.classList.add('pc-landing');
        if (hand) hand.inert = true;
        Promise.allSettled(moving.map(a => a.finished)).then(() => {
          if (!table.isConnected) return;
          snapshot.flights.clear();
          table.classList.remove('pc-landing');
          if (hand && !won) hand.inert = false;
        });
      }
    }
    if (holding) {
      show(last.plays, true);
      const field = stage.querySelector('.pc-trick');
      const cards = [...field.children];
      const winner = cards.find(el => el.dataset.player === last.winner);
      const started = holdUntil - duration;
      function after(offset, next) {
        const remaining = started + offset - performance.now();
        if (remaining <= 0) next();
        else snapshot.timer = setTimeout(() => {
          if (stage.isConnected && pitchTables.get(root) === snapshot) next();
        }, remaining);
      }
      function reveal() {
        const tag = winner.querySelector('.pc-player');
        const winnerName = name(last.winner);
        winner.classList.add('pt-won');
        tag.replaceChildren(element('span', 'pc-player-name', winnerName));
        applyPlayerNameSizing(tag, winnerName);
        winner.setAttribute('aria-label', winner.getAttribute('aria-label') + ', won');
        const final = last.plays.at(-1);
        const toastTitle = final.seat === last.winner
          ? `${name(last.winner)} won with ${describe(final.card)}`
          : `${name(last.winner)} won the trick`;
        const toastDetail = final.seat === last.winner ? '' : `${name(final.seat)} played ${describe(final.card)}`;
        showTableToast(root, toastTitle, {
          key: `pitch:trick:${s.hand_number || 1}:${last.number}`,
          detail: toastDetail,
          duration: 3400,
        });
        if (!ctx.holdResult) after(collecting, gather);
      }
      function gather() {
        // A busy frame can delay a timer. Start from the spread that was on
        // screen, or resume the same sweep on refresh. Rejoins have no hold.
        const clock = document.timeline.currentTime;
        snapshot.sweep ??= clock;
        const elapsed = clock - snapshot.sweep;
        const sweep = motion && holdUntil && elapsed < SWEEP_MS;
        const spotNodes = sweep ? [...field.querySelectorAll('.pt-spot')] : [];
        const beforeSpots = spotNodes.map((node) => {
          const r = node.getBoundingClientRect();
          const w = node.offsetWidth || r.width;
          const rot = parseFloat(getComputedStyle(node).rotate) || 0;
          const unders = [...node.querySelectorAll('.pc-under')].map((u) => ({
            node: u,
            left: u.offsetLeft,
            top: u.offsetTop,
          }));
          return { node, cx: r.left + r.width / 2, cy: r.top + r.height / 2, w, rot, unders };
        });
        if (sweep) field.classList.add('pc-gathering');
        // Center the collected mini-stack on actual played cards even if a seat went Out mid-trick.
        const playedCount = cards.length;
        cards.forEach((el, i) => {
          el.style.setProperty('--delta', i - (playedCount - 1) / 2);
        });
        field.classList.add('pc-collected');
        // Compositor-driven FLIP with explicit endpoints avoids WebKit's layout/clamp() step jumps.
        const moving = [];
        for (const b of beforeSpots) {
          const r1 = b.node.getBoundingClientRect();
          const w1 = b.node.offsetWidth || r1.width || 1;
          const cx1 = r1.left + r1.width / 2;
          const cy1 = r1.top + r1.height / 2;
          const rot1 = parseFloat(getComputedStyle(b.node).rotate) || 0;
          const dx = b.cx - cx1;
          const dy = b.cy - cy1;
          const scale = b.w / w1;
          moving.push(b.node.animate(
            [
              {
                translate: `calc(-50% + ${dx}px) calc(-50% + ${dy}px)`,
                scale: String(scale),
                rotate: `${b.rot}deg`,
              },
              {
                translate: '-50% -50%',
                scale: '1',
                rotate: `${rot1}deg`,
              },
            ],
            { duration: SWEEP_MS, delay: -elapsed, easing: MEDALLION_EASE.sweep, fill: 'backwards' },
          ));
          const invScale = w1 / (b.w || 1);
          for (const u of b.unders) {
            const ux = u.left * invScale - u.node.offsetLeft;
            const uy = u.top * invScale - u.node.offsetTop;
            if (Math.hypot(ux, uy) > 0.5) {
              moving.push(u.node.animate(
                [
                  { translate: `${ux}px ${uy}px` },
                  { translate: '0px 0px' },
                ],
                { duration: SWEEP_MS, delay: -elapsed, easing: MEDALLION_EASE.sweep, fill: 'backwards' },
              ));
            }
          }
        }
        const winnerName = name(last.winner);
        const wonStrong = element('strong');
        wonStrong.append(element('span', 'pc-player-name', winnerName), ' won');
        const wonTag = winner.querySelector('.pc-player');
        wonTag.replaceChildren(wonStrong);
        applyPlayerNameSizing(wonTag, winnerName);
        const mountReview = () => {
          field.classList.remove('pc-gathering');
          captureWonPileRect(root, table);
          if (!stage.isConnected || !winner.isConnected || winner.querySelector('.pc-open-trick')) return;
          const review = document.createElement('button');
          review.className = 'pc-open-trick';
          review.type = 'button';
          review.setAttribute('aria-haspopup', 'dialog');
          review.setAttribute('aria-label', 'Review trick ' + last.number + ', won by ' + name(last.winner));
          review.onclick = () => openBook(last.number, null, review);
          winner.append(review);
        };
        if (moving.length) {
          const midMs = Math.max(0, SWEEP_MS * 0.55 - elapsed);
          const liftTimer = setTimeout(() => {
            if (field.isConnected) field.classList.remove('pc-gathering');
          }, midMs);
          Promise.allSettled(moving.map(a => a.finished)).then(() => {
            clearTimeout(liftTimer);
            if (!stage.isConnected || pitchTables.get(root) !== snapshot) return;
            mountReview();
            after(duration, resume);
          });
        } else {
          mountReview();
          after(duration, resume);
        }
      }
      function resume() {
        snapshot.holdUntil = 0;
        if (!inPlay) {
          // Capture docked medallion rect & swept trick rect right before scoring mat mounts!
          captureWonPileRect(root, table);
          if (table._medallion?.el?.isConnected) {
            const tr = table.getBoundingClientRect();
            if (tr.width > 0) {
              table._medallion.state.prevTableW = tr.width;
              table._medallion.state.prevTableH = tr.height;
            }
            const mr = table._medallion.el.getBoundingClientRect();
            if (mr.width > 0) {
              table._medallion.state.prevRect = { left: mr.left, top: mr.top, width: mr.width, height: mr.height };
              table._medallion.state.prevPose = 'playing';
            }
          }
        }
        table.classList.remove('pc-holding');
        if (hand) hand.inert = false;
        if (!inPlay) {
          center.replaceChildren(...content);
          table._relayout?.();
          const shouldStartCount = motion && snapshot.countAt != null && !snapshot.countStarted;
          const countStartDelayMs = shouldStartCount
            ? Math.max(0, snapshot.countAt - performance.now())
            : null;
          if (shouldStartCount) snapshot.countStarted = true;
          onScoreVisible?.({ countStartDelayMs, fresh: snapshot.freshScoring && shouldStartCount, handsDown: false });
        } else {
          table._relayout?.();
        }
      }
      if (ctx.holdResult) reveal();
      else after(landMs, reveal);
    } else if (inPlay) {
      show(current, false);
    } else {
      table._relayout?.();
      const shouldStartCount = motion && snapshot.countAt != null && !snapshot.countStarted;
      const countStartDelayMs = shouldStartCount
        ? Math.max(0, snapshot.countAt - performance.now())
        : null;
      if (shouldStartCount) snapshot.countStarted = true;
      onScoreVisible?.({ countStartDelayMs, fresh: snapshot.freshScoring && shouldStartCount, handsDown: Boolean(handsDown) });
    }
    lowerHands(table);
  }
  function linkAwards(slip) {
    for (const chip of slip.querySelectorAll('.pitch-point-chip[data-card]')) {
      const cardId = Number(chip.dataset.card);
      const award = awards.find(a => a.card?.id === cardId);
      const t = trickFor(award?.card);
      if (!t) {
        const held = s.laid_hands?.find(p => p.cards.some(c => c.id === cardId));
        if (held) {
          const label = describe(award.card) + ', ' + countPoints(award.points) + (held.seat === me ? ' in your hand' : ' in ' + name(held.seat) + '’s hand');
          chip.setAttribute('aria-label', label);
          chip.title = label;
        }
        continue;
      }
      const button = trickButton('', () => openBook(t.number, award.card.id, button));
      button.className = chip.className;
      Object.assign(button.dataset, chip.dataset);
      button.setAttribute('aria-haspopup', 'dialog');
      const credits = awards.filter(a => a.card?.id === award.card.id);
      const points = countPoints(credits.reduce((sum, a) => sum + a.points, 0));
      const label = describe(award.card);
      const labels = credits.map(a => a.label).join(' and ');
      const kind = labels.toLowerCase() === label.toLowerCase() ? '' : labels + ', ';
      button.setAttribute('aria-label', `${kind}${label}, ${points} to ${name(award.won_by)}, review trick ${t.number}`);
      button.append(...chip.childNodes);
      chip.replaceWith(button);
    }
  }
  return {mount, linkAwards, holding};
}
