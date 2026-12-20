import { confirmChoice } from './generated/art.js';

const $ = id => document.getElementById(id);
const bridge = await window.fchNativeReady;

async function join(url, name) {
  $('error').textContent = '';
  try {
    await bridge.openInviteLink(url, name);
  } catch (error) {
    $('error').textContent = error.name === 'InviteLinkError'
      ? 'Use the full invite link your host sent you.' : error.message;
  }
}

function showHouses(houses) {
  $('saved-houses').replaceChildren();
  for (const house of houses) {
    const row = document.createElement('div');
    row.className = 'saved';
    const visit = document.createElement('button');
    visit.type = 'button';
    visit.className = 'plain';
    visit.textContent = house.name;
    const code = house.lastInviteCode;
    const seat = house.seatFragment ? '#' + house.seatFragment : '';
    const url = house.destinationURL || house.origin.displayString + house.housePath + '/join/' + code + seat;
    visit.onclick = () => join(url, house.name);
    const remove = document.createElement('button');
    remove.type = 'button';
    remove.className = 'plain danger';
    remove.textContent = 'Remove';
    remove.onclick = async () => {
      if (await confirmChoice({
        title: 'Remove shortcut?', action: 'Remove shortcut', danger: true,
        message: 'You can return to ' + house.name + ' with an invite link.',
      })) showHouses(await bridge.removeSavedHouse(house.id));
    };
    row.append(visit, remove);
    $('saved-houses').append(row);
  }
}

$('join-form').onsubmit = event => {
  event.preventDefault();
  join($('invite').value);
};
$('demo').onclick = () => join($('demo').dataset.link);
$('demo').disabled = $('join-form').querySelector('button').disabled = false;
showHouses(await bridge.listSavedHouses());
