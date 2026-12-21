export const games = {
  pitch: { name: 'Pitch', seats: ['You', 'Grandpa', 'May', 'Frank', 'Jo'], sixthSeat: 'Sam' },
  rolling_green: { name: 'Rolling Green Shuffle', seats: ['You', 'Grandpa', 'May', 'Frank'] },
  nerts: { name: 'Nerts', seats: ['You', 'May', 'Frank', 'Jo'] },
  cribbage: { name: 'Cribbage', seats: ['You', 'Grandpa'] },
  bridge: { name: 'Bridge', seats: ['North', 'East', 'You', 'West'] },
  tiles: { name: 'Tiles', seats: ['You', 'Grandpa'] },
};

export function seatRoster(kind, seatCount) {
  const game = games[kind];
  if (kind !== 'pitch') return game.seats;
  if (seatCount === 4) return game.seats.slice(0, 4);
  if (seatCount === 6) return [...game.seats, game.sixthSeat];
  return game.seats;
}

let activeEngine = null;

export function getActiveEngine() {
  return activeEngine;
}

export function setActiveEngine(ask) {
  activeEngine = ask;
  return ask;
}

function createAsk(instance) {
  const wasm = instance.exports;
  const encoder = new TextEncoder(), decoder = new TextDecoder();
  return request => {
    const data = encoder.encode(JSON.stringify(request));
    const ptr = wasm.reserve(data.length);
    new Uint8Array(wasm.memory.buffer, ptr, data.length).set(data);
    const length = wasm.run();
    const result = JSON.parse(decoder.decode(new Uint8Array(wasm.memory.buffer, wasm.response(), length)));
    if (result.error) throw new Error(result.error);
    return result;
  };
}

function wasmImports(getMemory) {
  return {
    env: {
      random_bytes(ptr, size) {
        crypto.getRandomValues(new Uint8Array(getMemory().buffer, ptr, size));
      },
    },
  };
}

export function engineSync(bytes) {
  let wasm;
  const instance = new WebAssembly.Instance(
    new WebAssembly.Module(bytes),
    wasmImports(() => wasm.memory),
  );
  wasm = instance.exports;
  return setActiveEngine(createAsk(instance));
}

export async function engine(bytes) {
  let wasm;
  const { instance } = await WebAssembly.instantiate(
    bytes,
    wasmImports(() => wasm.memory),
  );
  wasm = instance.exports;
  return setActiveEngine(createAsk(instance));
}
