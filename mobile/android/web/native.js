import { installFchAndroidBridge } from './generated/bridge.js';

const { App, Preferences } = window.Capacitor?.Plugins || {};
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

window.fchNativeReady = installFchAndroidBridge(window, {
  storage,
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
    const status = document.getElementById(table ? 'table-feedback' : 'error');
    status.textContent = error.message;
    status.scrollIntoView({ block: 'nearest' });
  },
});

App?.addListener('backButton', () => {
  const dialog = [...document.querySelectorAll('dialog[open]')].at(-1);
  if (dialog) dialog.close();
  else if (table) table.click();
  else App.minimizeApp();
});
