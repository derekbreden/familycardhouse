(() => {
  'use strict';
  const table = document.getElementById('table');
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
  let current, players, refreshing, playing = false;
  const ticket = location.hash.slice(1);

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

  function show(v) {
    current = v;
    const me = v.seat;
    const mine = v.next === me;
    const end = v.next === null;
    const name = i => (i === me ? 'You' : players[i]);
    const past = v.winners.length;
    const plays = v.plays.slice(end ? 5 : past*5);
    title.textContent = 'Playing as ' + players[me];
    document.title = players[me] + ' · Family Card House';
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
      line.append(element('span','', i === 0 ? 'First of two' : 'Last trick'),element('span','ranks',cards.map(p=>rank(p.card)).join('  ')),element('b','',name(winner)+' won'));
      recap.append(line);
    }
    if (end) {
      call.textContent = 'That’s the hand.';
      prompt.textContent = 'Sam played the jack Grandpa called on the first trick.';
      hint.textContent = 'Start the host again for a fresh deal.';
    } else {
      call.textContent = mine ? 'Your turn, '+players[me]+'.' : players[v.next]+' to play.';
      prompt.textContent = (me===0 ? 'You called' : 'Grandpa called')+' the jack of hearts. Sam played it on the first trick.';
      if (played) hand.append(element('span','played','You played '+rank(played.card)+'♥'));
      for (const r of v.hand) hand.append(card(r,mine));
      hint.textContent = mine ? 'Choose a card to play.' : 'Your seat stays here if you refresh.';
    }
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
  if (!/^[a-f0-9]{32}$/.test(ticket)) {
    prompt.textContent = 'Open one of the five seat links printed by the laptop.';
    return;
  }
  window.addEventListener('hashchange',()=>location.reload());
  refresh();
  setInterval(refresh,650);
})();
