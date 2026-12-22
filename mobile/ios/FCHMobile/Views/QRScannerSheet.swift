import SwiftUI
import FCHMobileCore
#if canImport(UIKit) && canImport(AVFoundation)
@preconcurrency import AVFoundation
import UIKit
#endif

/// Native camera QR scanner sheet for sitting right down from a host's laptop screen.
/// Automatically validates scanned invite links with haptic confirmation and offers
/// graceful camera-permission fallback and torch toggle.
struct QRScannerSheet: View {
    @Bindable var session: HouseSessionModel
    @Environment(\.dismiss) private var dismiss

    @State private var torchOn = false
    @State private var scanError: String?
    @State private var cameraAuthorized: Bool?
    @State private var cameraUnavailable = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                #if canImport(UIKit) && canImport(AVFoundation)
                if cameraAuthorized == true && !cameraUnavailable {
                    CameraQRPreviewView(
                        torchOn: torchOn,
                        onScannedCode: { code in
                            handleScanned(code)
                        },
                        onCameraUnavailable: {
                            cameraUnavailable = true
                        }
                    )
                    .ignoresSafeArea()
                }
                #endif

                // Subtle darkened vignette outside the reticle
                if cameraUnavailable {
                    cameraUnavailableFallback
                } else if cameraAuthorized != false {
                    viewfinderOverlay
                } else {
                    cameraPermissionFallback
                }
            }
            .navigationTitle("Scan invitation")
            #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Room.sheet, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Room.accent)
                }
                #if canImport(UIKit) && canImport(AVFoundation)
                if cameraAuthorized == true && !cameraUnavailable {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            HouseHaptics.light()
                            torchOn.toggle()
                        } label: {
                            Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                .foregroundStyle(torchOn ? Room.accent : Room.muted)
                        }
                        .accessibilityLabel(torchOn ? "Turn flashlight off" : "Turn flashlight on")
                    }
                }
                #endif
            }
            .task {
                await checkCameraAuthorization()
            }
        }
        .roomAppearance()
    }

    private var viewfinderOverlay: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(HousePalette.textPrimary.opacity(0.35), lineWidth: 1)
                    .frame(width: 248, height: 248)

                // Four corner brackets
                ScannerReticleCorners()
                    .stroke(HousePalette.textPrimary, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 248, height: 248)
            }

            VStack(spacing: 10) {
                Text("Point at the QR code on your host’s screen")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HousePalette.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(HousePalette.well.opacity(0.86), in: Capsule())
                    .overlay(Capsule().strokeBorder(HousePalette.hairline, lineWidth: 1))

                if let scanError {
                    Text(scanError)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HousePalette.alertCoral)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(HousePalette.well.opacity(0.92), in: Capsule())
                }
            }
            .padding(.horizontal, 24)

            Spacer()

            Button {
                dismiss()
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "link")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(HousePalette.textPrimary)
                    Text("Use an invite link")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(HousePalette.textPrimary)
                }
                .frame(minWidth: 230, minHeight: 50)
                .padding(.horizontal, 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(FeltRaisedButtonStyle())
            .padding(.bottom, 30)
        }
    }

    private var cameraPermissionFallback: some View {
        ZStack {
            Room.sheet.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(Room.ink)

                Text("Allow camera access")
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .foregroundStyle(Room.ink)

                Text("Allow camera access in Settings to scan your host’s table code, or paste the link directly.")
                    .font(.subheadline)
                    .foregroundStyle(Room.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)

                VStack(spacing: 10) {
                    #if canImport(UIKit)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .buttonStyle(RoomButton(expanded: true))
                    #endif

                    Button {
                        dismiss()
                    } label: {
                        Text("Use an invite link")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Room.accent)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(RoomRowPressStyle())
                }
                .frame(maxWidth: 280)
                .padding(.top, 6)
            }
            .padding(24)
        }
    }

    private var cameraUnavailableFallback: some View {
        ZStack {
            Room.sheet.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "camera.slash")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(Room.ink)

                Text("No camera available")
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .foregroundStyle(Room.ink)

                Text("This device doesn’t have a camera available for scanning. Paste your host’s invitation link instead.")
                    .font(.subheadline)
                    .foregroundStyle(Room.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)

                Button {
                    dismiss()
                } label: {
                    Text("Use an invite link")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RoomButton(expanded: true))
                .frame(maxWidth: 280)
                .padding(.top, 6)
            }
            .padding(24)
        }
    }

    private func handleScanned(_ payload: String) {
        do {
            let parsed = try InviteLinkParser.parse(payload)
            HouseHaptics.success()
            session.beginJoinFlow(from: parsed)
            dismiss()
        } catch {
            HouseHaptics.warning()
            scanError = "That QR code isn’t a Family Card House invite."
        }
    }

    private func checkCameraAuthorization() async {
        #if canImport(UIKit) && canImport(AVFoundation)
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraAuthorized = true
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            cameraAuthorized = granted
        default:
            cameraAuthorized = false
        }
        #else
        cameraAuthorized = true
        #endif
    }
}

private struct ScannerReticleCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let len: CGFloat = 34
        let r: CGFloat = 24
        var p = Path()

        // Top-left
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + len))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + len, y: rect.minY))

        // Top-right
        p.move(to: CGPoint(x: rect.maxX - len, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + len))

        // Bottom-right
        p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - len))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - len, y: rect.maxY))

        // Bottom-left
        p.move(to: CGPoint(x: rect.minX + len, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - len))

        return p
    }
}

#if canImport(UIKit) && canImport(AVFoundation)
private struct CameraQRPreviewView: UIViewControllerRepresentable {
    var torchOn: Bool
    var onScannedCode: (String) -> Void
    var onCameraUnavailable: () -> Void

    func makeUIViewController(context: Context) -> ScannerVC {
        let vc = ScannerVC()
        vc.onScannedCode = onScannedCode
        vc.onCameraUnavailable = onCameraUnavailable
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerVC, context: Context) {
        uiViewController.setTorch(torchOn)
    }

    final class ScannerVC: UIViewController, @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
        var onScannedCode: ((String) -> Void)?
        var onCameraUnavailable: (() -> Void)?
        private let captureSession = AVCaptureSession()
        private let cameraQueue = DispatchQueue(label: "com.familycardhouse.scanner", qos: .userInitiated)
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
        private var rotationObservation: NSKeyValueObservation?
        private var lastHandledAt: Date = .distantPast

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black

            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  captureSession.canAddInput(input) else {
                DispatchQueue.main.async { [weak self] in
                    self?.onCameraUnavailable?()
                }
                return
            }
            captureSession.addInput(input)

            let output = AVCaptureMetadataOutput()
            if captureSession.canAddOutput(output) {
                captureSession.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)
                output.metadataObjectTypes = [.qr]
            }

            let layer = AVCaptureVideoPreviewLayer(session: captureSession)
            layer.videoGravity = .resizeAspectFill
            layer.frame = view.bounds
            view.layer.addSublayer(layer)
            previewLayer = layer

            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
            rotationCoordinator = coordinator
            applyRotationAngle(coordinator.videoRotationAngleForHorizonLevelPreview)
            rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, change in
                guard let angle = change.newValue else { return }
                DispatchQueue.main.async {
                    self?.applyRotationAngle(angle)
                }
            }
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard previewLayer != nil else { return }
            if let angle = rotationCoordinator?.videoRotationAngleForHorizonLevelPreview {
                applyRotationAngle(angle)
            }
            cameraQueue.async { [captureSession] in
                if !captureSession.isRunning { captureSession.startRunning() }
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            previewLayer?.frame = view.bounds
            if let angle = rotationCoordinator?.videoRotationAngleForHorizonLevelPreview {
                applyRotationAngle(angle)
            }
        }

        override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            coordinator.animate(alongsideTransition: { [weak self] _ in
                guard let self else { return }
                self.previewLayer?.frame = self.view.bounds
                if let angle = self.rotationCoordinator?.videoRotationAngleForHorizonLevelPreview {
                    self.applyRotationAngle(angle)
                }
            })
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            setTorch(false)
            cameraQueue.async { [captureSession] in
                if captureSession.isRunning { captureSession.stopRunning() }
            }
        }

        private func applyRotationAngle(_ angle: CGFloat) {
            guard let connection = previewLayer?.connection,
                  connection.isVideoRotationAngleSupported(angle) else {
                return
            }
            connection.videoRotationAngle = angle
        }

        func setTorch(_ on: Bool) {
            guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
            try? device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard Date().timeIntervalSince(lastHandledAt) > 1.2,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = obj.stringValue else {
                return
            }
            lastHandledAt = Date()
            onScannedCode?(value)
        }
    }
}
#endif
