import './illustrations.mjs';
import { applyPrefs, element, loadPrefs, openDeck, sheet } from '../settings.js';
import { openRules, pitchName, summarizeRules } from '../rules-ui.js';
import { games } from './engine.mjs';
import { loadSetup, saveSetup } from './setup.mjs';
export { confirmChoice } from '../settings.js';

const playStyles = document.getElementById('solo-style');
const deckButton = document.getElementById('my-deck'), rulesButton = document.getElementById('house-rules');
const choices = [...document.querySelectorAll('#solo a[href*="?game="]')];

function caption(kind, { rules: r, seatCount }) {
  switch (kind) {
    case 'pitch': return `${seatCount} players · ${pitchName(r)} to ${r.target_score}`;
    case 'nerts': return `${r.nerts_pile_size}-card pile · To ${r.target_score}`;
    case 'rolling_green': return `${r.deck_count} decks · ${r.hand_size} cards each`;
    case 'cribbage': return `${r.target_score} holes · ${r.scoring_mode === 'count_aloud' ? 'Count aloud' : 'Automatic'}`;
    case 'tiles': return r.extra_high_value_tiles
      ? `+${r.extra_high_value_tiles} each of Q, Z & X` : 'Two-player crossword';
    case 'bridge': return r.scoring_mode === 'rubber' ? 'Rubber · 4 players' : 'Chicago · 4 players';
  }
}

function refresh() {
  for (const link of choices) {
    const kind = new URL(link.href).searchParams.get('game');
    link.querySelector('small').textContent = caption(kind, loadSetup(kind));
  }
}

function chooseRules() {
  const { dialog, body } = sheet('solo-rules', 'House Rules');
  for (const [kind, game] of Object.entries(games)) {
    const button = element('button', 'sheet-link');
    const label = element('span', '', game.name);
    const summary = element('span', 'muted');
    const describe = () => {
      const { rules, seatCount } = loadSetup(kind);
      const players = kind === 'pitch' ? `${seatCount}-handed · ` : '';
      summary.textContent = players + summarizeRules(kind, rules, seatCount);
    };
    describe();
    label.append(summary);
    button.append(label);
    button.onclick = () => openRules({
      kind, name: game.name, ...loadSetup(kind), solo: true, saveLabel: 'Save',
      onSave(rules, seatCount) {
        saveSetup(kind, { rules, seatCount });
        describe();
        refresh();
      },
    });
    body.append(button);
  }
  dialog.showModal();
}

async function showShelf(event) {
  if (playStyles) {
    playStyles.disabled = location.hash !== '#solo';
    if (playStyles.disabled) {
      for (const dialog of document.querySelectorAll('dialog.sheet[open]')) dialog.close();
      return;
    }
  }
  const bridge = await window.fchNativeReady;
  if (event?.persisted) await bridge?.getPersonalPrefs();
  applyPrefs(loadPrefs());
  refresh();
  deckButton.disabled = rulesButton.disabled = false;
}
deckButton.onclick = () => openDeck({ solo: Boolean(playStyles) });
rulesButton.onclick = chooseRules;
window.addEventListener('pageshow', showShelf);
window.addEventListener('hashchange', showShelf);
showShelf();
