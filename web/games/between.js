// Shared Between Hands & "While we visit" physical deck, riffle shuffle, and King of Hearts tuck box.
// Keeps active games flowing smoothly (score settle -> observable shuffle -> seamless deal)
// and gives finished tables & live lobbies a warm felt deck to shuffle while visiting on the call.

import { portrait, heart } from './prints.js';
import { roadBack, nertsBack } from './pitch-deck.js';
import { prefersReducedMotion } from './common.js';

const DOUBLE_TAKE_STORAGE_KEY = 'fch_between_double_take_v1';

// Subtle synthesized papery riffle acoustics (strictly post-gesture, soft warm linen brush)
let sharedAudioCtx = null;
let noiseBuf = null;

function getAudioCtx() {
  if (prefersReducedMotion()) return null;
  if (typeof window === 'undefined') return null;
  const AC = window.AudioContext || window.webkitAudioContext;
  if (!AC) return null;
  try {
    if (!sharedAudioCtx) sharedAudioCtx = new AC();
    if (sharedAudioCtx.state === 'suspended') {
      sharedAudioCtx.resume().catch(() => {});
    }
    if (sharedAudioCtx.state !== 'running') return null;
    if (!noiseBuf) {
      const len = Math.floor(sharedAudioCtx.sampleRate * 0.04);
      noiseBuf = sharedAudioCtx.createBuffer(1, len, sharedAudioCtx.sampleRate);
      const data = noiseBuf.getChannelData(0);
      let last = 0;
      for (let i = 0; i < len; i++) {
        const w = Math.random() * 2 - 1;
        last = (last + 0.09 * w) / 1.09;
        data[i] = last * 2.4;
      }
    }
    return sharedAudioCtx;
  } catch {
    return null;
  }
}

export function unlockShuffleAudio() {
  if (prefersReducedMotion() || typeof window === 'undefined') return;
  const AC = window.AudioContext || window.webkitAudioContext;
  if (!AC) return;
  try {
    if (!sharedAudioCtx) sharedAudioCtx = new AC();
    if (sharedAudioCtx.state === 'suspended') sharedAudioCtx.resume().catch(() => {});
  } catch {}
}

function playPaperLeafSound(pitchShift = 1, gainScale = 1) {
  const ctx = getAudioCtx();
  if (!ctx || !noiseBuf) return;
  try {
    const now = ctx.currentTime;
    const src = ctx.createBufferSource();
    src.buffer = noiseBuf;
    src.playbackRate.value = 0.88 + pitchShift * 0.28;

    const filter = ctx.createBiquadFilter();
    filter.type = 'bandpass';
    filter.frequency.value = 1750 + pitchShift * 520;
    filter.Q.value = 1.6;

    const gain = ctx.createGain();
    const peak = 0.028 * gainScale;
    gain.gain.setValueAtTime(0.0001, now);
    gain.gain.linearRampToValueAtTime(peak, now + 0.004);
    gain.gain.exponentialRampToValueAtTime(0.0001, now + 0.026);

    src.connect(filter);
    filter.connect(gain);
    gain.connect(ctx.destination);
    src.start(now);
    src.stop(now + 0.03);
  } catch {}
}

function playSquareTapSound() {
  const ctx = getAudioCtx();
  if (!ctx || !noiseBuf) return;
  try {
    const now = ctx.currentTime;
    const src = ctx.createBufferSource();
    src.buffer = noiseBuf;
    src.playbackRate.value = 0.65;

    const filter = ctx.createBiquadFilter();
    filter.type = 'lowpass';
    filter.frequency.value = 540;

    const gain = ctx.createGain();
    gain.gain.setValueAtTime(0.0001, now);
    gain.gain.linearRampToValueAtTime(0.036, now + 0.005);
    gain.gain.exponentialRampToValueAtTime(0.0001, now + 0.036);

    src.connect(filter);
    filter.connect(gain);
    gain.connect(ctx.destination);
    src.start(now);
    src.stop(now + 0.038);
  } catch {}
}

export function loadDoubleTakePref() {
  if (prefersReducedMotion()) return false;
  try {
    const raw = localStorage.getItem(DOUBLE_TAKE_STORAGE_KEY);
    if (raw === 'false' || raw === '0') return false;
  } catch {}
  return true;
}

export function saveDoubleTakePref(enabled) {
  try {
    localStorage.setItem(DOUBLE_TAKE_STORAGE_KEY, enabled ? 'true' : 'false');
  } catch {}
}

// MARK: - Open King of Hearts Tuck Box with Reactive "Double Take" Eyes

let boxSerial = 0;

export function buildKingTuckBoxSvg({ doubleTake = true } = {}) {
  const id = `fch-box-${++boxSerial}`;
  // Reuse the authentic House Deck King of Hearts portrait and add reactive wide-eye overlay
  // aligned cleanly inside his glasses (portrait space: translate(31 22) scale(.4) -> king group translate(46 37) scale(.88))
  const kingArt = portrait('king', 'hearts');
  return `<svg class="fch-tuck-svg" viewBox="0 0 220 318" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
    <defs>
      <linearGradient id="${id}-side" x1="0" y1="0" x2="1" y2="1">
        <stop offset="0%" stop-color="#c93629"/>
        <stop offset="100%" stop-color="#8c1e16"/>
      </linearGradient>
      <linearGradient id="${id}-flap" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stop-color="#fff8e8"/>
        <stop offset="100%" stop-color="#f2dfb8"/>
      </linearGradient>
      <linearGradient id="${id}-face" x1="0" y1="0" x2="0.15" y2="1">
        <stop offset="0%" stop-color="#fff9eb"/>
        <stop offset="100%" stop-color="#f8ebd0"/>
      </linearGradient>
      <clipPath id="${id}-box-clip">
        <rect x="18" y="42" width="184" height="258" rx="9"/>
      </clipPath>
    </defs>

    <!-- Open top tuck flap rising behind the box -->
    <path d="M32 45 L39 14 Q42 5 54 5 L166 5 Q178 5 181 14 L188 45 Z"
      fill="url(#${id}-flap)" stroke="#d4ba8b" stroke-width="1.6"/>
    <path d="M46 16 H174" stroke="rgba(165, 128, 72, 0.28)" stroke-width="1.2" stroke-linecap="round"/>

    <!-- Subtle 3D crimson side wall thickness -->
    <path d="M18 52 L11 58 L11 297 Q11 307 21 307 L193 307 L200 299 L18 299 Z"
      fill="url(#${id}-side)"/>
    <path d="M202 52 L207 57 L207 294 Q207 302 199 305 L193 307 L200 298 Z"
      fill="#751710"/>

    <!-- Main linen box front -->
    <rect x="18" y="42" width="184" height="258" rx="9" fill="url(#${id}-face)" stroke="#c7392b" stroke-width="2.2"/>
    <rect x="24" y="48" width="172" height="246" rx="6" fill="none" stroke="#c7392b" stroke-width="1.15" opacity="0.65"/>

    <!-- Crimson thumb notch at top edge -->
    <path d="M84 42 A26 21 0 0 0 136 42 Z" fill="#9c2219"/>
    <path d="M84 42 A26 21 0 0 0 136 42" fill="none" stroke="#c7392b" stroke-width="1.3"/>

    <!-- Top-left K of Hearts index -->
    <g fill="#b82328" font-family="Georgia, ui-serif, serif" font-weight="700" text-anchor="middle">
      <text x="41" y="79" font-size="25">K</text>
      <g transform="translate(41 93) scale(0.76)">
        <path d="${heart}"/>
      </g>
    </g>

    <!-- King of Hearts portrait centered inside the tuck frame -->
    <g clip-path="url(#${id}-box-clip)">
      <g class="fch-tuck-portrait" transform="translate(22 50) scale(0.98)">
        ${kingArt}
        <!-- Reactive "double take" eyes & raised eyebrows aligned to King's glasses -->
        <g class="fch-king-double-take-eyes" transform="translate(31 22) scale(.4)">
          <g transform="translate(46 37) scale(.88)">
            <!-- Soft warm cover over resting smile-arcs when eyes widen -->
            <ellipse cx="192" cy="199" rx="18" ry="14" fill="#ffc688"/>
            <ellipse cx="249" cy="188" rx="15" ry="13" fill="#ffc688"/>
            <!-- Raised surprised eyebrows -->
            <path fill="#fff5df" stroke="#092f35" stroke-width="4" stroke-linejoin="round"
              d="M161 174Q178 139 206 159Q212 168 200 168Q187 163 161 174ZM236 152Q255 132 264 157Q250 152 240 159Z"/>
            <!-- Wide curious eyes glancing toward the shuffling deck -->
            <ellipse cx="194" cy="201" rx="13" ry="14.5" fill="#fffdf6" stroke="#092f35" stroke-width="4.4"/>
            <ellipse cx="250" cy="190" rx="11.5" ry="13" fill="#fffdf6" stroke="#092f35" stroke-width="4.4"/>
            <circle class="fch-king-pupil" cx="198" cy="201" r="6.4" fill="#092f35"/>
            <circle class="fch-king-pupil" cx="254" cy="190" r="5.6" fill="#092f35"/>
            <circle cx="196" cy="197" r="2.3" fill="#ffffff"/>
            <circle cx="252" cy="187" r="2.0" fill="#ffffff"/>
            <!-- Restore crisp glasses rim in front of widened eyes -->
            <ellipse cx="193" cy="209" rx="29" ry="23" fill="none" stroke="#092f35" stroke-width="5.5" transform="rotate(-8 193 209)"/>
            <path fill="none" stroke="#092f35" stroke-width="5.5" stroke-linecap="round" d="M270 204Q278 177 258 174C222 172 225 212 247 216"/>
          </g>
        </g>
      </g>

      <!-- Forest-green "Family Card House" banner across bottom of tuck box -->
      <rect x="24" y="254" width="172" height="39" fill="#123d32"/>
      <line x1="24" y1="254.8" x2="196" y2="254.8" stroke="#e4c27c" stroke-width="1.2" opacity="0.65"/>
      <text x="110" y="279" text-anchor="middle" fill="#fff6e2"
        font-family="Georgia, ui-serif, serif" font-size="14.8" font-weight="600" letter-spacing="0.02em">Family Card House</text>
    </g>
  </svg>`;
}

export function createKingTuckBox({ doubleTake = true } = {}) {
  const wrap = document.createElement('div');
  wrap.className = 'fch-king-tuck-box' + (doubleTake ? ' is-double-take' : '');
  wrap.innerHTML = buildKingTuckBoxSvg({ doubleTake });
  wrap.setAttribute('aria-hidden', 'true');

  let dtEnabled = Boolean(doubleTake);
  let reacting = false;

  const sync = () => {
    const active = dtEnabled && reacting && !prefersReducedMotion();
    wrap.classList.toggle('is-double-take', dtEnabled);
    wrap.classList.toggle('is-reacting', active);
  };

  return {
    el: wrap,
    setDoubleTake(val) {
      dtEnabled = Boolean(val);
      sync();
    },
    setReacting(val) {
      reacting = Boolean(val);
      sync();
    },
  };
}

// MARK: - Physical Multi-Leaf Riffle Shuffle Deck

function easeOutCubic(t) {
  return 1 - Math.pow(1 - t, 3);
}

function easeInOutQuad(t) {
  return t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
}

function clamp01(v) {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

function backArtworkFor(deckMode, deckIndex = 0) {
  if (deckMode === 'nerts' || deckMode === 'ring') {
    return nertsBack(deckIndex);
  }
  return roadBack;
}

/**
 * Interactive & programmable physical riffle-shuffle deck.
 * - Call `triggerShuffle({ passes, fast, onComplete })` for computer-dealer transitions.
 * - Or enable `interactive: true` so tapping shuffles once and pressing-and-holding keeps riffling.
 */
export function createShuffleDeck({
  deckMode = 'house',
  deckIndices = [0, 1],
  interactive = true,
  holdToRepeat = false,
  extraButtonClass = '',
  ariaLabel = 'Shuffle deck',
  caption = '',
  onActivity = null,
  onTap = null,
} = {}) {
  const root = document.createElement('div');
  root.className = `fch-shuffle-deck mode-${deckMode}`;

  const btn = document.createElement('button');
  btn.type = 'button';
  btn.className = ('fch-deck-stage ' + extraButtonClass).trim();
  btn.setAttribute('aria-label', ariaLabel);

  const shadow = document.createElement('div');
  shadow.className = 'fch-deck-shadow';
  shadow.setAttribute('aria-hidden', 'true');

  const stage = document.createElement('div');
  stage.className = 'fch-deck-stack';
  stage.setAttribute('aria-hidden', 'true');

  const isRing = deckMode === 'ring';
  const leafCount = isRing ? 10 : 12;
  const leaves = [];

  if (isRing) {
    for (let i = 0; i < leafCount; i++) {
      const card = document.createElement('div');
      card.className = 'fch-riffle-card is-ring-card';
      const idx = deckIndices[i % deckIndices.length] ?? (i % 4);
      card.innerHTML = backArtworkFor('ring', idx);
      stage.append(card);
      leaves.push({ el: card, index: i, seed: ((i * 37) % 11) / 11 - 0.5 });
    }
  } else {
    // 3D stacked edge base layers + left/right packet anchors + 12 interleaving leaf cards
    const leftIdx = deckIndices[0] ?? 0;
    const rightIdx = deckMode === 'nerts' ? (deckIndices[1] ?? 1) : leftIdx;

    const baseHalfL = document.createElement('div');
    baseHalfL.className = 'fch-riffle-half is-left';
    baseHalfL.innerHTML = `<div class="fch-deck-edges"></div>${backArtworkFor(deckMode, leftIdx)}`;

    const baseHalfR = document.createElement('div');
    baseHalfR.className = 'fch-riffle-half is-right';
    baseHalfR.innerHTML = `<div class="fch-deck-edges"></div>${backArtworkFor(deckMode, rightIdx)}`;

    stage.append(baseHalfL, baseHalfR);

    for (let i = 0; i < leafCount; i++) {
      const isLeft = i % 2 === 0;
      const card = document.createElement('div');
      card.className = 'fch-riffle-card ' + (isLeft ? 'from-left' : 'from-right');
      card.innerHTML = backArtworkFor(deckMode, isLeft ? leftIdx : rightIdx);
      stage.append(card);
      leaves.push({
        el: card,
        index: i,
        isLeft,
        jitterX: 0,
        jitterRot: 0,
        soundFired: false,
      });
    }
    stage._leftHalf = baseHalfL;
    stage._rightHalf = baseHalfR;
  }

  btn.append(shadow, stage);
  root.append(btn);

  let captionEl = null;
  if (caption) {
    captionEl = document.createElement('span');
    captionEl.className = 'fch-deck-caption';
    captionEl.textContent = caption;
    root.append(captionEl);
  }

  let rafId = null;
  let breathTimer = null;
  let destroyed = false;
  let holding = false;
  let shuffling = false;
  let passesRemaining = 0;
  let currentPassMs = 1120;
  let passStart = 0;
  let passCallbacks = [];
  let tapSoundFired = false;

  const notify = () => {
    root.classList.toggle('is-holding', holding);
    root.classList.toggle('is-shuffling', shuffling);
    onActivity?.({ holding, shuffling });
  };

  function seedOrganicJitter() {
    for (const leaf of leaves) {
      leaf.jitterX = (Math.random() - 0.5) * 5.5;
      leaf.jitterRot = (Math.random() - 0.5) * 4.2;
      leaf.soundFired = false;
    }
    tapSoundFired = false;
  }

  function renderRestPose() {
    if (isRing) {
      const n = leaves.length;
      for (let i = 0; i < n; i++) {
        const a = (i / n) * Math.PI * 2;
        const rx = Math.cos(a) * 34;
        const ry = Math.sin(a) * 16;
        const deg = (a * 180) / Math.PI + 90;
        leaves[i].el.style.transform = `translate3d(${rx.toFixed(1)}px, ${ry.toFixed(1)}px, 0) rotate(${deg.toFixed(1)}deg) scale(0.62)`;
        leaves[i].el.style.opacity = '1';
        leaves[i].el.style.zIndex = String(i + 1);
      }
      return;
    }
    stage._leftHalf.style.transform = 'translate3d(0px, 0px, 0) rotate(0deg)';
    stage._leftHalf.style.opacity = '1';
    stage._rightHalf.style.transform = 'translate3d(0px, 0px, 0) rotate(0deg)';
    stage._rightHalf.style.opacity = '1';
    for (let i = 0; i < leaves.length; i++) {
      const lift = -Math.min(i, 5) * 0.45;
      leaves[i].el.style.transform = `translate3d(0px, ${lift.toFixed(1)}px, 0) rotate(0deg)`;
      leaves[i].el.style.opacity = i >= leaves.length - 2 ? '1' : '0';
      leaves[i].el.style.zIndex = String(10 + i);
    }
  }

  function renderPassFrame(progress) {
    if (isRing) {
      const n = leaves.length;
      const swirl = easeInOutQuad(progress) * Math.PI * 1.45;
      const pulse = Math.sin(progress * Math.PI);
      const radiusScale = 1 - pulse * 0.36;
      for (let i = 0; i < n; i++) {
        const a = (i / n) * Math.PI * 2 + swirl;
        const rx = Math.cos(a) * 38 * radiusScale;
        const ry = Math.sin(a) * 18 * radiusScale;
        const deg = (a * 180) / Math.PI + 90 + pulse * 14;
        leaves[i].el.style.transform = `translate3d(${rx.toFixed(1)}px, ${ry.toFixed(1)}px, 0) rotate(${deg.toFixed(1)}deg) scale(${(0.62 + pulse * 0.08).toFixed(3)})`;
        leaves[i].el.style.opacity = '1';
        leaves[i].el.style.zIndex = String(i + 1);
      }
      return;
    }

    const deckW = stage.offsetWidth || 84;
    const splitDist = Math.round(deckW * 0.54);

    // 4 smooth physical phases:
    // [0.00..0.24] Cut & split apart
    // [0.24..0.68] Alternating multi-leaf interleave into center bow
    // [0.68..0.88] Bridge flex & waterfall cascade together
    // [0.88..1.00] Crisp square-up settle
    const splitT = easeOutCubic(clamp01(progress / 0.24));
    const bridgeT = easeInOutQuad(clamp01((progress - 0.68) / 0.20));
    const settleT = easeOutCubic(clamp01((progress - 0.88) / 0.12));

    const openAmt = progress < 0.68 ? splitT : (1 - bridgeT);
    const halfX = splitDist * openAmt;
    const halfRot = 8.5 * openAmt;
    const halfLift = -5 * openAmt;

    // Fade outer halves smoothly as leaves peel away, restore cleanly at bridge end
    const outerFade = progress > 0.24 && progress < 0.72
      ? Math.max(0.28, 1 - ((progress - 0.24) / 0.48) * 0.72)
      : (progress >= 0.72 ? 0.28 + bridgeT * 0.72 : 1);

    stage._leftHalf.style.transform = `translate3d(${(-halfX).toFixed(1)}px, ${halfLift.toFixed(1)}px, 0) rotate(${(-halfRot).toFixed(2)}deg)`;
    stage._leftHalf.style.opacity = outerFade.toFixed(3);
    stage._rightHalf.style.transform = `translate3d(${halfX.toFixed(1)}px, ${halfLift.toFixed(1)}px, 0) rotate(${halfRot.toFixed(2)}deg)`;
    stage._rightHalf.style.opacity = outerFade.toFixed(3);

    const bridgeLift = progress >= 0.66 && progress < 0.92
      ? Math.sin(clamp01((progress - 0.66) / 0.26) * Math.PI) * -9
      : 0;
    const squarePress = progress >= 0.88 && progress < 1
      ? Math.sin(settleT * Math.PI) * 1.8
      : 0;
    // Smoothly converge final 15% of leaf stack Y offsets & opacities toward renderRestPose()
    const convergeT = easeInOutQuad(clamp01((progress - 0.85) / 0.15));

    const totalLeaves = leaves.length;
    for (let i = 0; i < totalLeaves; i++) {
      const leaf = leaves[i];
      const side = leaf.isLeft ? -1 : 1;
      const leafStart = 0.22 + (i / totalLeaves) * 0.36;
      const leafDur = 0.16;
      const lt = clamp01((progress - leafStart) / leafDur);

      if (lt > 0.12 && !leaf.soundFired) {
        leaf.soundFired = true;
        if (i % 2 === 0) {
          playPaperLeafSound(i / totalLeaves, 0.9);
        }
      }

      if (progress < leafStart) {
        // Still waiting on its parent half
        const stackOff = (i - totalLeaves / 2) * 0.35;
        leaf.el.style.transform = `translate3d(${(side * halfX).toFixed(1)}px, ${(halfLift + stackOff).toFixed(1)}px, 0) rotate(${(side * halfRot).toFixed(2)}deg)`;
        leaf.el.style.opacity = progress > 0.05 ? '1' : '0';
      } else if (progress < 0.68) {
        // Arcing gracefully into the interleaved center bow
        const e = easeOutCubic(lt);
        const startX = side * halfX;
        const targetX = side * (splitDist * 0.16) + leaf.jitterX;
        const x = startX + (targetX - startX) * e;
        const arcY = Math.sin(e * Math.PI) * -14;
        const restY = -i * 0.55;
        const y = halfLift * (1 - e) + restY + arcY;
        const rot = side * halfRot * (1 - e) + (side * 2.8 + leaf.jitterRot) * e;
        leaf.el.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0) rotate(${rot.toFixed(2)}deg)`;
        leaf.el.style.opacity = '1';
      } else {
        // Bridge waterfall closing into one squared pack matching renderRestPose() at progress = 1
        const interX = side * (splitDist * 0.16) + leaf.jitterX;
        const interRot = side * 2.8 + leaf.jitterRot;
        const x = interX * (1 - bridgeT);
        const rot = interRot * (1 - bridgeT);
        const bridgeY = (-i * 0.55) * (1 - bridgeT * 0.55);
        const restY = -Math.min(i, 5) * 0.45;
        const baseY = bridgeY + (restY - bridgeY) * convergeT;
        const y = baseY + bridgeLift * (0.45 + (i / totalLeaves) * 0.55) + squarePress;
        const scale = 1 - squarePress * 0.005;
        const restOpacity = i >= totalLeaves - 2 ? 1 : 0;
        const opacity = 1 + (restOpacity - 1) * convergeT;
        const scalePart = scale === 1 ? '' : ` scale(${scale.toFixed(4)})`;
        leaf.el.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0) rotate(${rot.toFixed(2)}deg)${scalePart}`;
        leaf.el.style.opacity = opacity.toFixed(3);
      }
      leaf.el.style.zIndex = String(10 + i);
    }

    if (progress >= 0.89 && !tapSoundFired) {
      tapSoundFired = true;
      playSquareTapSound();
    }
  }

  function finishAllPasses() {
    shuffling = false;
    rafId = null;
    renderRestPose();
    notify();
    const cbs = passCallbacks.splice(0);
    for (const cb of cbs) cb();
  }

  function tick(now) {
    if (destroyed) return;
    const elapsed = now - passStart;
    const progress = clamp01(elapsed / currentPassMs);
    renderPassFrame(progress);

    if (progress < 1) {
      rafId = requestAnimationFrame(tick);
      return;
    }

    passesRemaining = Math.max(0, passesRemaining - 1);
    if (passesRemaining > 0 || (holdToRepeat && holding)) {
      // Natural micro-breath between repeated passes so it feels human, never mechanical
      rafId = null;
      breathTimer = window.setTimeout(() => {
        breathTimer = null;
        if (destroyed) return;
        if (passesRemaining > 0 || (holdToRepeat && holding)) {
          startSinglePass(currentPassMs);
        } else {
          finishAllPasses();
        }
      }, holdToRepeat && holding ? 110 : 85);
      return;
    }

    finishAllPasses();
  }

  function startSinglePass(durationMs) {
    if (destroyed) return;
    currentPassMs = durationMs;
    seedOrganicJitter();
    shuffling = true;
    notify();
    if (prefersReducedMotion()) {
      root.classList.add('is-reduced-pulse');
      breathTimer = window.setTimeout(() => {
        breathTimer = null;
        root.classList.remove('is-reduced-pulse');
        if (destroyed) return;
        passesRemaining = Math.max(0, passesRemaining - 1);
        if (passesRemaining > 0 || (holdToRepeat && holding)) {
          startSinglePass(durationMs);
        } else {
          finishAllPasses();
        }
      }, Math.min(520, durationMs));
      return;
    }
    passStart = performance.now();
    if (rafId != null) cancelAnimationFrame(rafId);
    rafId = requestAnimationFrame(tick);
  }

  function triggerShuffle({ passes = 1, durationMs = 1080, onComplete = null } = {}) {
    if (destroyed) return;
    if (onComplete) passCallbacks.push(onComplete);
    passesRemaining = Math.max(passesRemaining, passes);
    if (!shuffling && breathTimer == null) {
      startSinglePass(durationMs);
    }
  }

  // Interactive tap / hold bindings
  if (interactive) {
    let activePointerId = null;

    const releaseHold = () => {
      if (!holding) return;
      holding = false;
      activePointerId = null;
      notify();
    };

    btn.addEventListener('pointerdown', (e) => {
      if (btn.disabled) return;
      if (e.pointerType === 'mouse' && e.button !== 0) return;
      unlockShuffleAudio();
      activePointerId = e.pointerId;
      try { btn.setPointerCapture(e.pointerId); } catch {}
      holding = true;
      notify();
      if (onTap) {
        onTap();
      } else {
        triggerShuffle({ passes: 1, durationMs: holdToRepeat ? 1040 : 940 });
      }
    });

    btn.addEventListener('pointerup', (e) => {
      if (activePointerId === e.pointerId) releaseHold();
    });
    btn.addEventListener('pointercancel', (e) => {
      if (activePointerId === e.pointerId) releaseHold();
    });
    btn.addEventListener('lostpointercapture', releaseHold);

    // Keyboard Enter / Space triggers a crisp shuffle pass
    btn.addEventListener('keydown', (e) => {
      if (btn.disabled) return;
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        unlockShuffleAudio();
        if (onTap) onTap();
        else triggerShuffle({ passes: 1, durationMs: 960 });
      }
    });
  } else {
    btn.disabled = true;
    btn.tabIndex = -1;
  }

  renderRestPose();

  return {
    el: root,
    button: btn,
    setCaption(text) {
      if (captionEl) captionEl.textContent = text;
    },
    triggerShuffle,
    destroy() {
      destroyed = true;
      holding = false;
      shuffling = false;
      if (rafId != null) cancelAnimationFrame(rafId);
      if (breathTimer != null) clearTimeout(breathTimer);
      passCallbacks = [];
    },
  };
}

// MARK: - Seamless Between-Hands Choreographer (Mid-Game: Settle -> Observable Riffle -> Deal)

const activeBetweenByRoot = new WeakMap();

export function cleanupBetweenHands(root) {
  if (!root) return;
  const prev = activeBetweenByRoot.get(root);
  if (prev) {
    prev.destroy();
    activeBetweenByRoot.delete(root);
  }
}

/**
 * Mounts the seamless Between-Hands dealer strip right on the felt beneath the settled score.
 * Replaces blocking "Deal Next Hand" buttons while a game is in progress:
 *  1. Living table settle dwell (pauses automatically if Menu/Score Sheet is open or player holds score pad)
 *  2. Observable multi-pass riffle shuffle right on the felt (tapping the deck starts a brisk shuffle immediately)
 *  3. Seamless automatic advance into the next hand/round/wash
 */
export function mountBetweenHands(container, {
  root = null,
  transitionKey = '',
  nextLabel = 'Dealing next hand',
  shufflingLabel = '',
  settleMs = 5000,
  shufflePasses = 2,
  shufflePassMs = 1040,
  deckMode = 'house',
  deckIndices = [0, 1],
  extraDeckClass = '',
  readSurface = null,
  shouldLeadAdvance = true,
  liveFallbackMs = 950,
  onAdvance,
} = {}) {
  const scopeRoot = root || container;
  const prev = activeBetweenByRoot.get(scopeRoot);
  if (prev && prev.transitionKey === transitionKey && prev.el.isConnected) {
    return prev;
  }
  if (prev) prev.destroy();

  const reduced = prefersReducedMotion();
  const effectiveSettleMs = Math.max(
    1200,
    (reduced ? Math.round(settleMs * 0.65) : settleMs) + (shouldLeadAdvance ? 0 : liveFallbackMs),
  );
  const effectivePasses = reduced ? 1 : shufflePasses;
  const effectivePassMs = reduced ? 520 : shufflePassMs;
  const shuffleText = shufflingLabel || (deckMode === 'ring' ? nextLabel : `Shuffling · ${nextLabel}`);

  const strip = document.createElement('div');
  strip.className = 'fch-between-strip';
  strip.dataset.stage = 'settle';
  strip.dataset.transitionKey = transitionKey;

  const captionRow = document.createElement('div');
  captionRow.className = 'fch-between-caption';
  captionRow.setAttribute('role', 'status');
  captionRow.setAttribute('aria-live', 'polite');

  const dot = document.createElement('span');
  dot.className = 'fch-between-dot';
  dot.setAttribute('aria-hidden', 'true');

  const labelEl = document.createElement('span');
  labelEl.className = 'fch-between-label';
  labelEl.textContent = nextLabel;

  captionRow.append(dot, labelEl);

  const hairTrack = document.createElement('div');
  hairTrack.className = 'fch-between-hair';
  hairTrack.setAttribute('aria-hidden', 'true');
  const hairFill = document.createElement('div');
  hairFill.className = 'fch-between-hair-fill';
  hairTrack.append(hairFill);

  let destroyed = false;
  let stage = 'settle'; // 'settle' | 'shuffling' | 'dealing'
  let elapsedMs = 0;
  let lastTickAt = performance.now();
  let holdReading = false;
  let tickRaf = null;
  let committed = false;

  function fireAdvanceOnce() {
    if (destroyed || committed) return;
    committed = true;
    stage = 'dealing';
    strip.dataset.stage = 'dealing';
    labelEl.textContent = deckMode === 'ring' ? nextLabel : `Dealing · ${nextLabel}`;
    if (typeof onAdvance === 'function') {
      onAdvance();
    }
  }

  function startShuffle({ quick = false } = {}) {
    if (destroyed || stage !== 'settle') return;
    stage = 'shuffling';
    strip.dataset.stage = 'shuffling';
    labelEl.textContent = shuffleText;
    hairFill.style.transform = 'scaleX(1)';
    deck.button.disabled = true;
    deck.triggerShuffle({
      passes: quick ? 1 : effectivePasses,
      durationMs: quick ? Math.min(820, effectivePassMs) : effectivePassMs,
      onComplete: () => {
        if (destroyed) return;
        window.setTimeout(fireAdvanceOnce, reduced ? 80 : 180);
      },
    });
  }

  const deck = createShuffleDeck({
    deckMode,
    deckIndices,
    interactive: true,
    holdToRepeat: false,
    extraButtonClass: ('fch-between-deck ' + extraDeckClass).trim(),
    ariaLabel: `${nextLabel}. Tap deck to shuffle and deal now.`,
    onTap: () => {
      if (stage === 'settle') {
        startShuffle({ quick: true });
      }
    },
  });

  const infoCol = document.createElement('div');
  infoCol.className = 'fch-between-info';
  infoCol.append(captionRow, hairTrack);

  strip.append(deck.el, infoCol);

  // Respect reading the score sheet: gently hold while cursor rests on or finger presses the score pad
  const readCleanups = [];
  if (readSurface) {
    const onEnter = (e) => {
      if (e.pointerType === 'mouse') {
        holdReading = true;
        strip.classList.add('is-reading');
      }
    };
    const onLeave = () => {
      holdReading = false;
      strip.classList.remove('is-reading');
    };
    const onDown = () => {
      holdReading = true;
      strip.classList.add('is-reading');
    };
    const onUp = () => {
      holdReading = false;
      strip.classList.remove('is-reading');
    };
    readSurface.addEventListener('pointerenter', onEnter);
    readSurface.addEventListener('pointerleave', onLeave);
    readSurface.addEventListener('pointerdown', onDown);
    window.addEventListener('pointerup', onUp);
    window.addEventListener('pointercancel', onUp);
    readCleanups.push(() => {
      readSurface.removeEventListener('pointerenter', onEnter);
      readSurface.removeEventListener('pointerleave', onLeave);
      readSurface.removeEventListener('pointerdown', onDown);
      window.removeEventListener('pointerup', onUp);
      window.removeEventListener('pointercancel', onUp);
    });
  }

  function isEnvironmentPaused() {
    if (document.hidden) return true;
    if (document.querySelector('dialog[open], .paper-pad-backdrop')) return true;
    if (holdReading) return true;
    return false;
  }

  function stepTimer(now) {
    if (destroyed || !strip.isConnected) {
      destroy();
      return;
    }
    const dt = Math.min(120, Math.max(0, now - lastTickAt));
    lastTickAt = now;

    if (stage === 'settle') {
      const paused = isEnvironmentPaused();
      strip.classList.toggle('is-paused', paused);
      if (!paused) {
        elapsedMs += dt;
        const frac = clamp01(elapsedMs / effectiveSettleMs);
        hairFill.style.transform = `scaleX(${frac.toFixed(4)})`;
        if (elapsedMs >= effectiveSettleMs) {
          startShuffle({ quick: false });
          return;
        }
      }
      tickRaf = requestAnimationFrame(stepTimer);
    }
  }

  function destroy() {
    if (destroyed) return;
    destroyed = true;
    if (tickRaf != null) cancelAnimationFrame(tickRaf);
    deck.destroy();
    for (const fn of readCleanups) fn();
    if (activeBetweenByRoot.get(scopeRoot) === controller) {
      activeBetweenByRoot.delete(scopeRoot);
    }
  }

  const controller = {
    el: strip,
    deckButton: deck.button,
    transitionKey,
    extend(extraMs = 2400) {
      if (stage === 'settle') {
        elapsedMs = Math.max(0, elapsedMs - extraMs);
      }
    },
    shuffleNow() {
      startShuffle({ quick: true });
    },
    destroy,
  };

  activeBetweenByRoot.set(scopeRoot, controller);
  if (container) container.append(strip);
  tickRaf = requestAnimationFrame(stepTimer);
  return controller;
}

// MARK: - "While we visit" Companion Stage (Finished Games & Live House Lobby)

export function mountWhileWeVisit(container, {
  compact = false,
  showToggle = true,
  headline = '',
  hint = 'Tap the deck once, or hold to keep shuffling.',
} = {}) {
  let doubleTake = loadDoubleTakePref();

  const section = document.createElement('section');
  section.className = 'fch-visit-stage' + (compact ? ' is-compact' : '');
  section.setAttribute('aria-label', 'While we visit');

  if (headline || showToggle) {
    const header = document.createElement('div');
    header.className = 'fch-visit-head';

    if (headline) {
      const h = document.createElement('h3');
      h.className = 'fch-visit-title';
      h.textContent = headline;
      header.append(h);
    }

    if (showToggle) {
      const toggle = document.createElement('div');
      toggle.className = 'fch-visit-toggle';
      toggle.setAttribute('role', 'group');
      toggle.setAttribute('aria-label', 'King of Hearts expression');

      const stillBtn = document.createElement('button');
      stillBtn.type = 'button';
      stillBtn.className = 'fch-visit-opt';
      stillBtn.textContent = 'Still portrait';

      const dtBtn = document.createElement('button');
      dtBtn.type = 'button';
      dtBtn.className = 'fch-visit-opt';
      dtBtn.textContent = 'A double take';

      const syncToggle = () => {
        stillBtn.classList.toggle('is-active', !doubleTake);
        stillBtn.setAttribute('aria-pressed', String(!doubleTake));
        dtBtn.classList.toggle('is-active', doubleTake);
        dtBtn.setAttribute('aria-pressed', String(doubleTake));
        kingBox.setDoubleTake(doubleTake);
      };

      stillBtn.onclick = () => {
        doubleTake = false;
        saveDoubleTakePref(false);
        syncToggle();
      };
      dtBtn.onclick = () => {
        doubleTake = true;
        saveDoubleTakePref(true);
        syncToggle();
      };

      toggle.append(stillBtn, dtBtn);
      header.append(toggle);
      section._syncToggle = syncToggle;
    }

    section.append(header);
  }

  const kingBox = createKingTuckBox({ doubleTake });
  const deck = createShuffleDeck({
    deckMode: 'house',
    interactive: true,
    holdToRepeat: true,
    caption: 'Shuffle',
    ariaLabel: 'Tap once to riffle shuffle the deck, or hold to keep shuffling',
    onActivity: ({ holding, shuffling }) => {
      kingBox.setReacting(holding || shuffling);
    },
  });

  const felt = document.createElement('div');
  felt.className = 'fch-visit-felt';
  felt.append(kingBox.el, deck.el);
  section.append(felt);

  if (hint) {
    const foot = document.createElement('p');
    foot.className = 'fch-visit-hint';
    foot.textContent = hint;
    section.append(foot);
  }

  section._syncToggle?.();

  if (container) container.append(section);

  return {
    el: section,
    kingBox,
    deck,
    setDoubleTake(val) {
      doubleTake = Boolean(val);
      saveDoubleTakePref(doubleTake);
      section._syncToggle?.();
    },
    destroy() {
      deck.destroy();
    },
  };
}
