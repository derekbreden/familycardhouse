import './illustrations.mjs';
import './opening.mjs';
import { pitchFan } from '../games/pitch-deck.js';
import { parseInviteLink } from '../../mobile/android/src/invite.ts';
import { applyPrefs, element, loadPrefs, openSettings, sheet } from '../settings.js';
import { gamePiece, openRules, summarizeRules } from '../rules-ui.js';
import { games } from './engine.mjs';
import { gameCaption, loadSetup, saveSetup } from './setup.mjs';
export { confirmChoice } from '../settings.js';

const playStyles = document.getElementById('solo-style');
const settingsButton = document.getElementById('settings'), rulesButton = document.getElementById('house-rules');
const choices = [...document.querySelectorAll('#solo a[href*="?game="]')];
const backHome = document.querySelector('#solo .back-home');
const join = document.getElementById('join-table');
let prevHash = location.hash;
let cameFromHome = false;

if (backHome) {
  backHome.addEventListener('click', (event) => {
    if (cameFromHome && history.length > 1) {
      event.preventDefault();
      cameFromHome = false;
      history.back();
    }
  });
}

if (join) {
  const invite = document.getElementById('invite-link');
  const error = document.getElementById('invite-error');
  join.hidden = false;
  invite.oninput = () => { error.textContent = ''; };
  join.onsubmit = event => {
    event.preventDefault();
    try {
      const { destinationURL } = parseInviteLink(invite.value);
      invite.value = '';
      location.assign(destinationURL);
    } catch {
      error.textContent = 'Paste the whole link your host sent you.';
      invite.focus();
    }
  };
}

function refresh() {
  for (const link of choices) {
    const kind = new URL(link.href).searchParams.get('game');
    const setup = loadSetup(kind);
    const fan = link.querySelector('[data-art="pitch"]');
    if (fan) fan.innerHTML = pitchFan(setup.rules);
    const [players, ...details] = gameCaption(kind, setup).split(' · ');
    const variant = details.join(' · ');
    const caption = link.querySelector('small');
    caption.textContent = players;
    if (variant) caption.append(' · ', element('span', 'variation', variant));
  }
}

const ART_KEYS = {
  pitch: 'pitch',
  rolling_green: 'wash',
  nerts: 'nerts',
  cribbage: 'crib',
  bridge: 'bridge',
  tiles: 'tiles',
};

function chooseRules() {
  const { dialog, body } = sheet('solo-rules', 'House Rules');
  const list = element('div', 'rules-index-list');
  for (const [kind, game] of Object.entries(games)) {
    const button = element('button', 'sheet-link rules-game-row');
    button.type = 'button';
    const artKey = ART_KEYS[kind] || kind;
    const art = element('span', 'art');
    art.dataset.art = artKey;
    art.setAttribute('aria-hidden', 'true');
    const fillArt = (setup) => {
      if (kind === 'pitch') {
        art.innerHTML = pitchFan(setup.rules);
        return;
      }
      const shelfArt = document.querySelector(`#solo [data-art="${artKey}"]`);
      if (shelfArt?.innerHTML) art.innerHTML = shelfArt.innerHTML;
      else art.replaceChildren(gamePiece(kind, setup.rules));
    };
    const label = element('span', 'rules-game-copy');
    const title = element('strong', 'rules-game-name', game.name);
    const summary = element('span', 'muted');
    const describe = () => {
      const setup = loadSetup(kind);
      const { rules, seatCount } = setup;
      const players = kind === 'pitch' ? `${seatCount}-handed · ` : '';
      summary.textContent = players + summarizeRules(kind, rules, seatCount);
      fillArt(setup);
    };
    describe();
    label.append(title, summary);
    button.append(art, label);
    button.onclick = () => openRules({
      kind, name: game.name, ...loadSetup(kind), solo: true, saveLabel: 'Save',
      onSave(rules, seatCount) {
        saveSetup(kind, { rules, seatCount });
        describe();
        refresh();
      },
    });
    list.append(button);
  }
  body.append(list);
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
  settingsButton.disabled = rulesButton.disabled = false;
}
settingsButton.onclick = () => openSettings({ solo: Boolean(playStyles) });
rulesButton.onclick = chooseRules;
function onHashRoute(event) {
  const nextHash = location.hash;
  if (nextHash !== prevHash) {
    cameFromHome = nextHash === '#solo' && (prevHash === '' || prevHash === '#home');
    prevHash = nextHash;
  }
  void showShelf(event);
}
window.addEventListener('pageshow', showShelf);
window.addEventListener('hashchange', onHashRoute);
window.addEventListener('popstate', onHashRoute);
showShelf();
