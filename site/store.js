(() => {
  'use strict';
  const RELAY_BASE = 'https://fch-relay.derekbreden.workers.dev';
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
          success_url: `${location.origin}/?checkout=success&plan=${encodeURIComponent(plan)}`,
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
          'Live checkout activates once Stripe keys are connected — meanwhile you can inspect and run the full desktop host directly from our GitHub releases.';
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

  const params = new URLSearchParams(location.search);
  if (params.get('checkout') === 'success' && statusEl) {
    statusEl.textContent =
      params.get('plan') === 'managed_monthly'
        ? 'Thank you! Your hosted house is ready — check your email receipt for your house link and admin key.'
        : 'Thank you! Your desktop house receipt is on the way — download Windows or Mac from the releases link below.';
  }
})();
