import Foundation
import SwiftUI
import Observation
import FCHMobileCore

#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(WebRTC) && canImport(UIKit)
@preconcurrency import WebRTC
#endif

/// Media state reported by a remote seat over the house `signal` WebSocket channel.
struct PeerMediaStatus: Equatable, Sendable {
    var audioEnabled: Bool = true
    var videoEnabled: Bool = true
    var inExternalCall: Bool = false
}

/// Native iOS/iPadOS WebRTC family hangout engine matching `web/video.js` and `crates/fch-core/src/protocol.rs`.
/// Runs direct P2P first with Cloudflare TURN/STUN fallback from `ice_servers`, polite/impolite
/// glare handling, small crisp 4:3 camera capture, and non-clobbering "On another call" mode.
@MainActor
@Observable
final class LiveVideoManager {
    private(set) var isJoined: Bool = false
    private(set) var localAudioEnabled: Bool = false
    private(set) var localVideoEnabled: Bool = false
    private(set) var inExternalCall: Bool = false
    private(set) var peerMediaStates: [String: PeerMediaStatus] = [:]
    private(set) var activeVideoSeatIDs: Set<String> = []
    private(set) var hasLocalVideoTrack: Bool = false
    private(set) var trackRevision: Int = 0

    var onSendSignal: (@Sendable (String, LiveSignalPayload) -> Void)?

    #if canImport(WebRTC) && canImport(UIKit)
    private static let sslInitialized: Bool = {
        RTCInitializeSSL()
        return true
    }()

    private var joinGeneration = 0
    private var factory: RTCPeerConnectionFactory?
    private var localAudioTrack: RTCAudioTrack?
    private var localVideoSource: RTCVideoSource?
    private var localVideoTrack: RTCVideoTrack?
    private var cameraCapturer: RTCCameraVideoCapturer?
    private var isCapturingCamera: Bool = false

    private var mySeatID: String = ""
    private var iceServers: [RTCIceServer] = []
    private var lowBandwidth: Bool = false
    private var peers: [String: PeerEntry] = [:]

    fileprivate final class PeerEntry: NSObject, @unchecked Sendable {
        let peerID: String
        let polite: Bool
        let connection: RTCPeerConnection
        var makingOffer = false
        var pendingCandidates: [RTCIceCandidate] = []
        var remoteVideoTrack: RTCVideoTrack?
        var remoteAudioTracks: [RTCAudioTrack] = []
        weak var owner: LiveVideoManager?

        init(peerID: String, polite: Bool, connection: RTCPeerConnection, owner: LiveVideoManager) {
            self.peerID = peerID
            self.polite = polite
            self.connection = connection
            self.owner = owner
            super.init()
            connection.delegate = self
        }
    }
    #endif

    func configure(mySeatID: String, iceServers rawServers: [JSONValue], lowBandwidth: Bool) {
        #if canImport(WebRTC) && canImport(UIKit)
        _ = Self.sslInitialized
        self.mySeatID = mySeatID
        self.lowBandwidth = lowBandwidth
        self.iceServers = Self.parseICEServers(rawServers)
        if self.factory == nil {
            let encoderFactory = RTCDefaultVideoEncoderFactory()
            let decoderFactory = RTCDefaultVideoDecoderFactory()
            self.factory = RTCPeerConnectionFactory(encoderFactory: encoderFactory, decoderFactory: decoderFactory)
        }
        #endif
    }

    func join(audioEnabled: Bool, videoEnabled: Bool, inExternalCall: Bool) async {
        self.inExternalCall = inExternalCall
        self.localAudioEnabled = inExternalCall ? false : audioEnabled
        self.localVideoEnabled = inExternalCall ? false : videoEnabled
        #if canImport(WebRTC) && canImport(UIKit)
        guard let factory else { return }
        joinGeneration &+= 1
        let generation = joinGeneration

        // Presence can arrive during either permission sheet. A connection created
        // here would negotiate without our senders for the entire call.
        if localAudioEnabled {
            let granted = await requestMicPermission()
            guard generation == joinGeneration else { return }
            if !granted { localAudioEnabled = false }
        }
        if localVideoEnabled {
            let granted = await requestCameraPermission()
            guard generation == joinGeneration else { return }
            if !granted { localVideoEnabled = false }
        }
        if !inExternalCall && (localAudioEnabled || localVideoEnabled) {
            configureAudioSession()
        } else if inExternalCall {
            deactivateAudioSession()
        }

        if localAudioTrack == nil {
            let audioConstraints = RTCMediaConstraints(
                mandatoryConstraints: nil,
                optionalConstraints: [
                    "googEchoCancellation": "true",
                    "googNoiseSuppression": "true",
                    "googAutoGainControl": "true",
                ]
            )
            let audioSource = factory.audioSource(with: audioConstraints)
            let track = factory.audioTrack(with: audioSource, trackId: "fch-audio-\(mySeatID)")
            track.isEnabled = localAudioEnabled && !inExternalCall
            localAudioTrack = track
        } else {
            localAudioTrack?.isEnabled = localAudioEnabled && !inExternalCall
        }

        if localVideoSource == nil {
            let videoSource = factory.videoSource()
            let track = factory.videoTrack(with: videoSource, trackId: "fch-video-\(mySeatID)")
            track.isEnabled = localVideoEnabled && !inExternalCall
            localVideoSource = videoSource
            localVideoTrack = track
            cameraCapturer = RTCCameraVideoCapturer(delegate: videoSource)
        } else {
            localVideoTrack?.isEnabled = localVideoEnabled && !inExternalCall
        }

        if localVideoEnabled && !inExternalCall {
            startCameraCapture()
        } else {
            stopCameraCapture()
        }

        hasLocalVideoTrack = localVideoTrack != nil && localVideoEnabled && !inExternalCall
        trackRevision &+= 1
        #endif
        isJoined = true
    }

    func updateMediaState(audioEnabled: Bool, videoEnabled: Bool, inExternalCall: Bool) async {
        self.inExternalCall = inExternalCall
        self.localAudioEnabled = inExternalCall ? false : audioEnabled
        self.localVideoEnabled = inExternalCall ? false : videoEnabled

        #if canImport(WebRTC) && canImport(UIKit)
        let generation = joinGeneration
        if !inExternalCall && localAudioEnabled {
            let ok = await requestMicPermission()
            guard generation == joinGeneration else { return }
            if !ok { self.localAudioEnabled = false }
        }
        if !inExternalCall && localVideoEnabled {
            let ok = await requestCameraPermission()
            guard generation == joinGeneration else { return }
            if !ok { self.localVideoEnabled = false }
        }

        localAudioTrack?.isEnabled = self.localAudioEnabled && !inExternalCall
        localVideoTrack?.isEnabled = self.localVideoEnabled && !inExternalCall

        for entry in peers.values {
            for audio in entry.remoteAudioTracks {
                audio.isEnabled = !inExternalCall
            }
        }

        if self.localVideoEnabled && !inExternalCall {
            startCameraCapture()
        } else {
            stopCameraCapture()
        }

        if inExternalCall {
            deactivateAudioSession()
        } else if self.localAudioEnabled || self.localVideoEnabled {
            configureAudioSession()
        }

        hasLocalVideoTrack = localVideoTrack != nil && self.localVideoEnabled && !inExternalCall
        trackRevision &+= 1
        #endif
    }

    func syncOnlinePeers(_ onlineSeatIDs: [String]) {
        #if canImport(WebRTC) && canImport(UIKit)
        guard isJoined, !mySeatID.isEmpty else { return }
        let onlineSet = Set(onlineSeatIDs)

        for (peerID, entry) in peers where !onlineSet.contains(peerID) {
            entry.connection.close()
            peers.removeValue(forKey: peerID)
            activeVideoSeatIDs.remove(peerID)
            peerMediaStates.removeValue(forKey: peerID)
            trackRevision &+= 1
        }

        for peerID in onlineSeatIDs where peerID != mySeatID {
            if peers[peerID] == nil {
                let polite = mySeatID < peerID
                if let entry = ensurePeer(peerID: peerID, polite: polite), peerMediaStates[peerID] != nil {
                    offerIfReady(entry)
                }
            }
        }
        #endif
    }

    func handleSignal(fromSeat: String, payload: LiveSignalPayload) {
        switch payload {
        case let .mediaState(audio, video, external, _):
            peerMediaStates[fromSeat] = PeerMediaStatus(
                audioEnabled: audio,
                videoEnabled: video,
                inExternalCall: external
            )
            #if canImport(WebRTC) && canImport(UIKit)
            if let entry = peers[fromSeat] { offerIfReady(entry) }
            #endif
            return

        case .offer, .answer, .iceCandidate:
            break
        }

        #if canImport(WebRTC) && canImport(UIKit)
        guard isJoined, !mySeatID.isEmpty, fromSeat != mySeatID else { return }
        let polite = mySeatID < fromSeat
        guard let entry = ensurePeer(peerID: fromSeat, polite: polite) else { return }
        let pc = entry.connection

        switch payload {
        case .offer(let sdp):
            let offerCollision = entry.makingOffer || pc.signalingState != .stable
            if !entry.polite && offerCollision {
                return
            }
            accept(.offer, sdp: sdp, from: entry)

        case .answer(let sdp):
            accept(.answer, sdp: sdp, from: entry)

        case .iceCandidate(let raw):
            guard let candidate = Self.parseICECandidate(raw) else { return }
            if pc.remoteDescription == nil {
                entry.pendingCandidates.append(candidate)
            } else {
                pc.add(candidate) { _ in }
            }

        case .mediaState:
            break
        }
        #endif
    }

    func leave() {
        isJoined = false
        hasLocalVideoTrack = false
        activeVideoSeatIDs.removeAll()
        peerMediaStates.removeAll()

        #if canImport(WebRTC) && canImport(UIKit)
        joinGeneration &+= 1
        stopCameraCapture()
        for entry in peers.values {
            entry.connection.close()
        }
        peers.removeAll()
        localAudioTrack = nil
        localVideoTrack = nil
        localVideoSource = nil
        cameraCapturer = nil
        deactivateAudioSession()
        #endif

        trackRevision &+= 1
    }

    #if canImport(WebRTC) && canImport(UIKit)
    func remoteVideoTrack(for seatID: String) -> RTCVideoTrack? {
        peers[seatID]?.remoteVideoTrack
    }

    var selfVideoTrack: RTCVideoTrack? {
        (localVideoEnabled && !inExternalCall) ? localVideoTrack : nil
    }

    private func ensurePeer(peerID: String, polite: Bool) -> PeerEntry? {
        if let existing = peers[peerID] { return existing }
        let config = RTCConfiguration()
        config.iceServers = iceServers
        config.sdpSemantics = .unifiedPlan
        config.enableImplicitRollback = polite
        config.continualGatheringPolicy = .gatherContinually

        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let factory, let pc = factory.peerConnection(with: config, constraints: constraints, delegate: nil) else {
            return nil
        }

        let streamIDs = ["fch-stream-\(mySeatID)"]
        if let audio = localAudioTrack {
            pc.add(audio, streamIds: streamIDs)
        }
        if let video = localVideoTrack {
            pc.add(video, streamIds: streamIDs)
        }

        let entry = PeerEntry(peerID: peerID, polite: polite, connection: pc, owner: self)
        peers[peerID] = entry
        // Late arrivals missed the broadcast sent when we sat down.
        onSendSignal?(peerID, .mediaState(audioEnabled: localAudioEnabled,
            videoEnabled: localVideoEnabled, inExternalCall: inExternalCall, sharingMoment: false))
        return entry
    }

    private func offerIfReady(_ entry: PeerEntry) {
        let pc = entry.connection
        guard isJoined, !entry.polite, !entry.makingOffer,
              pc.signalingState == .stable, pc.remoteDescription == nil else { return }
        entry.makingOffer = true
        Task { @MainActor in
            defer { entry.makingOffer = false }
            do {
                let offer = try await pc.offer(for: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
                guard peers[entry.peerID] === entry, pc.signalingState == .stable else { return }
                try await pc.setLocalDescription(offer)
                guard peers[entry.peerID] === entry else { return }
                onSendSignal?(entry.peerID, .offer(sdp: offer.sdp))
            } catch {
                // A simultaneous remote offer or the seat leaving can cancel negotiation.
            }
        }
    }

    private func accept(_ type: RTCSdpType, sdp: String, from entry: PeerEntry) {
        let pc = entry.connection
        Task { @MainActor in
            do {
                try await pc.setRemoteDescription(RTCSessionDescription(type: type, sdp: sdp))
                guard peers[entry.peerID] === entry else { return }
                for candidate in entry.pendingCandidates { try? await pc.add(candidate) }
                entry.pendingCandidates.removeAll()
                guard type == .offer else { return }
                let answer = try await pc.answer(for: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
                try await pc.setLocalDescription(answer)
                guard peers[entry.peerID] === entry else { return }
                onSendSignal?(entry.peerID, .answer(sdp: answer.sdp))
            } catch {
                // A closed or superseded connection cannot accept a late description.
            }
        }
    }

    private func startCameraCapture() {
        guard !isCapturingCamera, let capturer = cameraCapturer else { return }
        let devices = RTCCameraVideoCapturer.captureDevices()
        guard let front = devices.first(where: { $0.position == .front }) ?? devices.first else { return }

        let targetW: Int32 = lowBandwidth ? 320 : 640
        let targetH: Int32 = lowBandwidth ? 240 : 480
        let targetFPS: Int = lowBandwidth ? 15 : 24

        let formats = RTCCameraVideoCapturer.supportedFormats(for: front)
        var bestFormat: AVCaptureDevice.Format?
        var bestDiff = Int32.max
        for format in formats {
            let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let diff = abs(dims.width - targetW) + abs(dims.height - targetH)
            if diff < bestDiff {
                bestDiff = diff
                bestFormat = format
            }
        }
        guard let chosenFormat = bestFormat else { return }
        let maxFPS = chosenFormat.videoSupportedFrameRateRanges.map { Int($0.maxFrameRate) }.max() ?? targetFPS
        let fps = min(targetFPS, max(10, maxFPS))

        isCapturingCamera = true
        capturer.startCapture(with: front, format: chosenFormat, fps: fps) { _ in }
    }

    private func stopCameraCapture() {
        guard isCapturingCamera, let capturer = cameraCapturer else { return }
        isCapturingCamera = false
        capturer.stopCapture {}
    }

    private func configureAudioSession() {
        let rtcAudio = RTCAudioSession.sharedInstance()
        rtcAudio.lockForConfiguration()
        defer { rtcAudio.unlockForConfiguration() }
        do {
            #if compiler(>=6.2)
            let bt: AVAudioSession.CategoryOptions = .allowBluetoothHFP
            #else
            let bt: AVAudioSession.CategoryOptions = .allowBluetooth
            #endif
            try rtcAudio.setCategory(
                AVAudioSession.Category.playAndRecord,
                with: [.defaultToSpeaker, bt, .allowBluetoothA2DP]
            )
            try rtcAudio.setMode(AVAudioSession.Mode.videoChat)
            try rtcAudio.setActive(true)
        } catch {
            // Defer gracefully if audio session cannot activate yet.
        }
    }

    private func deactivateAudioSession() {
        let rtcAudio = RTCAudioSession.sharedInstance()
        rtcAudio.lockForConfiguration()
        defer { rtcAudio.unlockForConfiguration() }
        try? rtcAudio.setActive(false)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func requestCameraPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    private func requestMicPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    private static func parseICEServers(_ raw: [JSONValue]) -> [RTCIceServer] {
        var parsed: [RTCIceServer] = []
        for entry in raw {
            guard case .object(let dict) = entry else { continue }
            var urls: [String] = []
            if case .string(let single) = dict["urls"] {
                urls = [single]
            } else if case .array(let list) = dict["urls"] {
                urls = list.compactMap { if case .string(let s) = $0 { return s } else { return nil } }
            }
            guard !urls.isEmpty else { continue }
            let username: String? = {
                if case .string(let s) = dict["username"] { return s }
                return nil
            }()
            let credential: String? = {
                if case .string(let s) = dict["credential"] { return s }
                return nil
            }()
            parsed.append(RTCIceServer(urlStrings: urls, username: username, credential: credential))
        }
        return parsed
    }

    private static func parseICECandidate(_ raw: JSONValue) -> RTCIceCandidate? {
        guard case .object(let dict) = raw,
              case .string(let sdp) = dict["candidate"]
        else {
            return nil
        }
        let sdpMid: String? = {
            if case .string(let s) = dict["sdpMid"] { return s }
            return nil
        }()
        let lineIndex: Int32 = {
            if case .int(let n) = dict["sdpMLineIndex"] { return Int32(n) }
            if case .uint(let n) = dict["sdpMLineIndex"], let v = Int32(exactly: n) { return v }
            if case .double(let d) = dict["sdpMLineIndex"] { return Int32(d) }
            return 0
        }()
        return RTCIceCandidate(sdp: sdp, sdpMLineIndex: lineIndex, sdpMid: sdpMid)
    }

    private func handleRemoteVideoTrack(_ track: RTCVideoTrack, for peerID: String) {
        peers[peerID]?.remoteVideoTrack = track
        activeVideoSeatIDs.insert(peerID)
        trackRevision &+= 1
    }

    private func handleRemoteAudioTrack(_ track: RTCAudioTrack, for peerID: String) {
        track.isEnabled = !inExternalCall
        peers[peerID]?.remoteAudioTracks.append(track)
    }
    #endif
}

#if canImport(WebRTC) && canImport(UIKit)
extension LiveVideoManager.PeerEntry: RTCPeerConnectionDelegate {
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        let pid = self.peerID
        if let vTrack = stream.videoTracks.first {
            Task { @MainActor [weak owner] in
                owner?.handleRemoteVideoTrack(vTrack, for: pid)
            }
        }
        for aTrack in stream.audioTracks {
            Task { @MainActor [weak owner] in
                owner?.handleRemoteAudioTrack(aTrack, for: pid)
            }
        }
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}

    // Both transceivers are installed up front. The two seats negotiate once
    // after exchanging media states, including for a listener with no camera.
    nonisolated func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        if newState == .disconnected || newState == .failed || newState == .closed {
            let pid = self.peerID
            Task { @MainActor [weak owner] in
                owner?.activeVideoSeatIDs.remove(pid)
                owner?.trackRevision &+= 1
            }
        }
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        var obj: [String: JSONValue] = [
            "candidate": .string(candidate.sdp),
            "sdpMLineIndex": .int(Int64(candidate.sdpMLineIndex)),
        ]
        if let mid = candidate.sdpMid {
            obj["sdpMid"] = .string(mid)
        }
        let payload = LiveSignalPayload.iceCandidate(candidate: .object(obj))
        let pid = self.peerID
        Task { @MainActor [weak owner] in
            owner?.onSendSignal?(pid, payload)
        }
    }

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams mediaStreams: [RTCMediaStream]) {
        let pid = self.peerID
        if let vTrack = rtpReceiver.track as? RTCVideoTrack {
            Task { @MainActor [weak owner] in
                owner?.handleRemoteVideoTrack(vTrack, for: pid)
            }
        } else if let aTrack = rtpReceiver.track as? RTCAudioTrack {
            Task { @MainActor [weak owner] in
                owner?.handleRemoteAudioTrack(aTrack, for: pid)
            }
        }
    }
}

/// Hardware-accelerated Metal WebRTC video surface filling a small 4:3 seat frame cleanly.
struct LiveVideoTrackView: UIViewRepresentable {
    let track: RTCVideoTrack
    var mirror: Bool = false

    final class Coordinator {
        var boundTrack: RTCVideoTrack?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> RTCMTLVideoView {
        let view = RTCMTLVideoView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.videoContentMode = .scaleAspectFill
        view.clipsToBounds = true
        if mirror {
            view.transform = CGAffineTransform(scaleX: -1, y: 1)
        }
        track.add(view)
        context.coordinator.boundTrack = track
        return view
    }

    func updateUIView(_ uiView: RTCMTLVideoView, context: Context) {
        if context.coordinator.boundTrack !== track {
            context.coordinator.boundTrack?.remove(uiView)
            track.add(uiView)
            context.coordinator.boundTrack = track
        }
        uiView.transform = mirror ? CGAffineTransform(scaleX: -1, y: 1) : .identity
    }

    static func dismantleUIView(_ uiView: RTCMTLVideoView, coordinator: Coordinator) {
        coordinator.boundTrack?.remove(uiView)
        coordinator.boundTrack = nil
    }
}
#endif
