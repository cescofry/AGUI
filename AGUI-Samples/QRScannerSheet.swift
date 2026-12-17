import SwiftUI
#if os(iOS)
import AVFoundation
import UIKit
#endif

/// Sheet that scans an `agui://open?url=...`, `agui://install?url=...`, or `https://...` QR code on iOS.
struct QRScannerSheet: View {
    let onScanned: (AGUIDeepLinkRequest) -> Void
    let onFallbackToURL: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            #if os(iOS)
            QRScannerCameraContainer(
                statusMessage: $statusMessage,
                onScanned: { request in
                    dismiss()
                    onScanned(request)
                },
                onFallbackToURL: {
                    dismiss()
                    onFallbackToURL()
                }
            )
            .navigationTitle("Scan App QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Enter URL") {
                        dismiss()
                        onFallbackToURL()
                    }
                }
            }
            #else
            VStack(spacing: 14) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("QR scanning is available on iOS.")
                    .font(.headline)
                Button("Enter URL Manually") {
                    dismiss()
                    onFallbackToURL()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .navigationTitle("Scan App QR Code")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            #endif
        }
    }
}

#if os(iOS)
private struct QRScannerCameraContainer: View {
    @Binding var statusMessage: String?
    let onScanned: (AGUIDeepLinkRequest) -> Void
    let onFallbackToURL: () -> Void

    @State private var authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var cameraUnavailable = AVCaptureDevice.default(for: .video) == nil

    var body: some View {
        ZStack {
            if cameraUnavailable {
                unavailableView(
                    title: "Camera Unavailable",
                    detail: "This device or simulator does not have an active camera. Enter an AGUI app URL manually instead."
                )
            } else {
                switch authorizationStatus {
                case .authorized:
                    ZStack(alignment: .bottom) {
                        QRScannerRepresentable(
                            onCodeDetected: { raw in
                                if let parsed = AGUIDeepLinkRequest.parseScannedString(raw) {
                                    onScanned(parsed)
                                } else {
                                    statusMessage = "QR code is not a valid AGUI or HTTPS URL."
                                }
                            },
                            onCameraUnavailable: {
                                cameraUnavailable = true
                            }
                        )
                        .ignoresSafeArea()

                        VStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.85), lineWidth: 2.5)
                                .frame(width: 240, height: 240)
                                .shadow(color: .black.opacity(0.35), radius: 8)
                                .padding(.bottom, 60)

                            Text(statusMessage ?? "Point at an AGUI QR code (agui:// or https://)")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(.black.opacity(0.75), in: Capsule())
                                .padding(.horizontal, 20)
                                .padding(.bottom, 28)
                        }
                    }

                case .notDetermined:
                    VStack(spacing: 14) {
                        ProgressView()
                        Text("Requesting camera access…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .task {
                        let granted = await AVCaptureDevice.requestAccess(for: .video)
                        authorizationStatus = granted ? .authorized : .denied
                    }

                case .denied, .restricted:
                    unavailableView(
                        title: "Camera Access Denied",
                        detail: "Enable Camera access in iOS Settings to scan AGUI QR codes, or enter the URL manually."
                    )

                @unknown default:
                    unavailableView(
                        title: "Camera Unavailable",
                        detail: "Unable to access the camera."
                    )
                }
            }
        }
    }

    private func unavailableView(title: String, detail: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Load from URL Instead") {
                onFallbackToURL()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
    }
}

private struct QRScannerRepresentable: UIViewControllerRepresentable {
    let onCodeDetected: (String) -> Void
    let onCameraUnavailable: () -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let controller = QRScannerViewController()
        controller.onCodeDetected = onCodeDetected
        controller.onCameraUnavailable = onCameraUnavailable
        return controller
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {
        uiViewController.onCodeDetected = onCodeDetected
        uiViewController.onCameraUnavailable = onCameraUnavailable
    }
}

private final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCodeDetected: ((String) -> Void)?
    var onCameraUnavailable: (() -> Void)?

    private let captureSession = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasDeliveredValidCode = false
    private let sessionQueue = DispatchQueue(label: "com.agui.qrscanner.session")

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureCaptureSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hasDeliveredValidCode = false
        sessionQueue.async { [captureSession] in
            if !captureSession.isRunning {
                captureSession.startRunning()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [captureSession] in
            if captureSession.isRunning {
                captureSession.stopRunning()
            }
        }
    }

    private func configureCaptureSession() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              captureSession.canAddInput(input) else {
            onCameraUnavailable?()
            return
        }
        captureSession.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard captureSession.canAddOutput(output) else {
            onCameraUnavailable?()
            return
        }
        captureSession.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let preview = AVCaptureVideoPreviewLayer(session: captureSession)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        self.previewLayer = preview
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let readable = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = readable.stringValue,
              !value.isEmpty else {
            return
        }
        Task { @MainActor [weak self] in
            self?.handleScannedCode(value)
        }
    }

    private func handleScannedCode(_ value: String) {
        guard !hasDeliveredValidCode else { return }
        if AGUIDeepLinkRequest.parseScannedString(value) != nil {
            hasDeliveredValidCode = true
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
            sessionQueue.async { [captureSession] in
                if captureSession.isRunning {
                    captureSession.stopRunning()
                }
            }
        }
        onCodeDetected?(value)
    }
}
#endif
