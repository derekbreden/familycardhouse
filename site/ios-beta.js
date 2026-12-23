(() => {
  'use strict';

  const RELAY_BASE = 'https://fch-relay.derekbreden.workers.dev';
  const TESTFLIGHT_PUBLIC_URL = 'https://testflight.apple.com/join/HebAV6gC';
  const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

  const panelEmail = document.getElementById('panel-email');
  const panelSent = document.getElementById('panel-sent');
  const panelTestflight = document.getElementById('panel-testflight');
  const altToTestflight = document.getElementById('alt-to-testflight');
  const altToEmail = document.getElementById('alt-to-email');

  const form = document.getElementById('beta-form');
  const emailInput = document.getElementById('beta-email');
  const submitBtn = document.getElementById('beta-submit');
  const errorEl = document.getElementById('beta-error');
  const sentEmailEl = document.getElementById('beta-sent-email');
  const resetBtn = document.getElementById('beta-reset');
  const switchToTestflight = document.getElementById('switch-to-testflight');
  const switchToEmail = document.getElementById('switch-to-email');
  const step2EmailInvite = document.getElementById('step2-email-invite');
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
    if (switchToEmail) {
      switchToEmail.textContent = isLive ? 'Get an invite by email' : '← Get an invite by email instead';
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
    panelEmail.hidden = showTestflight || showSent;

    altToTestflight.hidden = showTestflight;
    altToEmail.hidden = !showTestflight;
  }

  function goToEmail(e) {
    if (e) e.preventDefault();
    const hash = isPublicLinkLive() ? '#email-invite' : '';
    history.pushState(null, '', location.pathname + location.search + hash);
    renderView('email');
    if (!sentEmail && emailInput) emailInput.focus();
  }

  function syncFromHash() {
    if (location.hash === '#testflight') {
      renderView('testflight');
    } else if (location.hash === '#email-invite' || location.hash === '#add-me') {
      renderView('email');
    } else {
      renderView(isPublicLinkLive() ? 'testflight' : 'email');
    }
  }

  if (switchToTestflight) {
    switchToTestflight.addEventListener('click', (e) => {
      e.preventDefault();
      const hash = isPublicLinkLive() ? '' : '#testflight';
      history.pushState(null, '', location.pathname + location.search + hash);
      renderView('testflight');
      if (e.detail === 0) switchToEmail?.focus();
    });
  }

  if (switchToEmail) switchToEmail.addEventListener('click', goToEmail);
  if (step2EmailInvite) step2EmailInvite.addEventListener('click', goToEmail);

  if (resetBtn) {
    resetBtn.addEventListener('click', () => {
      sentEmail = '';
      setError('');
      renderView('email');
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
          renderView('email');
          resetBtn?.focus();
          return;
        }
        if (res.status === 429) {
          setError('Too many invites sent just now — try again shortly, or join directly through TestFlight.');
          return;
        }
        if (data.error === 'invalid_email') {
          setError('Enter a valid email address.');
          emailInput?.focus();
          return;
        }
        setError('Could not send just now — try again, or join directly through TestFlight.');
      } catch {
        setError('Could not reach the server — try again, or join directly through TestFlight.');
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
