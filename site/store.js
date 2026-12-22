(() => {
  'use strict';
  const RELAY_BASE = 'https://fch-relay.derekbreden.workers.dev';
  const RELEASES_BASE = 'https://github.com/derekbreden/familycardhouse/releases/latest/download';
  const statusEl = document.getElementById('checkout-status');
  if (!statusEl) return;

  function showStatus(...children) {
    statusEl.replaceChildren(...children);
    statusEl.focus({ preventScroll: true });
    statusEl.scrollIntoView({ block: 'center' });
  }

  async function startCheckout(plan, button) {
    const prev = button.textContent;
    button.disabled = true;
    button.textContent = 'Opening checkout…';
    statusEl.replaceChildren();
    button.after(statusEl);
    try {
      const res = await fetch(`${RELAY_BASE}/v1/checkout`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          plan,
          success_url: `${location.origin}/?checkout=success&plan=${encodeURIComponent(plan)}&session_id={CHECKOUT_SESSION_ID}`,
          cancel_url: `${location.origin}/#plans`,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (res.ok && data.url) {
        location.href = data.url;
        return;
      }
      showStatus(data.message || 'Checkout is unavailable. Please try again later.');
    } catch {
      showStatus('Couldn’t reach checkout. Check your connection and try again.');
    } finally {
      button.disabled = false;
      button.textContent = prev;
    }
  }

  for (const btn of document.querySelectorAll('[data-checkout-plan]')) {
    btn.addEventListener('click', () => startCheckout(btn.dataset.checkoutPlan, btn));
  }

  function showDownloadLinks() {
    const win = document.createElement('a');
    win.href = `${RELEASES_BASE}/FamilyCardHouse-windows-setup.exe`;
    win.textContent = 'Download for Windows';
    const mac = document.createElement('a');
    mac.href = `${RELEASES_BASE}/FamilyCardHouse-mac.dmg`;
    mac.textContent = 'Download for Mac';
    showStatus('Your desktop installers are ready.', win, mac);
  }

  async function setUpHouse(sessionId, button) {
    const unconfirmed = 'We couldn’t confirm your house setup. Check your Stripe receipt before paying again.';
    const fail = () => {
      if (button) button.hidden = false;
      showStatus(unconfirmed);
    };
    if (!sessionId?.startsWith('cs_')) return fail();
    showStatus('Setting up your hosted house…');
    try {
      const res = await fetch(`${RELAY_BASE}/v1/managed/create`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ stripe_session_id: sessionId }),
      });
      const data = await res.json();
      if (!res.ok || !/^[A-Za-z0-9_-]{16,64}$/.test(data.house_id || '')) return fail();
      const open = document.createElement('a');
      open.href = RELAY_BASE + '/v1/managed/' + data.house_id + '/';
      open.textContent = 'Open your house';
      open.referrerPolicy = 'no-referrer';
      if (data.admin_token) {
        open.hash = new URLSearchParams({ admin: data.admin_token });
        const save = document.createElement('button');
        save.type = 'button';
        save.className = 'checkout-copy-btn';
        save.textContent = 'Copy private host link';
        save.onclick = async () => {
          try {
            await navigator.clipboard.writeText(open.href);
            save.textContent = 'Private host link copied';
          } catch {
            save.textContent = 'Use Copy Link on “Open your house”';
          }
        };
        showStatus('Keep this link for yourself. Use Invite family inside the house to share a guest link.', open, save);
      } else {
        showStatus('Use the device where you saved your host link.', open);
      }
      history.replaceState(null, '', location.pathname + '#plans');
    } catch {
      fail();
    }
  }

  const params = new URLSearchParams(location.search);
  if (params.get('checkout') !== 'success') return;
  const plan = params.get('plan');
  const button = Array.from(document.querySelectorAll('[data-checkout-plan]'))
    .find(btn => btn.dataset.checkoutPlan === plan);
  if (!button) return;

  window.addEventListener('load', () => {
    button.after(statusEl);
    button.hidden = true;
    if (plan === 'managed_monthly') {
      setUpHouse(params.get('session_id'), button);
    } else {
      history.replaceState(null, '', location.pathname + '#plans');
      showDownloadLinks();
    }
  });
})();
