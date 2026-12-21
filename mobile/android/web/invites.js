import { confirmChoice } from './generated/art.js';

const $ = id => document.getElementById(id);
const bridge = await window.fchNativeReady;

const VIEWS = {
  home: $('home'),
  solo: $('solo'),
  cloud: $('cloud'),
  join: $('join'),
};

function currentViewFromHash() {
  const key = location.hash.replace(/^#/, '');
  return key === 'family' || Object.hasOwn(VIEWS, key) ? key : 'home';
}

function renderView(name) {
  const active = name === 'family' ? 'home' : name;
  document.body.dataset.view = name;
  VIEWS.home.setAttribute('aria-labelledby', name === 'family' ? 'family-title' : 'home-title');
  for (const [key, section] of Object.entries(VIEWS)) {
    section.hidden = key !== active;
  }
  const back = $('nav-back');
  back.hidden = name === 'home';
  back.querySelector('span').textContent = name === 'family' ? 'Play' :
    history.state?.from === 'family' ? 'Back' : 'Home';
  window.scrollTo(0, 0);
}

function navigateTo(view) {
  if (currentViewFromHash() !== view) {
    history.pushState({ from: currentViewFromHash() }, '', '#' + view);
  }
  renderView(view);
}

function houseDestinationURL(house) {
  const code = house.lastInviteCode;
  const seat = house.seatFragment ? '#' + house.seatFragment : '';
  return house.destinationURL || house.origin.displayString + house.housePath + '/join/' + code + seat;
}

async function join(url, name) {
  $('error').textContent = '';
  try {
    await bridge.openInviteLink(url, name);
  } catch (error) {
    if (document.body.dataset.view !== 'join') {
      navigateTo('join');
    }
    $('error').textContent = error.name === 'InviteLinkError'
      ? 'Use the full invite link your host sent you.' : error.message;
  }
}

function renderReturningHouse(houses) {
  const container = $('returning-house');
  container.replaceChildren();
  if (!houses.length) {
    container.hidden = true;
    return;
  }
  const latest = houses[0];
  const card = document.createElement('button');
  card.type = 'button';
  card.className = 'returning-card';
  card.onclick = () => join(houseDestinationURL(latest), latest.name);

  const meta = document.createElement('span');
  meta.className = 'returning-meta';

  const dot = document.createElement('span');
  dot.className = 'returning-dot';
  dot.setAttribute('aria-hidden', 'true');

  const text = document.createElement('span');
  text.className = 'returning-text';

  const title = document.createElement('span');
  title.className = 'returning-name';
  title.textContent = latest.name;

  const sub = document.createElement('span');
  sub.className = 'returning-sub';
  sub.textContent = 'Return to family table';

  text.append(title, sub);
  meta.append(dot, text);

  const chevron = document.createElement('span');
  chevron.className = 'returning-chevron';
  chevron.setAttribute('aria-hidden', 'true');
  chevron.textContent = '›';

  card.append(meta, chevron);
  container.append(card);
  container.hidden = false;
}

function showHouses(houses) {
  renderReturningHouse(houses);

  const list = $('saved-houses');
  list.replaceChildren();
  if (!houses.length) return;

  const heading = document.createElement('p');
  heading.className = 'saved-heading';
  heading.textContent = 'Saved tables';
  list.append(heading);

  for (const house of houses) {
    const row = document.createElement('div');
    row.className = 'saved';
    const visit = document.createElement('button');
    visit.type = 'button';
    visit.className = 'plain';
    visit.textContent = house.name;
    visit.onclick = () => join(houseDestinationURL(house), house.name);

    const remove = document.createElement('button');
    remove.type = 'button';
    remove.className = 'plain danger';
    remove.textContent = 'Remove';
    remove.onclick = async () => {
      if (await confirmChoice({
        title: 'Remove shortcut?',
        action: 'Remove shortcut',
        danger: true,
        message: 'You can return to ' + house.name + ' with an invite link.',
      })) {
        showHouses(await bridge.removeSavedHouse(house.id));
      }
    };
    row.append(visit, remove);
    list.append(row);
  }
}

async function handleCloudSubscribe() {
  const button = $('subscribe-cloud');
  const status = $('cloud-status');
  const productId = button.dataset.productId || 'fch_cloud_house_monthly';
  const originalLabel = button.textContent;

  button.disabled = true;
  button.textContent = 'Connecting to Google Play…';
  status.className = 'cloud-status';
  status.replaceChildren();

  try {
    const result = await window.fchNative?.subscribeCloudHouse?.({ productId });
    if (!result) {
      status.textContent =
        'Google Play subscriptions open once Always-on house is active in Google Play. Play all six games offline right now, or join a family invite link for free.';
      return;
    }

    if (result.status === 'error') {
      status.classList.add('is-error');
    }

    const msg = document.createElement('span');
    msg.textContent = result.message;
    status.append(msg);

    if (result.status === 'provisioned') {
      showHouses(await bridge.listSavedHouses());
      if (result.inviteUrl) {
        const openBtn = document.createElement('button');
        openBtn.type = 'button';
        openBtn.className = 'cloud-open-house';
        openBtn.textContent = 'Open your house';
        openBtn.onclick = () => join(result.inviteUrl, 'Always-on house');
        status.append(openBtn);
      }
    }
  } catch (error) {
    status.classList.add('is-error');
    status.textContent = error?.message || 'Couldn’t start Google Play subscription.';
  } finally {
    button.disabled = false;
    button.textContent = originalLabel;
  }
}

$('open-play').onclick = () => navigateTo('solo');
$('open-family').onclick = () => navigateTo('family');
$('open-cloud').onclick = () => navigateTo('cloud');
$('open-join').onclick = () => navigateTo('join');
$('nav-back').onclick = () => {
  if (history.state?.from) history.back();
  else location.replace(currentViewFromHash() === 'family' ? '#solo' : '#home');
};
$('subscribe-cloud').onclick = () => void handleCloudSubscribe();

$('join-form').onsubmit = event => {
  event.preventDefault();
  join($('invite').value);
};

$('join-form').querySelector('button').disabled = false;

async function applyLocalizedCloudPrice() {
  const params = new URLSearchParams(location.search);
  let label = params.get('price');
  if (!label && typeof bridge.getCloudProductOffer === 'function') {
    try {
      const offer = await bridge.getCloudProductOffer({ productId: 'fch_cloud_house_monthly' });
      if (offer?.formattedPrice) {
        label = offer.formattedPrice.includes('/') ? offer.formattedPrice : `${offer.formattedPrice} / month`;
      }
    } catch {
      // Keep default fallback label
    }
  }
  if (!label) return;
  const cardPrice = document.querySelector('#open-cloud .host-price');
  const detailPrice = document.querySelector('#cloud .cloud-price');
  const subscribeBtn = $('subscribe-cloud');
  if (label === 'none') {
    if (cardPrice) cardPrice.textContent = 'Play anytime';
    if (detailPrice) detailPrice.hidden = true;
    if (subscribeBtn) subscribeBtn.textContent = 'Subscribe';
    return;
  }
  if (cardPrice) cardPrice.textContent = label;
  if (detailPrice) detailPrice.textContent = label;
  if (subscribeBtn) subscribeBtn.textContent = `Subscribe · ${label}`;
}

window.addEventListener('hashchange', () => renderView(currentViewFromHash()));
renderView(currentViewFromHash());
void applyLocalizedCloudPrice();
showHouses(await bridge.listSavedHouses());
