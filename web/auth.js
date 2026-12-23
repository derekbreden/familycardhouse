// Passkey (WebAuthn) and Apple/Google OAuth client helpers for Always-on Cloud Houses.

export function supportsPasskeys() {
  return Boolean(
    typeof window !== 'undefined'
    && window.PublicKeyCredential
    && navigator.credentials?.create
    && navigator.credentials?.get,
  );
}

export function bytesToB64u(input) {
  const bytes = input instanceof Uint8Array ? input : new Uint8Array(input);
  let bin = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

export function b64uToBytes(b64u) {
  const pad = (4 - (b64u.length % 4)) % 4;
  const b64 = b64u.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat(pad);
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

export function defaultDeviceLabel() {
  const ua = navigator.userAgent || '';
  if (/iPhone/i.test(ua)) return 'iPhone Passkey';
  if (/iPad/i.test(ua) || (/Macintosh/i.test(ua) && navigator.maxTouchPoints > 1)) return 'iPad Passkey';
  if (/Macintosh|Mac OS/i.test(ua)) return 'Mac Passkey';
  if (/Windows/i.test(ua)) return 'Windows Passkey';
  if (/Android/i.test(ua)) return 'Android Passkey';
  return 'Passkey';
}

export async function registerPasskey(apiJson, { label = defaultDeviceLabel(), guestName = '' } = {}) {
  if (!supportsPasskeys()) {
    throw new Error('Passkeys aren’t supported in this browser.');
  }
  const opts = await apiJson('/api/auth/passkey/register/options', 'POST', {
    label,
    ...(guestName ? { guest_name: guestName } : {}),
  });
  const publicKey = {
    challenge: b64uToBytes(opts.challenge),
    rp: opts.rp,
    user: {
      id: b64uToBytes(opts.user.id),
      name: opts.user.name,
      displayName: opts.user.displayName,
    },
    pubKeyCredParams: opts.pubKeyCredParams,
    authenticatorSelection: opts.authenticatorSelection,
    attestation: opts.attestation || 'none',
    timeout: opts.timeout || 60000,
    excludeCredentials: (opts.excludeCredentials || []).map(c => ({
      type: c.type || 'public-key',
      id: b64uToBytes(c.id),
    })),
  };

  let cred;
  try {
    cred = await navigator.credentials.create({ publicKey });
  } catch (err) {
    if (err?.name === 'NotAllowedError' || err?.name === 'AbortError') {
      return { cancelled: true };
    }
    if (err?.name === 'InvalidStateError') {
      throw new Error('This device already has a passkey for your chair.');
    }
    throw new Error('Couldn’t create a passkey on this device.');
  }
  if (!cred?.response) return { cancelled: true };

  const payload = {
    challenge: opts.challenge,
    label,
    credential: {
      id: cred.id,
      rawId: bytesToB64u(cred.rawId),
      type: cred.type,
      response: {
        clientDataJSON: bytesToB64u(cred.response.clientDataJSON),
        attestationObject: bytesToB64u(cred.response.attestationObject),
      },
    },
  };
  return apiJson('/api/auth/passkey/register/verify', 'POST', payload);
}

export async function signInWithPasskey(apiJson) {
  if (!supportsPasskeys()) {
    throw new Error('Passkeys aren’t supported in this browser.');
  }
  const opts = await apiJson('/api/auth/passkey/login/options', 'POST', {});
  const publicKey = {
    challenge: b64uToBytes(opts.challenge),
    rpId: opts.rpId,
    timeout: opts.timeout || 60000,
    userVerification: opts.userVerification || 'preferred',
  };

  let cred;
  try {
    cred = await navigator.credentials.get({ publicKey });
  } catch (err) {
    if (err?.name === 'NotAllowedError' || err?.name === 'AbortError') {
      return { cancelled: true };
    }
    throw new Error('Couldn’t verify your passkey.');
  }
  if (!cred?.response) return { cancelled: true };

  const payload = {
    challenge: opts.challenge,
    credential: {
      id: cred.id,
      rawId: bytesToB64u(cred.rawId),
      type: cred.type,
      response: {
        clientDataJSON: bytesToB64u(cred.response.clientDataJSON),
        authenticatorData: bytesToB64u(cred.response.authenticatorData),
        signature: bytesToB64u(cred.response.signature),
        ...(cred.response.userHandle ? { userHandle: bytesToB64u(cred.response.userHandle) } : {}),
      },
    },
  };
  return apiJson('/api/auth/passkey/login/verify', 'POST', payload);
}

export function buildOAuthStartUrl({ provider, authOrigin, houseTarget, mode = 'porch', linkTicket = '' }) {
  const base = (authOrigin || 'https://relay.familycardhouse.com').replace(/\/+$/, '');
  const params = new URLSearchParams({
    house: houseTarget,
    mode,
    platform: 'web',
    return_origin: location.origin,
  });
  if (linkTicket) params.set('link_ticket', linkTicket);
  return `${base}/v1/auth/${encodeURIComponent(provider)}/start?${params.toString()}`;
}
