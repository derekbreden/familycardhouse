// On-demand managed room exercise. Local by default, with an explicit isolated staging target.
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { setTimeout as wait } from 'node:timers/promises';
import { choose } from '../../web/solo/opponents.mjs';

const staging = process.argv[2] === '--staging';
const origin = staging ? 'https://fch-relay-staging.derekbreden.workers.dev'
  : 'http://127.0.0.1:' + Number(process.argv[2] || 8964);
const provision = staging ? process.env.FCH_STAGING_ACCESS_KEY : 'fch-local-practice-only';
if (!provision) throw Error('Staging requires FCH_STAGING_ACCESS_KEY.');
const access = staging ? { 'X-FCH-Staging': provision } : {};
const headers = token => ({ 'Content-Type': 'application/json', ...(token && { Authorization: 'Bearer ' + token }) });

function request(url, options = {}) {
  if (new URL(url).origin !== origin) throw Error('Unexpected destination for a test request.');
  return fetch(url, { ...options, redirect: 'error', headers: { ...options.headers, ...access } });
}

if (staging) {
  const health = origin + '/v1/health';
  assert.equal((await fetch(health)).status, 404);
  assert.equal((await fetch(health, { headers: { 'X-FCH-Staging': 'wrong' } })).status, 404);
  assert.equal((await (await request(health)).json()).service, 'fch-relay-staging');
  assert.equal((await request(origin + '/v1/checkout', { method: 'POST' })).status, 404);
  const ice = await (await request(origin + '/v1/ice')).json();
  assert.ok(ice.ok && ice.turn_enabled && ice.iceServers.some(server =>
    server.username && server.credential && [server.urls].flat().some(url => /^turns?:/.test(url))),
  'The staging relay needs its own working TURN credentials.');
  console.log('Staging access, checkout isolation and TURN credentials verified.');
}

const open = await request(origin + '/v1/managed/create', {
  method: 'POST', headers: headers(provision),
  body: JSON.stringify({ name: 'Sunday House', host_name: 'Grandpa' }),
});
assert.equal(open.status, 201);
const { house_id, admin_token, invite_code, invite_link, bundle_url } = await open.json();
const base = origin + '/v1/managed/' + house_id;
assert.equal(invite_link, null);
assert.equal(invite_code, null);
const clients = new Map();

async function api(path, token = null, data = null, method = data ? 'POST' : 'GET', status = 200) {
  const response = await request(base + '/api/' + path, {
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
  const ws = new WebSocket(base.replace(/^http/, 'ws') + '/ws?token=' + encodeURIComponent(token),
    { headers: access });
  const current = { ws, token, moves: 0, rejections: [], signals: [] };
  ws.addEventListener('message', ({ data }) => {
    const msg = JSON.parse(data);
    if (msg.type === 'peer_presence') current.online = msg.online_seat_ids;
    if (msg.type === 'house_state') {
      current.house = msg;
      current.view = msg.active_game;
    }
    if (msg.type === 'game_view') {
      current.moves++;
      current.view = msg;
    }
    if (msg.type === 'action_rejected') current.rejections.push(msg);
    if (msg.type === 'signal') current.signals.push(msg);
  });
  await once(ws, 'open');
  await until(() => current.house);
  clients.set(current.house.your_seat_id, current);
  return current;
}

try {
  const host = await connect(admin_token);
  const hostId = host.house.your_seat_id;
  const all = predicate => [...clients.values()].every(predicate);
  const info = code => api('invite-info?code=' + code);
  const plan = details => api('admin/invitation', admin_token, details, 'PUT');
  const openGame = async details => {
    const { game_id, playing_seat_ids } = await plan(details);
    assert.ok(game_id);
    assert.deepEqual(playing_seat_ids, [hostId]);
    await until(() => all(c => c.house.game_id === game_id && !c.view));
    assert.ok(host.house.invite_url.startsWith(base + '/join/'));
    const code = host.house.invite_url.split('/').at(-1);
    assert.equal((await info(code)).invitation.game_id, game_id);
    return { game_id, code };
  };
  const joinGame = (client, game_id, playing = true, status = 200) =>
    api('game/join', client.token, { game_id, playing }, 'POST', status);
  assert.equal(host.house.game_id, null);
  assert.deepEqual(host.house.playing_seat_ids, []);
  assert.equal(host.house.invite_url, null);
  await api('admin/invite', admin_token, {}, 'POST', 409);
  await api('admin/invitation', admin_token, { game: null }, 'PUT', 400);
  const pitch = await openGame({ game: 'pitch' });
  const sit = async guest_name => (await api('join', null, { guest_name, code: pitch.code })).seat;
  const edited = await plan({ game: 'pitch', title: 'Sunday Pitch', expected_players: 5 });
  assert.equal(edited.game_id, pitch.game_id);
  await until(() => host.house.invitation?.expected_players === 5);
  assert.equal(host.house.invite_url, base + '/join/' + pitch.code);
  assert.equal(host.house.invitation.title, 'Sunday Pitch');

  const page = await (await request(host.house.invite_url)).text();
  assert.match(page, /property="og:image" content="https:\/\/familycardhouse.com\/sunday.png"/);
  for (const privateValue of [pitch.code, admin_token, 'Sunday House', 'Sunday Pitch']) {
    assert.ok(!page.includes(privateValue));
  }
  assert.equal((await api('house', admin_token)).seats.length, 1);
  for (const name of ['May', 'Frank', 'Jo']) await connect((await sit(name)).session_token);
  await api('admin/admission', admin_token, { require_host_admission: true }, 'PUT');
  const pending = await api('join', null, { guest_name: 'Sam', code: pitch.code });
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
  await api('game/end', token, {game_id: pitch.game_id}, 'POST', 403);
  const seat_ids = [...clients.keys()];
  await until(() => all(c => seat_ids.every(id => c.online?.includes(id))));
  const rules = { ...before.saved_rules.pitch, seed: 8 };
  const pitchStart = { game_id: pitch.game_id, game:'pitch', rules, seat_ids };
  assert.deepEqual(sam.house.playing_seat_ids, seat_ids);
  const { view: deal } = await api('game/start', admin_token, pitchStart);
  await until(() => [...clients.values()].every(c => c.view?.version === deal.version));
  assert.ok(!('seed' in deal.state.rules));
  assert.ok(all(c => !('seed' in c.view.state.rules)));
  await api('game/start', admin_token, pitchStart, 'POST', 409);
  await api('admin/invitation', admin_token, { game: 'tiles' }, 'PUT', 409);
  await joinGame(sam, pitch.game_id, false, 409);
  assert.equal(new Set([...clients.values()].flatMap(c => c.view.state.your_hand.map(card => card.id))).size, 45);
  const live = (await info(pitch.code)).invitation;
  assert.equal(live.in_progress, true);
  assert.equal(live.expected_players, 5);
  assert.ok(!('seed' in live.rules));
  const backup = await (await request(bundle_url, { headers: headers(admin_token) })).text();
  const copy = await request(origin + '/v1/managed/create', {
    method: 'POST', headers: headers(provision), body: '{"bundle":' + backup + '}',
  });
  assert.equal(copy.status, 201, 'Preserve 64-bit deck state and bundle checksum');
  const migrated = await copy.json();
  const previous = await request(migrated.bundle_url, {
    method: 'PUT', headers: headers(migrated.admin_token), body: backup,
  });
  assert.equal(previous.status, 200);
  const restored = await request(migrated.bundle_url, { headers: headers(migrated.admin_token) });
  const original = JSON.parse(backup);
  assert.equal((await restored.json()).sha256, original.sha256);
  const originalSeat = await request(origin + '/v1/managed/' + migrated.house_id + '/api/house', {
    headers: headers(token),
  });
  assert.deepEqual((await originalSeat.json()).active_game.state.your_hand, sam.view.state.your_hand);
  const samHand = sam.view.state.your_hand;
  sam.ws.close();
  await once(sam.ws, 'close');
  await until(() => !host.online.includes(sam.house.your_seat_id));
  const returned = await connect(token);
  await until(() => all(c => seat_ids.every(id => c.online?.includes(id))));
  assert.equal(returned.house.game_id, pitch.game_id);
  assert.deepEqual(returned.house.playing_seat_ids, seat_ids);
  assert.equal(returned.view.seat, sam.view.seat);
  assert.deepEqual(returned.view.state.your_hand, samHand);
  assert.equal(returned.house.seats.length, 5);

  let turns = 0;
  for (; !host.view.finished && turns < 1000; turns++) {
    const active = clients.get(host.view.active_seats[0]) ?? host;
    const view = active.view;
    const action = view.phase === 'hand_summary' ? { action:'next_hand' } : choose(view);
    assert.ok(action, 'Expected a move in ' + view.phase);
    const move = { type:'game_action', game_id:pitch.game_id, action, expected_version:view.version, action_id:'sunday-' + turns };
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
  assert.equal(finished.invitation, null);
  assert.equal(finished.game_id, null);
  assert.deepEqual(finished.playing_seat_ids, []);
  assert.equal(finished.invite_url, null);
  assert.equal((await info(pitch.code)).usable, false);
  await api('join', null, { code: pitch.code, guest_name: 'Lou' }, 'POST', 403);
  assert.ok((await request(bundle_url, { headers: headers(admin_token) })).ok);
  console.log('Recovered the same hand, played', turns, 'moves and kept all five seats after scoring.');
  assert.ok(all(c => c.rejections.length === 0));
  const observer = clients.get(seat_ids[1]);
  const onCall = c => c.ws.readyState === WebSocket.OPEN && c.online.length === 5 && c.house.online_seat_ids.length === 5;
  for (const game of before.catalog.filter(g => g.kind !== 'pitch')) {
    const { game_id, code } = await openGame({ game: game.kind });
    assert.ok(game_id !== pitch.game_id && code !== pitch.code);
    assert.ok(all(onCall));
    const players = [hostId, ...seat_ids.slice(1).reverse()].slice(0, game.min_players);
    await joinGame(observer, pitch.game_id, true, 409);
    await joinGame(observer, game_id);
    await joinGame(observer, game_id, false);
    for (const id of players.slice(1)) await joinGame(clients.get(id), game_id);
    await until(() => all(c => c.house.playing_seat_ids.length === players.length));
    assert.deepEqual(host.house.playing_seat_ids, players);
    const start = { game:game.kind, game_id, seat_ids:players };
    await api('game/start', admin_token, { ...start, seat_ids:seat_ids.slice(0, players.length) }, 'POST', 409);
    const { view } = await api('game/start', admin_token, start);
    assert.equal(view.kind, game.kind);
    await until(() => all(c => c.house.invitation?.in_progress));
    assert.ok(all(c => players.includes(c.house.your_seat_id) ? c.view?.kind === game.kind : c.view === null));
    const opening = (await info(code)).invitation;
    assert.equal(opening.game, game.kind);
    assert.equal(opening.title, null);
    const today = await api('house', token);
    assert.equal(today.active_game.kind, game.kind);
    assert.equal(today.seats.find(s => s.id === seat_ids[4]).name, 'Samuel');
    assert.deepEqual(today.history[0].results, past.results);
    const visitor = await api('house', observer.token);
    assert.equal(visitor.active_game, null);
    assert.ok(!('seed' in visitor.saved_rules.pitch));
    if (game.kind === 'tiles') {
      const active = clients.get(view.active_seats[0]);
      const move = { game_id, action: { action: 'pass' }, expected_version:view.version };
      await api('game/action', observer.token, move, 'POST', 403);
      await api('game/action', active.token, { ...move, game_id:pitch.game_id }, 'POST', 409);
      const beforeMove = observer.moves;
      observer.ws.send(JSON.stringify({ ...move, type: 'game_action' }));
      await until(() => observer.rejections.length === 1);
      assert.equal(host.view.version, view.version);
      await api('game/action', active.token, move);
      await until(() => returned.view.version > view.version);
      assert.equal(observer.view, null);
      assert.equal(observer.moves, beforeMove);
      observer.ws.send(JSON.stringify({
        type: 'signal', to_seat:hostId,
        payload: { signal:'media_state', video_enabled:true, audio_enabled:true, in_external_call:false, sharing_moment:false },
      }));
      await until(() => host.signals.length > 0);
      assert.equal(host.signals.at(-1).from_seat, observer.house.your_seat_id);
      assert.ok(all(onCall));
      console.log('Five connections stayed open. Two chose Tiles and three stayed on the call without receiving racks or moves.');
    }
    await api('game/end', admin_token, { game_id:pitch.game_id }, 'POST', 409);
    await api('game/end', admin_token, { game_id });
    await until(() => all(c => !c.house.game_id && !c.view));
    assert.ok(all(onCall));
    assert.equal((await info(code)).usable, false);
  }
  const next = await openGame({ game: 'pitch' });
  assert.ok(next.game_id !== pitch.game_id && next.code !== pitch.code);
  assert.ok((await info(next.code)).require_host_admission);
  await api('game/start', admin_token, pitchStart, 'POST', 409);
  host.ws.send(JSON.stringify({ ...pitchStart, type:'start_game' }));
  await until(() => host.rejections.length === 1);
  assert.deepEqual((await api('house', admin_token)).playing_seat_ids, [hostId]);
  const other = await api('join', null, { code: next.code, guest_name: 'Lou' });
  await api('admin/deny/' + other.admission_id, admin_token, {});
  const denied = await api('admission?' + new URLSearchParams({
    id: other.admission_id, claim: other.claim_token,
  }));
  assert.equal(denied.status, 'denied');
  assert.equal(denied.session_token, null);
  const waiting = await api('join', null, { code:next.code, guest_name:'Lou' });
  const pair = await openGame({ game:'cribbage' });
  assert.equal((await info(next.code)).usable, false);
  await api('admin/admit/' + waiting.admission_id, admin_token, {}, 'POST', 404);
  await joinGame(host, pair.game_id, false);
  for (const id of seat_ids.slice(1, 3)) await joinGame(clients.get(id), pair.game_id);
  const watching = await api('game/start', admin_token, {game_id: pair.game_id, game:'cribbage'});
  assert.equal(watching.view, null);
  await until(() => all(c => c.house.invitation?.in_progress));
  assert.equal(host.view, null);
  assert.ok(all(onCall));
  await api('game/end', admin_token, { game_id:pair.game_id });

  // A player sitting out while someone is knocking doesn't turn "Join call"
  // into an agreement to play.
  const bridge = await openGame({ game:'bridge' });
  for (const id of seat_ids.slice(1, 4)) await joinGame(clients.get(id), bridge.game_id);
  assert.equal((await info(bridge.code)).invitation.full, true);
  const { invite } = await api('admin/invite', admin_token, { require_host_admission:true, max_uses:1 });
  const visitor = await api('join', null, { code:invite.code, guest_name:'Lou', playing:false });
  await joinGame(observer, bridge.game_id, false);
  const admitted = await api('admin/admit/' + visitor.admission_id, admin_token, {});
  assert.equal((await info(invite.code)).usable, false);
  const stillOpen = await api('house', admin_token);
  assert.equal(stillOpen.playing_seat_ids.length, 3);
  assert.ok(!stillOpen.playing_seat_ids.includes(admitted.seat_id));
  const final = await openGame({ game:'pitch' });
  await api('admin/takeover/' + returned.house.your_seat_id, admin_token, {});
  await api('house', token, null, 'GET', 401);
  await api(claim, null, null, 'GET', 404);
  await api('admin/invites/reset', admin_token, {});
  assert.equal((await info(final.code)).usable, false);
  await api('admin/hand-down/' + seat_ids[1], admin_token, {});
  assert.equal((await api('house', admin_token)).your_seat_id, host.house.your_seat_id);
  const nextHost = await api('house', clients.get(seat_ids[1]).token);
  assert.equal(nextHost.seats.find(s => s.id === seat_ids[1]).role, 'host');
  console.log('Opened the other five games, moved a chair and replaced the invitation.');
} finally {
  for (const { ws } of clients.values()) ws.close();
}
