(() => {
  'use strict';

  const RELAY_BASE = 'https://fch-relay.derekbreden.workers.dev';
  // Paste the live Apple TestFlight External Public Link (https://testflight.apple.com/join/...)
  // once Beta App Review approves the first external build. Leaving this empty keeps the final
  // "Open in TestFlight" button cleanly disabled while Step 1 (Get TestFlight) and email invites work.
  const TESTFLIGHT_PUBLIC_URL = '';
  const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

  const panelDerek = document.getElementById('panel-derek');
  const panelSent = document.getElementById('panel-sent');
  const panelTestflight = document.getElementById('panel-testflight');
  const altToTestflight = document.getElementById('alt-to-testflight');
  const altToDerek = document.getElementById('alt-to-derek');

  const form = document.getElementById('beta-form');
  const emailInput = document.getElementById('beta-email');
  const submitBtn = document.getElementById('beta-submit');
  const errorEl = document.getElementById('beta-error');
  const sentEmailEl = document.getElementById('beta-sent-email');
  const resetBtn = document.getElementById('beta-reset');
  const switchToTestflight = document.getElementById('switch-to-testflight');
  const switchToDerek = document.getElementById('switch-to-derek');
  const step2AskDerek = document.getElementById('step2-ask-derek');
  const returnNote = document.getElementById('beta-return-note');

  const step2Pending = document.getElementById('testflight-step2-pending');
  const step2Live = document.getElementById('testflight-step2-live');
  const openDisabledBtn = document.getElementById('testflight-open-disabled');
  const openLiveLink = document.getElementById('testflight-open-link');

  let sentEmail = '';

  const fromTable = new URLSearchParams(location.search).get('from') === 'table';
  if (returnNote && fromTable) returnNote.hidden = false;

  function isPublicLinkLive() {
    const liveUrl = TESTFLIGHT_PUBLIC_URL.trim();
    return /^https:\/\/testflight\.apple\.com\/join\/[A-Za-z0-9]+$/i.test(liveUrl);
  }

  function syncPublicLink() {
    const liveUrl = TESTFLIGHT_PUBLIC_URL.trim();
    const isLive = isPublicLinkLive();
    if (step2Pending) step2Pending.hidden = isLive;
    if (step2Live) step2Live.hidden = !isLive;
    if (openDisabledBtn) openDisabledBtn.hidden = isLive;
    if (openLiveLink) {
      openLiveLink.href = isLive ? liveUrl : '#';
      openLiveLink.hidden = !isLive;
    }
    if (switchToTestflight) {
      switchToTestflight.textContent = isLive ? '← Back to TestFlight' : 'Join directly through TestFlight';
    }
    if (switchToDerek) {
      switchToDerek.textContent = isLive ? 'Have Derek email me an invite' : '← Have Derek invite me instead';
    }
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
    const showTestflight = mode === 'testflight';
    const showSent = !showTestflight && Boolean(sentEmail);

    panelTestflight.hidden = !showTestflight;
    panelSent.hidden = !showSent;
    panelDerek.hidden = showTestflight || showSent;

    altToTestflight.hidden = showTestflight;
    altToDerek.hidden = !showTestflight;
  }

  function goToDerek(e) {
    if (e) e.preventDefault();
    const hash = isPublicLinkLive() ? '#add-me' : '';
    history.pushState(null, '', location.pathname + location.search + hash);
    renderView('derek');
    if (!sentEmail && emailInput) emailInput.focus();
  }

  function syncFromHash() {
    if (location.hash === '#testflight') {
      renderView('testflight');
    } else if (location.hash === '#add-me') {
      renderView('derek');
    } else {
      renderView(isPublicLinkLive() ? 'testflight' : 'derek');
    }
  }

  if (switchToTestflight) {
    switchToTestflight.addEventListener('click', (e) => {
      e.preventDefault();
      const hash = isPublicLinkLive() ? '' : '#testflight';
      history.pushState(null, '', location.pathname + location.search + hash);
      renderView('testflight');
    });
  }

  if (switchToDerek) switchToDerek.addEventListener('click', goToDerek);
  if (step2AskDerek) step2AskDerek.addEventListener('click', goToDerek);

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
        setError('Enter a valid email address.');
        emailInput?.focus();
        return;
      }

      const prevLabel = submitBtn.textContent;
      submitBtn.disabled = true;
      submitBtn.textContent = 'Sending…';

      try {
        const res = await fetch(`${RELAY_BASE}/v1/ios-beta/request`, {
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
        setError('Could not send just now — try again in a moment.');
      } catch {
        setError('Could not reach the server — try again in a moment.');
      } finally {
        submitBtn.disabled = false;
        submitBtn.textContent = prevLabel;
      }
    });
  }

  syncPublicLink();
  window.addEventListener('hashchange', syncFromHash);
  window.addEventListener('popstate', syncFromHash);
  syncFromHash();
})();
