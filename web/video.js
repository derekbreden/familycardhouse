// Embedded WebRTC voice & video + parlor around-the-table seat mounting:
// - Default layout ("around_table") mounts small 4:3 cameras directly inside each player's chair
//   around the baize perimeter so cards stay hero and nobody is put on a spotlight stage.
// - Also supports "top_strip", "side_dock", "floating_tiles", "audio_only", and "external_call".
// - Direct P2P first, Cloudflare TURN fallback when configured.
// - Pinch-to-zoom / wheel-zoom on video tiles, draggable floating tiles, Picture-in-Picture,
//   background-tab audio keep-alive and speaker selection.

import { applyPlayerNameSizing } from './player-name.js';

export class VideoHangout {
  constructor({
    gridEl,
    dockEl,
    outputSelectEl,
    sendSignal,
    sendMediaState,
    onStateChange,
  }) {
    this.gridEl = gridEl;
    this.dockEl = dockEl;
    this.outputSelectEl = outputSelectEl;
    this.sendSignal = sendSignal;
    this.sendMediaState = sendMediaState;
    this.onStateChange = onStateChange || (() => {});

    this.joined = false;
    this.audioEnabled = true;
    this.videoEnabled = true;
    this.inExternalCall = false;
    this.savedMediaBeforeExternalCall = null;
    this.preferredAudio = true;
    this.preferredVideo = true;
    this.lowBandwidth = false;
    this.layout = 'around_table';
    this.mySeatId = null;
    this.myName = 'You';
    this.seatNames = new Map();
    this.peerMediaStates = new Map(); // seatId -> { audio_enabled, video_enabled, in_external_call }
    this.iceServers = [{ urls: ['stun:stun.cloudflare.com:3478', 'stun:stun.l.google.com:19302'] }];

    this.localStream = null;
    this.peers = new Map();
    this.rejoining = new Set();
    this.tiles = new Map(); // seatId -> HTMLElement (.video-tile)
    this.lastMountRoot = null;
    window.addEventListener('resize', () => this.placeFloatingTiles());

    // Keep audio flowing cleanly if a phone switches to Messages/Photos briefly.
    document.addEventListener('visibilitychange', () => {
      if (!this.joined || !this.localStream) return;
      for (const track of this.localStream.getAudioTracks()) {
        if (this.audioEnabled && !this.inExternalCall) track.enabled = true;
      }
    });
  }

  formatSelfLabel(name) {
    const trimmed = String(name || '').trim();
    if (!trimmed || trimmed.toLowerCase() === 'you') return 'You';
    if (/\(you\)$/i.test(trimmed)) return trimmed;
    return `${trimmed} (You)`;
  }

  configure({ mySeatId, myName, seats, iceServers, prefs }) {
    if (mySeatId !== undefined) this.mySeatId = mySeatId;
    if (myName) this.myName = myName;
    if (Array.isArray(seats)) {
      this.seatNames.clear();
      for (const s of seats) {
        this.seatNames.set(s.id, s.name);
        const badge = this.tiles.get(s.id)?.querySelector('.tile-label');
        const label = badge?.querySelector('span');
        if (label) {
          label.textContent = s.id === this.mySeatId ? this.formatSelfLabel(s.name) : s.name;
          applyPlayerNameSizing(badge, s.name);
        }
      }
    }
    if (Array.isArray(iceServers)) {
      this.iceServers = iceServers;
    }
    if (prefs) {
      if (typeof prefs.auto_join_audio === 'boolean') this.preferredAudio = prefs.auto_join_audio;
      if (typeof prefs.auto_join_camera === 'boolean') this.preferredVideo = prefs.auto_join_camera;
      if (this.lowBandwidth !== Boolean(prefs.prefer_low_bandwidth)) {
        this.lowBandwidth = Boolean(prefs.prefer_low_bandwidth);
        for (const track of this.localStream?.getVideoTracks() || []) {
          track.applyConstraints(this.videoConstraints()).catch(() => {});
        }
      }
      if (prefs.video_layout && prefs.video_layout !== this.layout) this.setLayout(prefs.video_layout);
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
    if (this.inExternalCall !== (this.layout === 'external_call')) {
      this.setExternalCall(this.layout === 'external_call');
    }
    if (this.layout === 'audio_only' && this.joined) this.setTrackEnabled('video', false);
    this.remountTiles();
    this.onStateChange();
  }

  videoConstraints() {
    return this.lowBandwidth
      ? { width: { ideal: 320 }, height: { ideal: 240 }, frameRate: { ideal: 15 } }
      : { width: { ideal: 640 }, height: { ideal: 480 }, frameRate: { ideal: 24 } };
  }

  placeFloatingTiles() {
    if (this.layout !== 'floating_tiles') return;
    const gap = 8;
    const width = 168, height = 126;
    const rows = Math.max(1, Math.floor((innerHeight - 72) / (height + gap)));
    let slot = 0;
    for (const tile of this.tiles.values()) {
      const column = Math.floor(slot / rows);
      const parsedX = Number.parseFloat(tile.style.left);
      const parsedY = Number.parseFloat(tile.style.top);
      const x = Number.isFinite(parsedX) ? parsedX : innerWidth - (column + 1) * (width + gap);
      const y = Number.isFinite(parsedY) ? parsedY : 72 + (slot % rows) * (height + gap);
      tile.style.left = Math.max(gap, Math.min(x, innerWidth - width - gap)) + 'px';
      tile.style.top = Math.max(gap, Math.min(y, innerHeight - height - gap)) + 'px';
      slot++;
    }
  }

  async join({ audio = true, video = true, audioOnly = false, silentOnNoDevice = false } = {}) {
    if (this.joined) return true;
    if (this.localStream) return false;

    this.inExternalCall = false;
    this.savedMediaBeforeExternalCall = null;
    const stream = this.localStream = new MediaStream();
    const videoConstraints = video && !audioOnly && this.videoConstraints();
    const audioConstraints = audio
      ? { echoCancellation: true, noiseSuppression: true, autoGainControl: true }
      : false;

    const capture = async constraints => {
      if (stream !== this.localStream) return;
      const media = await navigator.mediaDevices.getUserMedia(constraints);
      for (const track of media.getTracks()) this.attachLocalTrack(stream, track);
    };
    if (navigator.mediaDevices?.getUserMedia && (audioConstraints || videoConstraints)) {
      try {
        await capture({ audio: audioConstraints, video: videoConstraints });
      } catch (error) {
        if (audioConstraints && videoConstraints) {
          // A combined request fails if either device is missing or blocked.
          // After a denial use only devices the browser already allows.
          const denied = error.name === 'NotAllowedError' || error.name === 'SecurityError';
          for (const [name, constraints] of [
            ['microphone', { audio: audioConstraints }], ['camera', { video: videoConstraints }],
          ]) {
            if (stream !== this.localStream) return false;
            try {
              if (denied && (await navigator.permissions.query({ name })).state !== 'granted') continue;
              await capture(constraints);
            } catch {}
          }
        }
      }
    }

    if (stream !== this.localStream) return false;
    this.audioEnabled = stream.getAudioTracks().length > 0;
    this.videoEnabled = stream.getVideoTracks().length > 0;
    if (silentOnNoDevice && !this.audioEnabled && !this.videoEnabled && (audioConstraints || videoConstraints)) {
      this.localStream = null;
      return false;
    }
    this.joined = true;
    const selfLabel = this.formatSelfLabel(this.myName);
    this.ensureTile(this.mySeatId || 'self', selfLabel, this.localStream, true);
    await this.populateAudioOutputs();
    if (stream !== this.localStream) return false;
    this.broadcastMedia();
    this.remountTiles();
    this.onStateChange();
    return true;
  }

  leave() {
    this.joined = false;
    this.savedMediaBeforeExternalCall = null;
    this.rejoining = new Set(this.peers.keys());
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
    this.broadcastMedia();
    this.remountTiles();
    this.onStateChange();
  }

  broadcastMedia() {
    this.sendMediaState(this.mediaState());
  }

  mediaState() {
    return {
      audio_enabled: this.joined && this.audioEnabled && !this.inExternalCall,
      video_enabled: this.joined && this.videoEnabled && !this.inExternalCall,
      in_external_call: this.inExternalCall,
    };
  }

  attachLocalTrack(stream, track) {
    // The seat or its sharing choices can change while a permission sheet is open.
    if (stream !== this.localStream || this.inExternalCall ||
        (track.kind === 'video' && this.layout === 'audio_only') ||
        stream.getTracks().some(t => t.kind === track.kind && t.readyState === 'live')) {
      track.stop();
      return false;
    }
    stream.addTrack(track);
    track.addEventListener('ended', () => {
      stream.removeTrack(track);
      if (stream === this.localStream && this.joined) this.setTrackEnabled(track.kind, false);
    }, { once: true });
    return true;
  }

  async setTrackEnabled(kind, enabled) {
    const stream = this.localStream;
    if (!this.joined || !stream || this.inExternalCall) return;
    let track = stream.getTracks().find(t => t.kind === kind && t.readyState === 'live');
    // A player who joined muted never granted microphone access.
    if (enabled && !track) {
      try {
        const media = await navigator.mediaDevices.getUserMedia({
          [kind]: kind === 'video' ? this.videoConstraints() : true,
        });
        track = media.getTracks()[0];
        if (!this.attachLocalTrack(stream, track)) return;
        for (const { pc } of [...this.peers.values()]) {
          if (stream !== this.localStream || this.inExternalCall || track.readyState === 'ended') return;
          if (pc.signalingState === 'closed') continue;
          const prior = pc.getSenders().find(s => s.track?.kind === kind && s.track.readyState === 'ended');
          if (prior) await prior.replaceTrack(track);
          else pc.addTrack(track, stream);
        }
        if (stream !== this.localStream || this.inExternalCall || track.readyState === 'ended') return;
      } catch {
        throw new Error(kind === 'audio' ? 'Allow microphone access to speak.' : 'Allow camera access to share video.');
      }
    }
    if (track) track.enabled = enabled;
    if (kind === 'audio') this.audioEnabled = enabled;
    else this.videoEnabled = enabled;
    this.broadcastMedia();
    this.remountTiles();
    this.onStateChange();
  }

  setExternalCall(onExternal) {
    const wasExternal = this.inExternalCall;
    this.inExternalCall = Boolean(onExternal);
    if (this.inExternalCall && !this.joined && this.localStream) return this.leave();
    if (this.inExternalCall && this.joined) {
      // Do not clobber the user's active FaceTime/Discord/phone call.
      if (!wasExternal) {
        this.savedMediaBeforeExternalCall = {
          audio: this.audioEnabled,
          video: this.videoEnabled,
        };
      }
      this.audioEnabled = false;
      this.videoEnabled = false;
      if (this.localStream) {
        for (const t of this.localStream.getTracks()) t.enabled = false;
      }
      for (const tile of this.tiles.values()) {
        const v = tile.querySelector('video');
        if (v) v.muted = true;
      }
    } else if (!this.inExternalCall && this.joined) {
      if (wasExternal) {
        const prior = this.savedMediaBeforeExternalCall;
        this.savedMediaBeforeExternalCall = null;
        const wantAudio = prior ? prior.audio : this.preferredAudio;
        const wantVideo = this.layout === 'audio_only' ? false : (prior ? prior.video : this.preferredVideo);
        const audioTracks = this.localStream?.getAudioTracks().filter(t => t.readyState === 'live') || [];
        const videoTracks = this.localStream?.getVideoTracks().filter(t => t.readyState === 'live') || [];
        for (const t of audioTracks) t.enabled = wantAudio;
        for (const t of videoTracks) t.enabled = wantVideo;
        this.audioEnabled = wantAudio && audioTracks.length > 0;
        this.videoEnabled = wantVideo && videoTracks.length > 0;
      }
      for (const [id, tile] of this.tiles) {
        const v = tile.querySelector('video');
        if (v && id !== (this.mySeatId || 'self')) v.muted = false;
      }
    }
    this.broadcastMedia();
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
    const onlineSet = new Set(onlineSeatIds || []);
    for (const id of this.peerMediaStates.keys()) {
      if (!onlineSet.has(id)) {
        this.peerMediaStates.delete(id);
        this.rejoining.delete(id);
      }
    }
    if (!this.joined || !this.mySeatId) return;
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
    const entry = { pc, stream: remoteStream, polite, makingOffer: false, candidates: [] };
    this.peers.set(peerId, entry);

    if (this.localStream) {
      for (const track of this.localStream.getTracks()) {
        pc.addTrack(track, this.localStream);
      }
    }

    pc.onicecandidate = (ev) => {
      if (ev.candidate && this.peers.get(peerId) === entry) {
        this.sendSignal(peerId, { signal: 'ice_candidate', candidate: ev.candidate.toJSON() });
      }
    };

    pc.ontrack = (ev) => {
      if (this.peers.get(peerId) !== entry) return;
      for (const track of ev.streams[0]?.getTracks() || [ev.track]) {
        remoteStream.addTrack(track);
      }
      const label = this.seatNames.get(peerId) || 'Family';
      this.ensureTile(peerId, label, remoteStream, false);
      this.remountTiles();
      this.onStateChange();
    };

    // One initial offer per pair, after both sides have finished their permission
    // prompts. Subsequent changes (e.g. turning a camera on) can come from either.
    pc.onnegotiationneeded = () => {
      if (pc.remoteDescription) this.offer(peerId);
    };
    this.sendSignal(peerId, { signal: 'media_state', ...this.mediaState(), sharing_moment: false });
    if (this.peerMediaStates.has(peerId)) this.offer(peerId);
    return entry;
  }

  async offer(peerId) {
    const entry = this.peers.get(peerId);
    if (!entry || entry.makingOffer || entry.pc.signalingState !== 'stable') return;
    const { pc } = entry;
    if (!pc.remoteDescription && entry.polite && !this.rejoining.has(peerId)) return;
    this.rejoining.delete(peerId);
    entry.makingOffer = true;
    try {
      if (!pc.remoteDescription) {
        // A listener still needs both media sections in the first offer.
        for (const kind of ['audio', 'video']) {
          if (!pc.getTransceivers().some(t => t.receiver.track.kind === kind)) {
            pc.addTransceiver(kind, { direction: 'recvonly' });
          }
        }
      }
      await pc.setLocalDescription();
      if (this.peers.get(peerId) === entry && pc.localDescription?.type === 'offer') {
        this.sendSignal(peerId, { signal: 'offer', sdp: pc.localDescription.sdp });
      }
    } catch {
      // Closing this seat or accepting a simultaneous offer cancels our offer.
    } finally {
      entry.makingOffer = false;
    }
  }

  async handleSignal(fromSeat, payload) {
    if (!payload) return;
    if (payload.signal === 'media_state') {
      this.peerMediaStates.set(fromSeat, {
        audio_enabled: Boolean(payload.audio_enabled),
        video_enabled: Boolean(payload.video_enabled),
        in_external_call: Boolean(payload.in_external_call),
      });
      if (!this.peers.get(fromSeat)?.pc.remoteDescription) this.offer(fromSeat);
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
      if (this.peers.get(fromSeat) !== entry) return;
      this.sendSignal(fromSeat, { signal: 'answer', sdp: pc.localDescription.sdp });
    } else if (payload.signal === 'answer') {
      await pc.setRemoteDescription({ type: 'answer', sdp: payload.sdp }).catch(() => {});
    } else if (payload.signal === 'ice_candidate' && payload.candidate) {
      if (!pc.remoteDescription) entry.candidates.push(payload.candidate);
      else await pc.addIceCandidate(payload.candidate).catch(() => {});
    }
    if (pc.remoteDescription) {
      for (const c of entry.candidates.splice(0)) await pc.addIceCandidate(c).catch(() => {});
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
      const baseName = this.seatNames.get(seatId) || label.replace(/\s*\(you\)$/i, '');
      applyPlayerNameSizing(badge, baseName);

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
      this.placeFloatingTiles();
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
      pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (tile.classList.contains('floating') || pointers.size >= 2) {
        for (const pid of pointers.keys()) {
          try { tile.setPointerCapture(pid); } catch {}
        }
      }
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
        tile.style.left = `${Math.max(8, Math.min(innerWidth - tile.offsetWidth - 8, e.clientX - dragOffset.dx))}px`;
        tile.style.top = `${Math.max(8, Math.min(innerHeight - tile.offsetHeight - 8, e.clientY - dragOffset.dy))}px`;
      }
    });

    const endPtr = (e) => {
      pointers.delete(e.pointerId);
      if (pointers.size < 2) pinchStartDist = 0;
      if (pointers.size === 0) dragOffset = null;
    };
    tile.addEventListener('pointerup', endPtr);
    tile.addEventListener('pointercancel', endPtr);
    tile.addEventListener('lostpointercapture', endPtr);
    tile.addEventListener('pointerleave', (e) => {
      if (!tile.hasPointerCapture?.(e.pointerId)) endPtr(e);
    });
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
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
