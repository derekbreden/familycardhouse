(() => {
  'use strict';

  const RELAY_BASE = 'https://fch-relay.derekbreden.workers.dev';
  const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

  const panelDerek = document.getElementById('panel-derek');
  const panelSent = document.getElementById('panel-sent');
  const panelGroup = document.getElementById('panel-group');
  const altToGroup = document.getElementById('alt-to-group');
  const altToDerek = document.getElementById('alt-to-derek');

  const form = document.getElementById('beta-form');
  const emailInput = document.getElementById('beta-email');
  const submitBtn = document.getElementById('beta-submit');
  const errorEl = document.getElementById('beta-error');
  const sentEmailEl = document.getElementById('beta-sent-email');
  const resetBtn = document.getElementById('beta-reset');
  const switchToGroup = document.getElementById('switch-to-group');
  const switchToDerek = document.getElementById('switch-to-derek');
  const returnNote = document.getElementById('beta-return-note');

  let sentEmail = '';

  if (returnNote && new URLSearchParams(location.search).get('from') === 'table') {
    returnNote.hidden = false;
  }

  function setError(message) {
    if (!errorEl) return;
    if (!message) {
      errorEl.textContent = '';
      errorEl.hidden = true;
      return;
    }
    errorEl.textContent = message;
    errorEl.hidden = false;
  }

  function renderView(mode) {
    const showGroup = mode === 'group';
    const showSent = !showGroup && Boolean(sentEmail);

    panelGroup.hidden = !showGroup;
    panelSent.hidden = !showSent;
    panelDerek.hidden = showGroup || showSent;

    altToGroup.hidden = showGroup;
    altToDerek.hidden = !showGroup;
  }

  function syncFromHash() {
    if (location.hash === '#google-group') {
      renderView('group');
    } else {
      renderView('derek');
    }
  }

  if (switchToGroup) {
    switchToGroup.addEventListener('click', (e) => {
      e.preventDefault();
      history.pushState(null, '', location.pathname + location.search + '#google-group');
      renderView('group');
    });
  }

  if (switchToDerek) {
    switchToDerek.addEventListener('click', (e) => {
      e.preventDefault();
      history.pushState(null, '', location.pathname + location.search);
      renderView('derek');
      if (!sentEmail && emailInput) emailInput.focus();
    });
  }

  if (resetBtn) {
    resetBtn.addEventListener('click', () => {
      sentEmail = '';
      setError('');
      renderView('derek');
      if (emailInput) {
        emailInput.value = '';
        emailInput.focus();
      }
    });
  }

  if (form) {
    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      setError('');

      const email = (emailInput?.value || '').trim().toLowerCase();
      if (!EMAIL_RE.test(email)) {
        setError('Enter a valid Google Play email address.');
        emailInput?.focus();
        return;
      }

      const prevLabel = submitBtn.textContent;
      submitBtn.disabled = true;
      submitBtn.textContent = 'Sending…';

      try {
        const res = await fetch(`${RELAY_BASE}/v1/android-beta/request`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ email }),
        });
        const data = await res.json().catch(() => ({}));
        if (res.ok && data.ok) {
          sentEmail = data.email || email;
          if (sentEmailEl) sentEmailEl.textContent = sentEmail;
          renderView('derek');
          return;
        }
        setError('Could not send just now — try again, or join through Google Groups below.');
      } catch {
        setError('Could not reach the server — try again, or join through Google Groups below.');
      } finally {
        submitBtn.disabled = false;
        submitBtn.textContent = prevLabel;
      }
    });
  }

  window.addEventListener('hashchange', syncFromHash);
  window.addEventListener('popstate', syncFromHash);
  syncFromHash();
})();
