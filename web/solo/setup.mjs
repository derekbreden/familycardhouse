import { games } from './engine.mjs';
import { pitchName, resolveGameRules } from '../rules-ui.js';

const key = kind => 'fch_solo_setup_v1_' + kind;

export function tableSetup(kind, saved = {}) {
  const seatCount = kind === 'pitch' && [4, 5, 6].includes(saved?.seatCount) ? saved.seatCount : games[kind].seats.length;
  // Persist table choices only. A view may also include the deal seed or engine-only fields.
  const rules = {};
  for (const [name, fallback] of Object.entries(resolveGameRules(kind))) {
    if (kind === 'pitch' && seatCount !== 6 && name === 'stick_dealer') continue;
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

export function gameCaption(kind, { rules: r, seatCount }) {
  const players = `${seatCount} players`;
  switch (kind) {
    case 'pitch':
      return seatCount === 6
        ? `${players} · ${r.six_player_teams === '2v2v2' ? '2 vs 2 vs 2' : '3 vs 3'} · ${pitchName(r)} to ${r.target_score}`
        : `${players} · ${pitchName(r)} to ${r.target_score}`;
    case 'rolling_green':
      return `${players} · ${r.deck_count} decks · 3s to Kings${r.draw_on_knock ? ' · Draw on knock' : ''}`;
    case 'nerts': return `${players} · ${r.nerts_pile_size}-card pile`;
    case 'cribbage': return `${players} · ${r.target_score} holes`;
    case 'bridge': return `${players} · ${r.scoring_mode === 'rubber' ? 'Rubber' : 'Chicago'}`;
    case 'tiles': return r.extra_high_value_tiles ? `${players} · +${r.extra_high_value_tiles} each of Q, Z & X` : players;
  }
}

export function saveSetup(kind, setup) {
  try { localStorage.setItem(key(kind), JSON.stringify(tableSetup(kind, setup))); } catch {}
}
