(() => {
  'use strict';
  const RELAY_BASE = 'https://fch-relay.derekbreden.workers.dev';
  const RELEASES_BASE = 'https://github.com/derekbreden/familycardhouse/releases/latest/download';
  const statusEl = document.getElementById('checkout-status');

  async function startCheckout(plan, button) {
    if (!statusEl) return;
    const prev = button.textContent;
    button.disabled = true;
    button.textContent = 'Opening checkout…';
    statusEl.textContent = '';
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
      if (data.error === 'stripe_not_configured') {
        statusEl.textContent =
          'Checkout is momentarily offline — meanwhile you can inspect the full desktop release on GitHub.';
      } else {
        statusEl.textContent = data.message || 'Checkout is momentarily unavailable. Try again shortly.';
      }
    } catch {
      statusEl.textContent = 'Could not reach the checkout service. Check your connection or try GitHub releases below.';
    } finally {
      button.disabled = false;
      button.textContent = prev;
    }
  }

  for (const btn of document.querySelectorAll('[data-checkout-plan]')) {
    btn.addEventListener('click', () => startCheckout(btn.dataset.checkoutPlan, btn));
  }

  function showDownloadLinks(prefix) {
    if (!statusEl) return;
    statusEl.replaceChildren();
    statusEl.append(document.createTextNode(`${prefix} `));
    const win = document.createElement('a');
    win.href = `${RELEASES_BASE}/FamilyCardHouse-windows-setup.exe`;
    win.textContent = 'Download for Windows';
    const sep = document.createTextNode(' · ');
    const mac = document.createElement('a');
    mac.href = `${RELEASES_BASE}/FamilyCardHouse-mac.dmg`;
    mac.textContent = 'Download for Mac';
    statusEl.append(win, sep, mac);
  }

  const params = new URLSearchParams(location.search);
  if (params.get('checkout') === 'success' && statusEl) {
    const plan = params.get('plan');
    const sessionId = params.get('session_id');
    if (plan === 'managed_monthly' && sessionId && sessionId.startsWith('cs_')) {
      statusEl.textContent = 'Setting up your hosted house…';
      fetch(`${RELAY_BASE}/v1/managed/create`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ stripe_session_id: sessionId }),
      })
        .then((r) => r.json().then((d) => ({ ok: r.ok, d })))
        .then(({ ok, d }) => {
          if (ok && d.house_id) {
            statusEl.textContent = `Your hosted house is ready (${d.house_id}). Save your admin token safely: ${d.admin_token || 'check your house backup'}`;
            history.replaceState(null, '', '/#plans');
          } else {
            statusEl.textContent =
              'Thank you! Your hosted house is provisioned — check your Stripe receipt for your confirmation ID.';
          }
        })
        .catch(() => {
          statusEl.textContent =
            'Thank you! Your hosted house payment succeeded — refresh if your house details did not appear yet.';
        });
    } else if (plan === 'managed_monthly') {
      statusEl.textContent = 'Thank you! Your hosted house is ready.';
    } else {
      showDownloadLinks('Thank you! Your signed desktop installers are ready:');
      history.replaceState(null, '', '/#plans');
    }
  }
})();
