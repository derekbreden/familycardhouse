import { installFchAndroidBridge } from './generated/bridge.js';

const { App, Preferences, PlayBilling, FchPlayBilling } = window.Capacitor?.Plugins || {};
const table = document.getElementById('menu');

const storage = {
  async get({ key }) {
    const saved = await Preferences?.get({ key });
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
    if (table) window.dispatchEvent(new CustomEvent('fch:join', { detail: invite.destinationURL }));
    else location.assign(invite.destinationURL);
  },
  onInvalidDeepLink(_, error) {
    if (!table && location.hash !== '#join') {
      location.hash = '#join';
    }
    const status = document.getElementById(table ? 'table-feedback' : 'error');
    if (status) {
      status.textContent = error.message;
      status.scrollIntoView({ block: 'nearest' });
    }
  },
});

App?.addListener('backButton', () => {
  const dialog = [...document.querySelectorAll('dialog[open]')].at(-1);
  if (dialog) dialog.close();
  else if (table) table.click();
  else if (location.hash && location.hash !== '#home') document.getElementById('nav-back').click();
  else App.minimizeApp();
});
