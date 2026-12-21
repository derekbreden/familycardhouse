import { games } from './engine.mjs';
import { resolveGameRules } from '../rules-ui.js';

const key = kind => 'fch_solo_setup_v1_' + kind;

export function tableSetup(kind, saved = {}) {
  const seatCount = kind === 'pitch' && saved?.seatCount === 4 ? 4 : games[kind].seats.length;
  // Persist table choices only. A view may also include the deal seed or engine-only fields.
  const rules = {};
  for (const [name, fallback] of Object.entries(resolveGameRules(kind))) {
    const value = saved?.rules?.[name];
    if (typeof value === typeof fallback) rules[name] = value;
  }
  if (kind === 'bridge') rules.allow_undo_agreement = false;
  return { rules: resolveGameRules(kind, rules, seatCount), seatCount };
}

export function loadSetup(kind) {
  try {
    return tableSetup(kind, JSON.parse(localStorage.getItem(key(kind))));
  } catch {
    return tableSetup(kind);
  }
}

export function saveSetup(kind, setup) {
  try { localStorage.setItem(key(kind), JSON.stringify(tableSetup(kind, setup))); } catch {}
}
