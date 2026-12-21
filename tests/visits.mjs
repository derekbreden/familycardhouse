// Run on demand with Node 22+ and a built host. Two independent, disposable
// loopback houses let one person walk the invitation and the host's chair.
// Only the other players are automated. They use the ordinary seat protocol.
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { setTimeout as wait } from 'node:timers/promises';
import { choose } from '../web/solo/opponents.mjs';
import { engine } from '../web/solo/engine.mjs';

if (!process.argv[2] || !globalThis.WebSocket) {
  console.error('Use Node 22.16+ and a built host: node tests/visits.mjs target/debug/family-card-house');
  process.exit(1);
}

const directory = await mkdtemp(join(tmpdir(), 'fch-visits-'));
const hosts = [];
const sockets = new Set();
let closing = false;

async function stop() {
  if (closing) return;
  closing = true;
  for (const socket of sockets) socket.close();
  await Promise.all(hosts.map(async host => {
    if (host.pid && host.exitCode === null && !host.signalCode) {
      const exited = once(host, 'exit');
      host.kill();
      await exited;
    }
  }));
  await rm(directory, { recursive: true, force: true, maxRetries: 3 });
}
process.once('SIGINT', stop);
process.once('SIGTERM', stop);
setTimeout(stop, 24 * 60 * 60 * 1000).unref();

async function openHouse(role) {
  const host = spawn(resolve(process.argv[2]), [
    'serve', '--house', join(directory, role + '.fchhouse'), '--offline-services',
    '--bind', '127.0.0.1', '--port', '0', '--house-name', role === 'guest' ? 'May’s house' : 'Grandpa’s house',
    '--host-name', role === 'guest' ? 'May' : 'Grandpa',
  ], { cwd: directory, stdio: ['ignore', 'pipe', 'inherit'] });
  hosts.push(host);
  let root;
  for await (const line of createInterface({ input: host.stdout })) {
    if (line.startsWith('Local: ')) { root = line.slice(7); break; }
  }
  if (!root) throw Error('The local house could not start.');
  return { root, host };
}

async function house(role) {
  const invited = role === 'guest';
  const afterPitch = role === 'after-pitch';
  const words = afterPitch && await engine(await readFile(new URL('../site/solo/solo.wasm', import.meta.url)));
  const dictionary = words && words({ max_len: 5 }).map(w => w.toUpperCase());
  let { root, host } = await openHouse(role);
  async function request(path, token, data, method = data ? 'POST' : 'GET') {
    const response = await fetch(root + 'api/' + path, {
      method,
      headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
      body: JSON.stringify(data),
    });
    if (!response.ok) throw Error('House request failed (' + response.status + ')');
    return response.json();
  }
  const { seat_token: admin, seat_id: owner } = await request('bootstrap');
  const info = () => request('house', admin);
  const openPitch = () => request('admin/invitation', admin, {
    game: 'pitch', expected_players: 5, title: 'Sunday Pitch',
  }, 'PUT');
  let { game_id } = await openPitch();
  const initial = await info();
  const code = initial.invite_url.split('/join/').at(-1);
  // Repeatable practice shuffles give either visitor cards to play even
  // after passing. The guest and the returning host sit in different seats.
  const rules = { ...initial.saved_rules.pitch, seed: invited ? 14 : 13 };
  let started = false;
  let knocking = false;
  let participants = [];

  async function knock() {
    const { invite } = await request('admin/invite', admin, { label: 'Sam', require_host_admission: true });
    const pending = await request('join', null, { guest_name: 'Sam', code: invite.code });
    const query = new URLSearchParams({ id: pending.admission_id, claim: pending.claim_token });
    while (!closing) {
      await wait(900);
      if (closing) return;
      const reply = await request('admission?' + query);
      if (reply.status === 'admitted') return sit(reply.session_token);
      if (reply.status !== 'pending') return;
    }
  }

  async function gather() {
    if (closing || afterPitch) return;
    if (invited && !started && participants.length === 5) {
      started = true;
      await wait(3500);
      if (closing) return;
      const snapshot = await info();
      if (snapshot.online_seat_ids.length !== 5) { started = false; return; }
      if (!snapshot.active_game) {
        const seat_ids = snapshot.playing_seat_ids.filter(id => snapshot.online_seat_ids.includes(id));
        await request('game/start', admin, {
          game_id, game: 'pitch', rules: { ...rules, call_partner: seat_ids.length === 5 }, seat_ids,
        });
      }
    } else if (!invited && !knocking && participants.includes(owner) && participants.length === 4) {
      knocking = true;
      await wait(2200);
      if (!closing) await knock();
    }
  }

  async function sit(token) {
    const socket = new WebSocket(root.replace('http:', 'ws:') + 'ws?token=' + encodeURIComponent(token));
    sockets.add(socket);
    let turn, currentGame;
    socket.addEventListener('close', () => {
      clearTimeout(turn);
      sockets.delete(socket);
    });
    socket.addEventListener('message', ({ data }) => {
      const event = JSON.parse(data);
      if (event.type === 'house_state' && currentGame !== event.game_id) {
        clearTimeout(turn);
        currentGame = event.game_id;
        const game = event.invitation?.game;
        if (afterPitch && currentGame && !event.invitation?.in_progress &&
            (game === 'pitch' || (game === 'tiles' && token === may))) {
          request('game/join', token, { game_id: currentGame, playing: true })
            .catch(error => { if (!closing) console.error(error.message); });
        }
      }
      if (event.online_seat_ids) {
        participants = event.online_seat_ids;
        gather().catch(error => { if (!closing) console.error(error.message); });
      }
      const view = event.type === 'game_view' ? event : event.active_game;
      if (!view) return;
      clearTimeout(turn);
      if (!currentGame || view.finished || !view.active_seats.includes(view.seat)) return;
      if (view.kind !== 'pitch' && !(afterPitch && view.kind === 'tiles')) return;
      turn = setTimeout(() => {
        if (socket.readyState !== WebSocket.OPEN) return;
        const action = view.phase === 'hand_summary' ? { action: 'next_hand' } : choose(view, dictionary, words);
        if (action) socket.send(JSON.stringify({
          type: 'game_action', game_id: currentGame, expected_version: view.version, action,
        }));
      }, 1100);
    });
    await once(socket, 'open');
  }

  // Give the returning host real scores to look back at. No fixtures or
  // edits to the save file. Each player sees only their own hand.
  async function lastSunday(players) {
    let { view } = await request('game/start', admin, { game_id, game: 'pitch', rules });
    for (let turn = 0; !view.finished && turn < 2000; turn++) {
      const token = players.get(view.active_seats[0]) ?? admin;
      const { active_game } = await request('house', token);
      const action = view.phase === 'hand_summary' ? { action: 'next_hand' } : choose(active_game);
      if (!action) throw Error('No Pitch move during ' + view.phase);
      ({ view } = await request('game/action', token, { action, game_id, expected_version: view.version }));
    }
    if (!view.finished) throw Error('First match did not finish.');
    const exited = once(host, 'exit');
    host.kill();
    await exited;
    ({ root, host } = await openHouse(role));
    if (!(await info()).active_game?.finished) throw Error('Could not reopen the completed match.');
  }

  const players = new Map([[owner, admin]]);
  let may;
  const others = afterPitch ? ['Grandma', 'Tom', 'Frank', 'May'] : ['Jo', 'Frank', invited ? 'Lou' : 'May'];
  for (const guest_name of others) {
    const { seat } = await request('join', null, { code, guest_name });
    players.set(seat.id, seat.session_token);
    if (guest_name === 'May') may = seat.session_token;
  }
  if (!invited) await lastSunday(players);
  if (role === 'host') {
    ({ game_id } = await openPitch());
    for (const [id, token] of players) {
      if (id !== owner) await request('game/join', token, { game_id, playing: true });
    }
  }
  for (const [id, token] of players) {
    if (invited || id !== owner) await sit(token);
  }
  return invited ? root + 'join/' + code : root;
}

try {
  if (process.argv.includes('--after-pitch')) {
    console.log(JSON.stringify({ host: await house('after-pitch') }));
  } else {
    const guest = await house('guest');
    const host = await house('host');
    console.log(JSON.stringify({ guest, host }));
  }
} catch (error) {
  await stop();
  throw error;
}
