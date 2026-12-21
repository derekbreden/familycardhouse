// Delegates every Solo AI choice directly to the authoritative Rust WASM bot.
import { engineSync, getActiveEngine } from './engine.mjs';

let fallbackEngine = null;

function resolveEngine(ask, legacyAsk) {
  if (typeof ask === 'function') return ask;
  if (typeof legacyAsk === 'function') return legacyAsk;
  const active = getActiveEngine();
  if (active) return active;
  if (!fallbackEngine) {
    const fs = globalThis.process?.getBuiltinModule?.('node:fs');
    if (fs) {
      fallbackEngine = engineSync(fs.readFileSync(new URL('../../site/solo/solo.wasm', import.meta.url)));
    }
  }
  return fallbackEngine;
}

export function chooseForSeat(seat, ask) {
  const runner = resolveEngine(ask);
  return runner ? (runner({ bot: seat }).action ?? null) : null;
}

export function choose(view, ask, legacyAsk) {
  if (!view || view.finished) return null;
  const runner = resolveEngine(ask, legacyAsk);
  return runner ? (runner({ bot_view: view }).action ?? null) : null;
}
