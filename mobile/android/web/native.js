import { installFchAndroidBridge } from './generated/bridge.js';
import { PERSONAL_PREFS_STORAGE_KEY } from './generated/prefs.js';

const { App, Preferences, PlayBilling, FchPlayBilling } = window.Capacitor?.Plugins || {};
const table = document.getElementById('menu');

// Register a listener before requesting data. Capacitor attaches its reply channel
// to a newly navigated WebView when it handles the page's first plugin message.
App?.addListener('backButton', () => {
  if (window.fchTableBack?.()) return;
  const openDialog = document.querySelector?.('dialog[open]');
  if (openDialog) {
    openDialog.close();
    return;
  }
  if (table) {
    if (!table.disabled) return;
    location.replace('../index.html#solo');
    return;
  }
  if (location.hash && location.hash !== '#home') document.getElementById('nav-back')?.click();
  else App.minimizeApp();
});

async function readSettings() {
  const read = async () => Preferences.get({ key: PERSONAL_PREFS_STORAGE_KEY });
  // A reply can be delivered to the page we just left. Repeat only the read,
  // accepting the first actual result so slow storage never turns into defaults.
  let timer;
  const retry = new Promise(resolve => { timer = setTimeout(() => resolve(read()), 1000); });
  try {
    return await Promise.race([read(), retry]);
  } finally {
    clearTimeout(timer);
  }
}

const storage = {
  async get({ key }) {
    const saved = Preferences && key === PERSONAL_PREFS_STORAGE_KEY
      ? await readSettings() : await Preferences?.get({ key });
    return saved?.value != null ? saved : { value: localStorage.getItem(key) };
  },
  async set({ key, value }) {
    if (Preferences) await Preferences.set({ key, value });
    else localStorage.setItem(key, value);
  },
  async remove({ key }) {
    await Preferences?.remove({ key });
    localStorage.removeItem(key);
  },
};

const rawBilling = PlayBilling || FchPlayBilling;
const billing = rawBilling && typeof rawBilling.purchaseSubscription === 'function'
  ? rawBilling
  : undefined;
window.fchPlayBillingAvailable = Boolean(billing);

window.fchNativeReady = installFchAndroidBridge(window, {
  storage,
  billing,
  app: App && {
    addListener: (...args) => App.addListener(...args),
    async getLaunchUrl() {
      if (table || sessionStorage.getItem('app-open')) return;
      sessionStorage.setItem('app-open', '1');
      return App.getLaunchUrl();
    },
  },
  onNavigateToHouse(invite) {
    if (table && !table.disabled) window.dispatchEvent(new CustomEvent('fch:join', { detail: invite.destinationURL }));
    else location.assign(invite.destinationURL);
  },
  onInvalidDeepLink(_, error) {
    if (!table && location.hash !== '#join') {
      location.hash = '#join';
    }
    const status = document.getElementById(table ? 'table-feedback' : 'error');
    if (status) {
      status.textContent = error.name === 'InviteLinkError'
        ? 'Open the full invitation your host sent you, or scan their QR code.' : error.message;
      status.scrollIntoView({ block: 'nearest' });
    }
  },
});
