// Embedded WebRTC voice & video + parlor around-the-table seat mounting:
// - Default layout ("around_table") mounts small 4:3 cameras directly inside each player's chair
//   around the baize perimeter so cards stay hero and nobody is put on a spotlight stage.
// - Also supports "top_strip", "side_dock", "floating_tiles", "audio_only", and "external_call".
// - Direct P2P first, Cloudflare TURN fallback when configured.
// - Pinch-to-zoom / wheel-zoom on video tiles, draggable floating tiles, Picture-in-Picture,
//   background-tab audio keep-alive, output device picker, and opt-in local telemetry.

export class VideoHangout {
  constructor({
    gridEl,
    dockEl,
    telemetryEl,
    outputSelectEl,
    sendSignal,
    sendMediaState,
    sendTelemetry,
    onStateChange,
  }) {
    this.gridEl = gridEl;
    this.dockEl = dockEl;
    this.telemetryEl = telemetryEl;
    this.outputSelectEl = outputSelectEl;
    this.sendSignal = sendSignal;
    this.sendMediaState = sendMediaState;
    this.sendTelemetry = sendTelemetry;
    this.onStateChange = onStateChange || (() => {});

    this.joined = false;
    this.audioEnabled = true;
    this.videoEnabled = true;
    this.inExternalCall = false;
    this.lowBandwidth = false;
    this.showTelemetry = false;
    this.layout = 'around_table';
    this.mySeatId = null;
    this.myName = 'You';
    this.seatNames = new Map();
    this.peerMediaStates = new Map(); // seatId -> { audio_enabled, video_enabled, in_external_call }
    this.iceServers = [{ urls: ['stun:stun.cloudflare.com:3478', 'stun:stun.l.google.com:19302'] }];

    this.localStream = null;
    this.peers = new Map(); // seatId -> { pc, stream, polite, makingOffer }
    this.tiles = new Map(); // seatId -> HTMLElement (.video-tile)
    this.lastMountRoot = null;
    this.statsTimer = null;
    this.lastBytes = { direct: 0, relayed: 0, ts: 0 };

    // Keep audio flowing cleanly if a phone switches to Messages/Photos briefly.
    document.addEventListener('visibilitychange', () => {
      if (!this.joined || !this.localStream) return;
      for (const track of this.localStream.getAudioTracks()) {
        if (this.audioEnabled && !this.inExternalCall) track.enabled = true;
      }
    });
  }

  configure({ mySeatId, myName, seats, iceServers, prefs }) {
    if (mySeatId !== undefined) this.mySeatId = mySeatId;
    if (myName) this.myName = myName;
    if (Array.isArray(seats)) {
      this.seatNames.clear();
      for (const s of seats) this.seatNames.set(s.id, s.name);
    }
    if (Array.isArray(iceServers) && iceServers.length > 0) {
      this.iceServers = iceServers;
    }
    if (prefs) {
      this.lowBandwidth = Boolean(prefs.prefer_low_bandwidth);
      this.showTelemetry = Boolean(prefs.opt_in_local_telemetry);
      if (this.telemetryEl) {
        this.telemetryEl.classList.toggle('hidden', !this.showTelemetry);
      }
      if (prefs.video_layout) this.setLayout(prefs.video_layout);
    }
  }

  getSeatMediaState(seatId) {
    if (seatId && seatId === this.mySeatId) {
      return {
        joined: this.joined,
        audio_enabled: this.joined && this.audioEnabled && !this.inExternalCall,
        video_enabled: this.joined && this.videoEnabled && !this.inExternalCall && this.hasLiveVideoTrack(this.localStream),
        in_external_call: this.inExternalCall,
      };
    }
    const peer = this.peers.get(seatId);
    const remote = this.peerMediaStates.get(seatId);
    const hasVideo = this.hasLiveVideoTrack(peer?.stream);
    if (!remote && !peer) {
      return { joined: false, audio_enabled: false, video_enabled: false, in_external_call: false };
    }
    return {
      joined: Boolean(remote || peer),
      audio_enabled: Boolean(remote?.audio_enabled),
      video_enabled: Boolean((remote?.video_enabled ?? hasVideo) && !remote?.in_external_call),
      in_external_call: Boolean(remote?.in_external_call),
    };
  }

  hasLiveVideoTrack(stream) {
    if (!stream) return false;
    return stream.getVideoTracks().some((t) => t.readyState === 'live' && t.enabled);
  }

  setLayout(layout) {
    this.layout = layout || 'around_table';
    if (this.dockEl) this.dockEl.dataset.layout = this.layout;
    const isFloating = this.layout === 'floating_tiles';
    for (const tile of this.tiles.values()) {
      tile.classList.toggle('floating', isFloating);
      if (!isFloating) {
        tile.style.left = '';
        tile.style.top = '';
      }
    }
    if (this.layout === 'audio_only' && this.joined) {
      this.setVideoEnabled(false);
    } else if (this.layout === 'external_call') {
      this.setExternalCall(true);
    }
    this.remountTiles();
    this.onStateChange();
  }

  async join({ audio = true, video = true, audioOnly = false, silentOnNoDevice = false } = {}) {
    if (this.joined) return true;
    const wantAudio = audio;
    const wantVideo = video && !audioOnly;

    this.inExternalCall = false;
    this.audioEnabled = wantAudio;
    this.videoEnabled = wantVideo;

    const videoConstraints = !wantVideo
      ? false
      : this.lowBandwidth
        ? { width: { ideal: 320 }, height: { ideal: 240 }, frameRate: { ideal: 15 } }
        : { width: { ideal: 640 }, height: { ideal: 480 }, frameRate: { ideal: 24 } };

    const audioConstraints = wantAudio
      ? { echoCancellation: true, noiseSuppression: true, autoGainControl: true }
      : false;

    if (!navigator.mediaDevices?.getUserMedia) {
      if (silentOnNoDevice) return false;
      this.audioEnabled = false;
      this.videoEnabled = false;
      this.localStream = new MediaStream();
    } else {
      try {
        if (audioConstraints || videoConstraints) {
          this.localStream = await navigator.mediaDevices.getUserMedia({
            audio: audioConstraints,
            video: videoConstraints,
          });
        } else {
          this.localStream = new MediaStream();
        }
      } catch {
        // Camera unavailable or denied -> fall back to audio-only, then receive-only.
        this.videoEnabled = false;
        if (audioConstraints) {
          try {
            this.localStream = await navigator.mediaDevices.getUserMedia({
              audio: audioConstraints,
              video: false,
            });
          } catch {
            if (silentOnNoDevice) {
              this.audioEnabled = false;
              return false;
            }
            this.audioEnabled = false;
            this.localStream = new MediaStream();
          }
        } else if (silentOnNoDevice) {
          return false;
        } else {
          this.localStream = new MediaStream();
        }
      }
    }

    this.joined = true;
    const selfLabel = (this.myName || '').trim().toLowerCase() === 'you' ? 'You' : `${this.myName} (You)`;
    this.ensureTile(this.mySeatId || 'self', selfLabel, this.localStream, true);
    await this.populateAudioOutputs();
    this.sendMediaState({
      audio_enabled: this.audioEnabled,
      video_enabled: this.videoEnabled,
      in_external_call: this.inExternalCall,
      sharing_moment: false,
    });
    this.startTelemetryLoop();
    this.remountTiles();
    this.onStateChange();
    return true;
  }

  leave() {
    this.joined = false;
    if (this.statsTimer) clearInterval(this.statsTimer);
    this.statsTimer = null;
    for (const [, entry] of this.peers) {
      try { entry.pc.close(); } catch {}
    }
    this.peers.clear();
    for (const tile of this.tiles.values()) tile.remove();
    this.tiles.clear();
    if (this.localStream) {
      for (const t of this.localStream.getTracks()) t.stop();
      this.localStream = null;
    }
    if (this.gridEl) this.gridEl.replaceChildren();
    this.sendMediaState({
      audio_enabled: false,
      video_enabled: false,
      in_external_call: this.inExternalCall,
      sharing_moment: false,
    });
    this.remountTiles();
    this.onStateChange();
  }

  setAudioEnabled(enabled) {
    this.audioEnabled = enabled;
    if (this.localStream) {
      for (const t of this.localStream.getAudioTracks()) t.enabled = enabled && !this.inExternalCall;
    }
    this.sendMediaState({
      audio_enabled: this.joined && this.audioEnabled && !this.inExternalCall,
      video_enabled: this.joined && this.videoEnabled && !this.inExternalCall,
      in_external_call: this.inExternalCall,
      sharing_moment: false,
    });
    this.onStateChange();
  }

  setVideoEnabled(enabled) {
    this.videoEnabled = enabled;
    if (this.localStream) {
      for (const t of this.localStream.getVideoTracks()) t.enabled = enabled && !this.inExternalCall;
    }
    this.sendMediaState({
      audio_enabled: this.joined && this.audioEnabled && !this.inExternalCall,
      video_enabled: this.joined && this.videoEnabled && !this.inExternalCall,
      in_external_call: this.inExternalCall,
      sharing_moment: false,
    });
    this.remountTiles();
    this.onStateChange();
  }

  setExternalCall(onExternal) {
    this.inExternalCall = onExternal;
    if (onExternal && this.joined) {
      // Do not clobber the user's active FaceTime/Discord/phone call.
      this.audioEnabled = false;
      this.videoEnabled = false;
      if (this.localStream) {
        for (const t of this.localStream.getTracks()) t.enabled = false;
      }
      for (const tile of this.tiles.values()) {
        const v = tile.querySelector('video');
        if (v) v.muted = true;
      }
    } else if (!onExternal && this.joined) {
      for (const [id, tile] of this.tiles) {
        const v = tile.querySelector('video');
        if (v && id !== (this.mySeatId || 'self')) v.muted = false;
      }
    }
    this.sendMediaState({
      audio_enabled: this.joined && this.audioEnabled && !this.inExternalCall,
      video_enabled: this.joined && this.videoEnabled && !this.inExternalCall,
      in_external_call: this.inExternalCall,
      sharing_moment: false,
    });
    this.remountTiles();
    this.onStateChange();
  }

  async togglePictureInPicture() {
    if (document.pictureInPictureElement) {
      await document.exitPictureInPicture().catch(() => {});
      return;
    }
    for (const [id, tile] of this.tiles) {
      if (id === (this.mySeatId || 'self')) continue;
      const v = tile.querySelector('video');
      if (v && typeof v.requestPictureInPicture === 'function') {
        await v.requestPictureInPicture().catch(() => {});
        return;
      }
    }
    for (const tile of this.tiles.values()) {
      const v = tile.querySelector('video');
      if (v && typeof v.requestPictureInPicture === 'function') {
        await v.requestPictureInPicture().catch(() => {});
        return;
      }
    }
  }

  syncOnlinePeers(onlineSeatIds) {
    if (!this.joined || !this.mySeatId) return;
    const onlineSet = new Set(onlineSeatIds || []);
    for (const [peerId, entry] of this.peers) {
      if (!onlineSet.has(peerId)) {
        try { entry.pc.close(); } catch {}
        this.tiles.get(peerId)?.remove();
        this.tiles.delete(peerId);
        this.peers.delete(peerId);
      }
    }
    for (const peerId of onlineSeatIds || []) {
      if (peerId === this.mySeatId) continue;
      if (!this.peers.has(peerId)) {
        const polite = this.mySeatId < peerId;
        this.ensurePeer(peerId, polite);
      }
    }
  }

  ensurePeer(peerId, polite) {
    if (this.peers.has(peerId)) return this.peers.get(peerId);
    const pc = new RTCPeerConnection({ iceServers: this.iceServers });
    const remoteStream = new MediaStream();
    const entry = { pc, stream: remoteStream, polite, makingOffer: false };
    this.peers.set(peerId, entry);

    if (this.localStream) {
      for (const track of this.localStream.getTracks()) {
        pc.addTrack(track, this.localStream);
      }
    }

    pc.onicecandidate = (ev) => {
      if (ev.candidate) {
        this.sendSignal(peerId, { signal: 'ice_candidate', candidate: ev.candidate.toJSON() });
      }
    };

    pc.ontrack = (ev) => {
      for (const track of ev.streams[0]?.getTracks() || [ev.track]) {
        remoteStream.addTrack(track);
      }
      const label = this.seatNames.get(peerId) || 'Family';
      this.ensureTile(peerId, label, remoteStream, false);
      this.remountTiles();
      this.onStateChange();
    };

    pc.onnegotiationneeded = async () => {
      try {
        entry.makingOffer = true;
        await pc.setLocalDescription();
        this.sendSignal(peerId, { signal: 'offer', sdp: pc.localDescription.sdp });
      } catch {
        // Polite peer reconciles negotiation races automatically.
      } finally {
        entry.makingOffer = false;
      }
    };

    return entry;
  }

  async handleSignal(fromSeat, payload) {
    if (!payload) return;
    if (payload.signal === 'media_state') {
      this.peerMediaStates.set(fromSeat, {
        audio_enabled: Boolean(payload.audio_enabled),
        video_enabled: Boolean(payload.video_enabled),
        in_external_call: Boolean(payload.in_external_call),
      });
      this.remountTiles();
      this.onStateChange();
      return;
    }
    if (!this.joined) return;
    const polite = (this.mySeatId || '') < fromSeat;
    const entry = this.ensurePeer(fromSeat, polite);
    const { pc } = entry;

    if (payload.signal === 'offer') {
      const offerCollision = entry.makingOffer || pc.signalingState !== 'stable';
      if (!entry.polite && offerCollision) return;
      await pc.setRemoteDescription({ type: 'offer', sdp: payload.sdp });
      await pc.setLocalDescription();
      this.sendSignal(fromSeat, { signal: 'answer', sdp: pc.localDescription.sdp });
    } else if (payload.signal === 'answer') {
      await pc.setRemoteDescription({ type: 'answer', sdp: payload.sdp }).catch(() => {});
    } else if (payload.signal === 'ice_candidate' && payload.candidate) {
      await pc.addIceCandidate(payload.candidate).catch(() => {});
    }
  }

  ensureTile(seatId, label, stream, isSelf) {
    let tile = this.tiles.get(seatId);
    if (!tile) {
      tile = document.createElement('div');
      tile.className = 'video-tile' + (this.layout === 'floating_tiles' ? ' floating' : '');
      tile.dataset.seat = seatId;
      tile.dataset.self = String(isSelf);

      const video = document.createElement('video');
      video.autoplay = true;
      video.playsInline = true;
      video.muted = isSelf || this.inExternalCall;

      const badge = document.createElement('div');
      badge.className = 'tile-label';
      badge.innerHTML = `<span>${escapeHtml(label)}</span>`;

      const resetBtn = document.createElement('button');
      resetBtn.type = 'button';
      resetBtn.className = 'tile-zoom-reset hidden';
      resetBtn.textContent = '1×';

      tile.append(video, badge, resetBtn);
      this.attachVideoGestures(tile, video, resetBtn);
      this.tiles.set(seatId, tile);
    }
    const video = tile.querySelector('video');
    if (video && video.srcObject !== stream) {
      video.srcObject = stream;
    }
    return tile;
  }

  mountStreamsIntoSeats(rootEl) {
    if (rootEl) this.lastMountRoot = rootEl;
    const root = this.lastMountRoot;
    const useSeatPods = this.layout === 'around_table';

    if (!useSeatPods) {
      // Dock / strip / floating layout: park all active tiles in #video-grid.
      if (root) {
        for (const pod of root.querySelectorAll('.fch-seat-pod.has-video')) {
          pod.classList.remove('has-video');
        }
      }
      if (this.gridEl) {
        for (const tile of this.tiles.values()) {
          if (tile.parentElement !== this.gridEl) {
            this.gridEl.append(tile);
          }
        }
      }
      return;
    }

    const mountedTileIds = new Set();
    if (root && this.joined) {
      for (const pod of root.querySelectorAll('.fch-seat-pod[data-seat]')) {
        const seatId = pod.dataset.seat;
        const inner = pod.querySelector('.fch-seat-video-inner');
        const isSelf = seatId === this.mySeatId;
        const tileKey = isSelf ? (this.mySeatId || 'self') : seatId;
        const tile = this.tiles.get(tileKey);
        const media = this.getSeatMediaState(seatId);
        if (inner && tile && media.video_enabled && !this.inExternalCall) {
          if (tile.parentElement !== inner) inner.append(tile);
          pod.classList.add('has-video');
          mountedTileIds.add(tileKey);
        } else {
          pod.classList.remove('has-video');
        }
      }

      const selfPreview = root.querySelector('.fch-self-preview[data-seat]');
      if (selfPreview) {
        const tileKey = this.mySeatId || 'self';
        const selfTile = this.tiles.get(tileKey);
        const myMedia = this.getSeatMediaState(this.mySeatId);
        if (selfTile && myMedia.video_enabled && !mountedTileIds.has(tileKey)) {
          if (selfTile.parentElement !== selfPreview) selfPreview.append(selfTile);
          mountedTileIds.add(tileKey);
        }
      }
    } else if (root) {
      for (const pod of root.querySelectorAll('.fch-seat-pod.has-video')) {
        pod.classList.remove('has-video');
      }
    }

    // Keep unmounted active peer tiles parked inside hidden #video-grid so remote audio never cuts out!
    if (this.gridEl) {
      for (const [seatId, tile] of this.tiles) {
        if (!mountedTileIds.has(seatId) && tile.parentElement !== this.gridEl) {
          this.gridEl.append(tile);
        }
      }
    }
  }

  remountTiles() {
    this.mountStreamsIntoSeats(this.lastMountRoot);
  }

  attachVideoGestures(tile, video, resetBtn) {
    let scale = 1;
    const pointers = new Map();
    let pinchStartDist = 0;
    let pinchStartScale = 1;
    let dragOffset = null;

    const applyScale = (next) => {
      scale = Math.max(1, Math.min(3.5, next));
      const mirror = tile.dataset.self === 'true' ? 'scaleX(-1) ' : '';
      video.style.transform = `${mirror}scale(${scale.toFixed(2)})`;
      resetBtn.classList.toggle('hidden', scale <= 1.05);
      resetBtn.textContent = `${scale.toFixed(1)}×`;
    };

    resetBtn.addEventListener('click', (e) => {
      e.stopPropagation();
      applyScale(1);
    });

    tile.addEventListener('dblclick', () => applyScale(scale > 1.2 ? 1 : 2));
    tile.addEventListener('wheel', (e) => {
      if (!e.ctrlKey && !e.metaKey) return;
      e.preventDefault();
      applyScale(scale - e.deltaY * 0.005);
    }, { passive: false });

    tile.addEventListener('pointerdown', (e) => {
      if (e.target === resetBtn) return;
      tile.setPointerCapture(e.pointerId);
      pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (pointers.size === 2) {
        const [a, b] = [...pointers.values()];
        pinchStartDist = Math.hypot(a.x - b.x, a.y - b.y) || 1;
        pinchStartScale = scale;
        dragOffset = null;
      } else if (pointers.size === 1 && tile.classList.contains('floating')) {
        const rect = tile.getBoundingClientRect();
        dragOffset = { dx: e.clientX - rect.left, dy: e.clientY - rect.top };
      }
    });

    tile.addEventListener('pointermove', (e) => {
      if (!pointers.has(e.pointerId)) return;
      pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (pointers.size === 2) {
        const [a, b] = [...pointers.values()];
        const dist = Math.hypot(a.x - b.x, a.y - b.y);
        applyScale(pinchStartScale * (dist / pinchStartDist));
      } else if (dragOffset && tile.classList.contains('floating')) {
        tile.style.left = `${Math.max(8, Math.min(window.innerWidth - 160, e.clientX - dragOffset.dx))}px`;
        tile.style.top = `${Math.max(8, Math.min(window.innerHeight - 120, e.clientY - dragOffset.dy))}px`;
      }
    });

    const endPtr = (e) => {
      pointers.delete(e.pointerId);
      if (pointers.size < 2) pinchStartDist = 0;
      if (pointers.size === 0) dragOffset = null;
    };
    tile.addEventListener('pointerup', endPtr);
    tile.addEventListener('pointercancel', endPtr);
  }

  async populateAudioOutputs() {
    if (!this.outputSelectEl || !navigator.mediaDevices?.enumerateDevices) return;
    const devices = await navigator.mediaDevices.enumerateDevices().catch(() => []);
    const outputs = devices.filter((d) => d.kind === 'audiooutput');
    if (outputs.length <= 1 || typeof HTMLMediaElement.prototype.setSinkId !== 'function') return;
    this.outputSelectEl.replaceChildren();
    for (const dev of outputs) {
      const opt = document.createElement('option');
      opt.value = dev.deviceId;
      opt.textContent = dev.label || 'Speaker';
      this.outputSelectEl.append(opt);
    }
    this.outputSelectEl.classList.remove('hidden');
    this.outputSelectEl.onchange = () => {
      const id = this.outputSelectEl.value;
      for (const tile of this.tiles.values()) {
        const v = tile.querySelector('video');
        if (v && typeof v.setSinkId === 'function') v.setSinkId(id).catch(() => {});
      }
    };
  }

  startTelemetryLoop() {
    if (this.statsTimer) clearInterval(this.statsTimer);
    this.statsTimer = setInterval(async () => {
      if (!this.joined) return;
      let directStreams = 0;
      let relayedStreams = 0;
      let directBytes = 0;
      let relayedBytes = 0;

      for (const [, entry] of this.peers) {
        const stats = await entry.pc.getStats().catch(() => null);
        if (!stats) continue;
        let activePair = null;
        const candidates = new Map();
        stats.forEach((r) => {
          if (r.type === 'local-candidate' || r.type === 'remote-candidate') candidates.set(r.id, r);
          if (r.type === 'candidate-pair' && r.state === 'succeeded' && (r.nominated || r.selected)) {
            activePair = r;
          }
        });
        if (activePair) {
          const local = candidates.get(activePair.localCandidateId);
          const remote = candidates.get(activePair.remoteCandidateId);
          const isRelayed = local?.candidateType === 'relay' || remote?.candidateType === 'relay';
          const bytes = (activePair.bytesSent || 0) + (activePair.bytesReceived || 0);
          if (isRelayed) {
            relayedStreams += 1;
            relayedBytes += bytes;
          } else {
            directStreams += 1;
            directBytes += bytes;
          }
        }
      }

      const now = Date.now();
      const dt = Math.max(1, (now - (this.lastBytes.ts || now - 3000)) / 1000);
      const totalDelta = Math.max(0, (directBytes + relayedBytes) - (this.lastBytes.direct + this.lastBytes.relayed));
      const kbps = (totalDelta * 8) / (dt * 1000);
      this.lastBytes = { direct: directBytes, relayed: relayedBytes, ts: now };

      if (this.showTelemetry && this.telemetryEl) {
        const mb = ((directBytes + relayedBytes) / 1e6).toFixed(1);
        const relMb = (relayedBytes / 1e6).toFixed(1);
        this.telemetryEl.textContent = `${directStreams} direct · ${relayedStreams} relayed · ${Math.round(kbps)} kbps · ${mb} MB (${relMb} MB relay)`;
      }
      if (this.showTelemetry && this.sendTelemetry) {
        this.sendTelemetry({
          direct_video_streams: directStreams,
          relayed_video_streams: relayedStreams,
          estimated_tx_kbps: kbps / 2,
          estimated_rx_kbps: kbps / 2,
          relayed_bytes_session: relayedBytes,
          direct_bytes_session: directBytes,
        });
      }
    }, 3000);
  }
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
