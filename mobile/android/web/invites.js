import { confirmChoice } from './generated/art.js';
import { savedHouseURL } from './generated/invite.js';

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

let keyboardNav = false;
window.addEventListener('keydown', (event) => {
  if (event.key === 'Tab') {
    keyboardNav = true;
    return;
  }
  const target = event.target;
  const inField = target instanceof HTMLElement &&
    (target.matches('input, textarea, select') || target.isContentEditable);
  if (inField && (event.key === 'Enter' || event.key === ' ' || event.key.startsWith('Arrow'))) {
    return;
  }
  if (event.key === 'Enter' || event.key === ' ' || event.key.startsWith('Arrow')) {
    keyboardNav = true;
  }
}, true);
window.addEventListener('pointerdown', () => {
  keyboardNav = false;
}, true);

function blurPointerFocus() {
  if (keyboardNav) return;
  const doBlur = () => {
    if (keyboardNav) return;
    const activeEl = document.activeElement;
    if (
      activeEl instanceof HTMLElement &&
      activeEl !== document.body &&
      !activeEl.matches('input, textarea, select') &&
      !activeEl.isContentEditable
    ) {
      activeEl.blur();
    }
  };
  doBlur();
  queueMicrotask(doBlur);
}

function renderView(name) {
  if (name !== 'join' && $('invite-scanner').open) $('invite-scanner').close();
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
  const view = VIEWS[active];
  if (keyboardNav) {
    if (view) {
      view.tabIndex = -1;
      view.focus({ preventScroll: true });
    }
  } else if (document.activeElement instanceof HTMLElement && document.activeElement !== document.body) {
    document.activeElement.blur();
  }
  window.scrollTo(0, 0);
}

function navigateTo(view) {
  if (currentViewFromHash() !== view) {
    history.pushState({ from: currentViewFromHash() }, '', '#' + view);
    window.dispatchEvent(new Event('hashchange'));
  } else {
    renderView(view);
  }
}

function returnTo(house) {
  location.assign(savedHouseURL(house));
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
  card.onclick = () => returnTo(latest);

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
    visit.onclick = () => returnTo(house);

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
  const billingAvailable = Boolean(window.fchPlayBillingAvailable);

  status.className = 'cloud-status';
  status.replaceChildren();

  if (!billingAvailable || typeof bridge?.subscribeCloudHouse !== 'function') {
    let message = 'Google Play can’t start a subscription here. You can still play all 6 games offline or join a family table for free.';
    if (typeof bridge?.subscribeCloudHouse === 'function') {
      try {
        const result = await bridge.subscribeCloudHouse({ productId });
        if (result?.message) message = result.message;
      } catch {
        // Keep calm guidance without pretending to connect.
      }
    }
    status.textContent = message;
    return;
  }

  button.disabled = true;
  button.textContent = 'Connecting to Google Play…';

  try {
    const result = await bridge.subscribeCloudHouse({ productId });

    if (result.status === 'error') {
      status.classList.add('is-error');
    }

    const msg = document.createElement('span');
    msg.textContent = result.message;
    status.append(msg);

    if (result.status === 'provisioned') {
      showHouses(await bridge.listSavedHouses());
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
  if (!$('invite').value.trim()) {
    $('invite').focus();
    $('error').textContent = 'Paste the invitation your host sent you.';
    return;
  }
  void join($('invite').value);
};

const invite = $('invite');
function updateLinkActions() {
  $('invite-paste').hidden = Boolean(invite.value) || !navigator.clipboard?.readText;
  $('invite-clear').hidden = !invite.value;
  $('open-invite').hidden = !invite.value && !$('scan-invite').hidden;
}
invite.oninput = () => {
  $('error').textContent = '';
  updateLinkActions();
};
$('invite-clear').onclick = () => {
  invite.value = '';
  invite.oninput();
  invite.focus();
};
$('invite-paste').onclick = async () => {
  try {
    invite.value = (await navigator.clipboard.readText()).trim();
    invite.oninput();
    if (invite.value) return;
  } catch {}
  invite.focus();
  $('error').textContent = 'Touch and hold the field to paste the link.';
};
updateLinkActions();

const scanner = $('invite-scanner');
const preview = scanner.querySelector('video');
let scanning;
function stopCamera() {
  scanning = null;
  preview.srcObject?.getTracks().forEach(track => track.stop());
  preview.srcObject = null;
}
scanner.onclose = () => {
  stopCamera();
  blurPointerFocus();
};
let downOnScannerBackdrop = false;
function isScannerBackdropHit(event) {
  if (event.target !== scanner) return false;
  const rect = scanner.getBoundingClientRect();
  return event.clientX < rect.left || event.clientX > rect.right ||
    event.clientY < rect.top || event.clientY > rect.bottom;
}
scanner.addEventListener('pointerdown', (event) => {
  downOnScannerBackdrop = event.isPrimary && event.button === 0 && isScannerBackdropHit(event);
});
scanner.addEventListener('pointercancel', () => {
  downOnScannerBackdrop = false;
});
scanner.addEventListener('click', (event) => {
  const wasBackdrop = downOnScannerBackdrop;
  downOnScannerBackdrop = false;
  if (!wasBackdrop || !event.detail || !isScannerBackdropHit(event)) return;
  if (scanner.open) scanner.close();
});
scanner.addEventListener('keydown', (event) => {
  if (event.key === 'Escape' && scanner.open) {
    event.preventDefault();
    scanner.close();
  }
});
window.addEventListener('pagehide', stopCamera);
$('scan-cancel').onclick = () => scanner.close();
if (navigator.mediaDevices?.getUserMedia) {
  $('scan-invite').hidden = false;
  $('camera-hint').hidden = true;
  $('invite-label').textContent = 'Paste an invite link';
  updateLinkActions();
}
$('scan-invite').onclick = async () => {
  $('error').textContent = '';
  scanner.tabIndex = -1;
  scanner.showModal();
  if (keyboardNav) {
    $('scan-cancel').focus({ preventScroll: true });
  } else {
    scanner.focus({ preventScroll: true });
  }
  const frame = document.createElement('canvas');
  scanning = frame;
  try {
    // Some Android WebViews crash in the native barcode provider before JS can catch a failure.
    await import('./generated/jsQR.js');
    if (scanning !== frame || !scanner.open) return;
    const context = frame.getContext('2d', { willReadFrequently: true });
    const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' } });
    if (scanning !== frame || !scanner.open) {
      stream.getTracks().forEach(track => track.stop());
      return;
    }
    preview.srcObject = stream;
    await preview.play();
    while (scanning === frame && scanner.open) {
      if (preview.readyState >= 2 && preview.videoWidth && preview.videoHeight) {
        const scale = Math.min(1, 960 / Math.max(preview.videoWidth, preview.videoHeight));
        const width = Math.round(preview.videoWidth * scale);
        const height = Math.round(preview.videoHeight * scale);
        if (frame.width !== width) frame.width = width;
        if (frame.height !== height) frame.height = height;
        context.drawImage(preview, 0, 0, width, height);
        const pixels = context.getImageData(0, 0, width, height);
        const code = window.jsQR(pixels.data, width, height, { inversionAttempts: 'dontInvert' });
        if (code?.data) {
          stopCamera();
          scanner.close();
          await join(code.data);
          return;
        }
      }
      await new Promise(resolve => setTimeout(resolve, 180));
    }
  } catch {
    if (!scanner.open || scanning !== frame) return;
    scanner.close();
    $('error').textContent = 'Camera unavailable. Paste your host’s invitation instead.';
    invite.focus();
  }
};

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

const syncView = () => renderView(currentViewFromHash());
window.addEventListener('hashchange', syncView);
window.addEventListener('popstate', syncView);
renderView(currentViewFromHash());
void applyLocalizedCloudPrice();
showHouses(await bridge.listSavedHouses());
