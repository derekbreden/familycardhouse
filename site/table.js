(() => {
  'use strict';
  const table = document.getElementById('table');
  const local = table.hasAttribute('data-local');
  const rank = r => ({14:'A',13:'K',12:'Q'}[r] || String(r));
  const spoken = r => ({14:'Ace',13:'King',12:'Queen'}[r] || String(r)) + ' of hearts';
  const element = (tag, cls, text) => {
    const node = document.createElement(tag);
    node.className = cls;
    if (text !== undefined) node.textContent = text;
    return node;
  };

  const head = element('div','caption');
  const title = element('span','table-title');
  head.append(title, element('span','trump','♥ Hearts are trump'));
  const seats = element('div','seats');
  const call = element('h2','call');
  const prompt = element('p','prompt');
  const hand = element('div','hand');
  const status = element('div','status');
  status.setAttribute('role','status');
  status.setAttribute('aria-atomic','true');
  status.append(call,prompt);
  const hint = element('p','hint');
  const recap = element('div','recap');
  table.replaceChildren(head,seats,status,hand,recap,hint);
  let current, players, branch, refreshing, playing = false;
  const ticket = local && location.hash.slice(1);

  function card(r, playable = false) {
    const c = element(playable ? 'button' : 'div','card');
    c.setAttribute('aria-label', (playable ? 'Play ' : '') + spoken(r));
    if (!playable) c.setAttribute('role','img');
    const corner = element('span','corner',rank(r));
    corner.append(element('small','','♥'));
    c.append(corner,element('span','pip','♥'),corner.cloneNode(true));
    if (playable) c.onclick = () => move(r);
    return c;
  }

  function show(v, focus = false) {
    current = v;
    const me = v.seat;
    const mine = v.next === me;
    const end = v.next === null;
    const name = i => (i === me ? 'You' : players[i]);
    const past = v.winners.length;
    const plays = v.plays.slice(end ? 5 : past*5);
    title.textContent = local ? 'Playing as ' + players[me] : 'Pitch  ·  Two-trick preview';
    document.title = local ? players[me] + ' · Family Card House' : document.title;
    seats.replaceChildren();
    for (let i=1; i<5; ++i) {
      const player = (me+i)%5;
      const played = plays.find(p => p.seat === player);
      const place = element('div', 'place' + (v.next === player ? ' waiting' : ''));
      place.append(element('span','who',name(player)));
      place.append(played ? card(played.card) : element('div','slot',v.next===player?'…':''));
      seats.append(place);
    }
    const played = plays.find(p => p.seat === me);
    hand.replaceChildren();
    recap.replaceChildren();
    for (const [i,winner] of v.winners.entries()) {
      const cards = v.plays.slice(i*5,i*5+5);
      const line = element('div','summary');
      line.append(element('span','', 'Trick ' + (i+1)),element('span','ranks',cards.map(p=>rank(p.card)).join('  ')),element('b','',name(winner)+' won'));
      recap.append(line);
    }
    if (end) {
      const won = v.winners.every(i => i===0 || i===4);
      call.textContent = local ? 'That’s the hand.' : won ? 'You got both!' : 'One trick each.';
      prompt.textContent = local ? 'Grandpa called the ace. Sam had it.' :
        won ? 'You let Grandpa’s king stand. Your ace took the last trick.' :
        'Your ace beat your partner’s king. Frank’s queen took the last trick.';
      if (!local) {
        const reset = element('button','again',won ? 'Play again' : 'Try the other card');
        reset.onclick = () => { branch=exercise.start; show(branch.view,true); };
        hand.append(reset);
      }
      hint.textContent = local ? 'Start the host again for a fresh deal.' : 'A sample deal with four scripted players.';
    } else {
      if (local) {
        call.textContent = mine ? 'Your turn, '+players[me]+'.' : players[v.next]+' to play.';
        prompt.textContent = (me===0 ? 'You called' : 'Grandpa called')+' the ace of hearts. High card takes the trick.';
      } else {
        call.textContent = !past ? 'Grandpa called the ace. You’re his partner.' :
          v.winners[0]===0 ? 'Grandpa took the first trick.' : 'You took the first trick.';
        prompt.textContent = !past ? 'Can you win both tricks together? High heart wins.' :
          v.winners[0]===0 ? 'Frank’s queen is high. Your play.' : 'You lead the last trick. Only the four is left.';
      }
      if (played) hand.append(element('span','played','You played '+rank(played.card)+'♥'));
      for (const r of v.hand) hand.append(card(r,mine));
      hint.textContent = mine ? 'Choose a card to play.' : 'Your seat stays here if you refresh.';
    }
    if (focus) hand.querySelector('button')?.focus({preventScroll:true});
  }

  async function sync(action) {
    try {
      const headers = {Authorization:'Bearer '+ticket};
      const options = {headers,cache:'no-store'};
      if (action) {
        headers['Content-Type'] = 'application/json';
        options.method = 'POST';
        options.body = JSON.stringify(action);
      }
      const response = await fetch(action?'/api/play':'/api/state',options);
      if (response.status === 401) {
        throw new Error('Use the seat link from this laptop’s current game.');
      }
      if (response.status === 409) {
        hint.textContent = 'The table has moved on. Checking your seat…';
        current = undefined;
        return;
      }
      if (!response.ok) throw new Error('The table is unavailable. Reconnecting…');
      const data = await response.json();
      players = data.players;
      if (data.view.version !== current?.version || table.hasAttribute('data-offline')) show(data.view);
      table.removeAttribute('data-offline');
    } catch (error) {
      table.setAttribute('data-offline','');
      hint.textContent = error instanceof TypeError ? 'Connection lost. Reconnecting…' : error.message;
    }
  }

  async function refresh() {
    if (playing || refreshing || current?.next === null) return;
    refreshing = sync();
    try {
      await refreshing;
    } finally {
      refreshing = undefined;
    }
  }

  async function move(r) {
    if (!current || current.next !== current.seat || playing) return;
    if (!local) {
      branch = branch.moves[r];
      show(branch.view,true);
      return;
    }
    const version = current.version;
    playing = true;
    try {
      // A refresh may finish with a newer turn. Never transfer a tap to it.
      await refreshing;
      if (current?.version === version) await sync({card:r,version});
    } finally {
      playing = false;
    }
  }
  if (local) {
    if (!/^[a-f0-9]{32}$/.test(ticket)) {
      prompt.textContent = 'Open one of the five seat links printed by the laptop.';
      return;
    }
    window.addEventListener('hashchange',()=>location.reload());
    refresh();
    setInterval(refresh,650);
  } else {
    players=exercise.players;
    branch=exercise.start;
    show(branch.view);
  }
})();
