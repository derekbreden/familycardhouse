// On-demand local managed room exercise. Every connection goes through a real local Worker.
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { setTimeout as wait } from 'node:timers/promises';
import { choose } from '../../web/solo/opponents.mjs';

const origin = 'http://127.0.0.1:' + Number(process.argv[2] || 8964);
const headers = token => ({ 'Content-Type': 'application/json', ...(token && { Authorization: 'Bearer ' + token }) });
const open = await fetch(origin + '/v1/managed/create', {
  method: 'POST', headers: headers('fch-local-practice-only'),
  body: JSON.stringify({ name: 'Sunday House', host_name: 'Grandpa' }),
});
assert.equal(open.status, 201);
const { house_id, admin_token, invite_code, invite_link, bundle_url } = await open.json();
const base = origin + '/v1/managed/' + house_id;
assert.ok(invite_link === base + '/join/' + invite_code);
const clients = new Map();

async function api(path, token = null, data = null, method = data ? 'POST' : 'GET', status = 200) {
  const response = await fetch(base + '/api/' + path, {
    method, headers: headers(token), body: data === null ? null : JSON.stringify(data),
  });
  const reply = await response.json();
  assert.equal(response.status, status, method + ' ' + path.split('?')[0] + ' ' + (reply.message || ''));
  return reply;
}

async function until(ready) {
  for (let n = 0; n < 800; n++) {
    if (ready()) return;
    await wait(10);
  }
  throw Error('Timed out waiting for the live table.');
}

async function connect(token) {
  const ws = new WebSocket(base.replace('http:', 'ws:') + '/ws?token=' + encodeURIComponent(token));
  const current = { ws, token };
  ws.addEventListener('message', ({ data }) => {
    const msg = JSON.parse(data);
    if (msg.type === 'house_state') {
      current.house = msg;
      current.view = msg.active_game;
    }
    if (msg.type === 'game_view') current.view = msg;
    if (msg.type === 'action_rejected') throw Error(msg.message);
  });
  await once(ws, 'open');
  await until(() => current.house);
  clients.set(current.house.your_seat_id, current);
  return current;
}

try {
  const host = await connect(admin_token);
  const sit = async guest_name => (await api('join', null, { guest_name, code: invite_code })).seat;
  const info = () => api('invite-info?code=' + invite_code);
  assert.equal((await info()).invitation, null);
  await api('admin/invitation', admin_token, { game: 'pitch', title: 'Sunday Pitch', expected_players: 5 }, 'PUT');
  await until(() => host.house.invitation?.expected_players === 5);
  assert.equal(host.house.invitation.title, 'Sunday Pitch');

  const page = await (await fetch(invite_link)).text();
  assert.match(page, /property="og:image" content="https:\/\/familycardhouse.com\/sunday.png"/);
  for (const privateValue of [invite_code, admin_token, 'Sunday House', 'Sunday Pitch']) {
    assert.ok(!page.includes(privateValue));
  }
  assert.equal((await api('house', admin_token)).seats.length, 1);
  for (const name of ['May', 'Frank', 'Jo']) await connect((await sit(name)).session_token);
  await api('admin/admission', admin_token, { require_host_admission: true }, 'PUT');
  const pending = await api('join', null, { guest_name: 'Sam', code: invite_code });
  assert.equal(pending.outcome, 'pending');
  const claim = 'admission?' + new URLSearchParams({id:pending.admission_id, claim:pending.claim_token});
  assert.equal((await api(claim)).status, 'pending');
  assert.equal((await api(claim)).status, 'pending');
  const before = await api('house', admin_token);
  assert.equal(before.pending_admissions.length, 1);
  assert.equal(before.online_seat_ids.length, 4);
  assert.equal(before.invitation.expected_players, 5);
  await api('admin/admit/' + pending.admission_id, admin_token, {});
  const token = (await api(claim)).session_token;
  const sam = await connect(token);
  assert.ok(!sam.house.invite_url);
  await api('admin/invitation', token, {game:'tiles'}, 'PUT', 403);
  await api('game/start', token, {game:'pitch'}, 'POST', 403);
  const seat_ids = [...clients.keys()];
  const rules = { ...before.saved_rules.pitch, seed: 8 };
  const { view: deal } = await api('game/start', admin_token, { game:'pitch', rules, seat_ids });
  await until(() => [...clients.values()].every(c => c.view?.version === deal.version));
  assert.equal(new Set([...clients.values()].flatMap(c => c.view.state.your_hand.map(card => card.id))).size, 45);
  const live = (await info()).invitation;
  assert.equal(live.in_progress, true);
  assert.equal(live.expected_players, 5);
  assert.ok(!('seed' in live.rules));
  const backup = await (await fetch(bundle_url, { headers: headers(admin_token) })).text();
  const copy = await fetch(origin + '/v1/managed/create', {
    method: 'POST', headers: headers('fch-local-practice-only'), body: '{"bundle":' + backup + '}',
  });
  assert.equal(copy.status, 201, 'Preserve 64-bit deck state and bundle checksum');
  const migrated = await copy.json();
  const previous = await fetch(migrated.bundle_url, {
    method: 'PUT', headers: headers(migrated.admin_token), body: backup,
  });
  assert.equal(previous.status, 200);
  const restored = await fetch(migrated.bundle_url, { headers: headers(migrated.admin_token) });
  const original = JSON.parse(backup);
  assert.equal((await restored.json()).sha256, original.sha256);
  const originalSeat = await fetch(origin + '/v1/managed/' + migrated.house_id + '/api/house', {
    headers: headers(token),
  });
  assert.deepEqual((await originalSeat.json()).active_game.state.your_hand, sam.view.state.your_hand);
  const samHand = sam.view.state.your_hand;
  sam.ws.close();
  await once(sam.ws, 'close');
  const returned = await connect(token);
  assert.equal(returned.view.seat, sam.view.seat);
  assert.deepEqual(returned.view.state.your_hand, samHand);
  assert.equal(returned.house.seats.length, 5);

  let turns = 0;
  for (; !host.view.finished && turns < 1000; turns++) {
    const active = clients.get(host.view.active_seats[0]) ?? host;
    const view = active.view;
    const action = view.phase === 'hand_summary' ? { action:'next_hand' } : choose(view);
    assert.ok(action, 'Expected a move in ' + view.phase);
    const move = { type:'game_action', action, expected_version:view.version, action_id:'sunday-' + turns };
    if (turns === 2) await api('game/action', active.token, move);
    else active.ws.send(JSON.stringify(move));
    await until(() => [...clients.values()].every(c => c.view.version > view.version));
  }
  assert.ok(host.view.finished);
  const finished = await api('house', admin_token);
  assert.equal(finished.history.length, 1);
  const past = finished.history[0];
  assert.ok(host.view.state.winner);
  assert.deepEqual(past.results, seat_ids.map((id, i) => ({
    names: [past.participants[i]],
    score: host.view.scores[id],
    won: id === host.view.state.winner,
  })));
  assert.deepEqual(past.results[4].names, ['Sam']);
  await api('seat/name', token, { name: 'Samuel' });
  assert.equal(finished.online_seat_ids.length, 5);
  assert.equal(finished.invitation.in_progress, false);
  assert.ok((await fetch(bundle_url, { headers: headers(admin_token) })).ok);
  console.log('Recovered the same hand, played', turns, 'moves and kept all five seats after scoring.');
  for (const game of before.catalog.filter(g => g.kind !== 'pitch')) {
    const players = seat_ids.slice(0, game.max_players);
    const { view } = await api('game/start', admin_token, { game:game.kind, seat_ids:players });
    assert.equal(view.kind, game.kind);
    const opening = (await info()).invitation;
    assert.equal(opening.game, game.kind);
    assert.equal(opening.title, null);
    const today = await api('house', token);
    assert.equal(today.active_game.kind, game.kind);
    assert.equal(today.seats.find(s => s.id === seat_ids[4]).name, 'Samuel');
    assert.deepEqual(today.history[0].results, past.results);
  }
  const other = await api('join', null, { code: invite_code, guest_name: 'Lou' });
  await api('admin/deny/' + other.admission_id, admin_token, {});
  const denied = await api('admission?' + new URLSearchParams({
    id: other.admission_id, claim: other.claim_token,
  }));
  assert.equal(denied.status, 'denied');
  assert.equal(denied.session_token, null);
  await api('admin/takeover/' + returned.house.your_seat_id, admin_token, {});
  await api('house', token, null, 'GET', 401);
  await api(claim, null, null, 'GET', 404);
  await api('admin/invites/reset', admin_token, {});
  assert.equal((await info()).usable, false);
  await api('admin/hand-down/' + seat_ids[1], admin_token, {});
  assert.equal((await api('house', admin_token)).your_seat_id, host.house.your_seat_id);
  const nextHost = await api('house', clients.get(seat_ids[1]).token);
  assert.equal(nextHost.seats.find(s => s.id === seat_ids[1]).role, 'host');
  console.log('Opened the other five games, moved a chair and replaced the invitation.');
} finally {
  for (const { ws } of clients.values()) ws.close();
}
