// Run on demand with Node 22+ and a built host. Two independent, disposable
// loopback houses let one person walk the invitation and the host's chair.
// Only the other players are automated. They use the ordinary seat protocol.
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { setTimeout as wait } from 'node:timers/promises';
import { choose } from '../web/solo/opponents.mjs';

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

async function house(role) {
  const invited = role === 'guest';
  const host = spawn(resolve(process.argv[2]), [
    'serve', '--house', join(directory, role + '.fchhouse'), '--offline-services',
    '--bind', '127.0.0.1', '--port', '0', '--house-name', 'Sunday House',
    '--host-name', invited ? 'May' : 'Lou',
  ], { cwd: directory, stdio: ['ignore', 'pipe', 'inherit'] });
  hosts.push(host);
  let root;
  for await (const line of createInterface({ input: host.stdout })) {
    if (line.startsWith('Local: ')) { root = line.slice(7); break; }
  }
  if (!root) throw Error('The local house could not start.');

  async function request(path, token, data) {
    const response = await fetch(root + 'api/' + path, {
      method: data ? 'POST' : 'GET',
      headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
      body: JSON.stringify(data),
    });
    if (!response.ok) throw Error('House request failed (' + response.status + ')');
    return response.json();
  }
  const { seat_token: admin, seat_id: owner } = await request('bootstrap');
  const info = () => request('house', admin);
  const code = (await info()).invite_url.split('/join/').at(-1);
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
    if (closing) return;
    if (invited && !started && participants.length === 5) {
      started = true;
      await wait(3500);
      if (closing) return;
      const snapshot = await info();
      if (snapshot.online_seat_ids.length !== 5) { started = false; return; }
      if (!snapshot.active_game) {
        await request('game/start', admin, { game: 'pitch', seat_ids: snapshot.seats.map(s => s.id) });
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
    let turn;
    socket.addEventListener('close', () => {
      clearTimeout(turn);
      sockets.delete(socket);
    });
    socket.addEventListener('message', ({ data }) => {
      const event = JSON.parse(data);
      if (event.online_seat_ids) {
        participants = event.online_seat_ids;
        gather().catch(error => { if (!closing) console.error(error.message); });
      }
      const view = event.type === 'game_view' ? event : event.active_game;
      if (!view) return;
      clearTimeout(turn);
      if (view.kind !== 'pitch' || view.finished || !view.active_seats.includes(view.seat)) return;
      turn = setTimeout(() => {
        if (socket.readyState !== WebSocket.OPEN) return;
        const action = choose(view);
        if (action) socket.send(JSON.stringify({
          type: 'game_action', expected_version: view.version, action,
        }));
      }, 1100);
    });
    await once(socket, 'open');
  }

  if (invited) await sit(admin);
  for (const guest_name of ['Jo', 'Frank', invited ? 'Lou' : 'May']) {
    const { seat } = await request('join', null, { code, guest_name });
    await sit(seat.session_token);
  }
  return invited ? root + 'join/' + code : root;
}

try {
  const guest = await house('guest');
  const host = await house('host');
  console.log(JSON.stringify({ guest, host }));
} catch (error) {
  await stop();
  throw error;
}
