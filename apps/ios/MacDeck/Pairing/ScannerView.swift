import AVFoundation
import SwiftUI

/// Finds the code on the Mac's screen with the camera.
struct ScannerView: View {
    let onFound: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    /// Nil until the person has answered the camera question.
    @State private var isAllowed: Bool?

    var body: some View {
        ZStack {
            Color.black
            if isAllowed == false {
                ContentUnavailableView {
                    Label("Camera is off for MacDeck", systemImage: "camera")
                } description: {
                    Text("Turn it on in Settings, or go back and enter the address.")
                } actions: {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.glass)
                }
            } else if isAllowed == true {
                CameraPreview(onFound: onFound)
                RoundedRectangle(cornerRadius: 36)
                    .strokeBorder(.white.opacity(0.85), lineWidth: 3)
                    .frame(width: 236, height: 236)
                    .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .padding()
        }
        .task { isAllowed = await AVCaptureDevice.requestAccess(for: .video) }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let onFound: (String) -> Void

    func makeUIView(context: Context) -> CameraView { CameraView(onFound: onFound) }
    func updateUIView(_ view: CameraView, context: Context) {}
    static func dismantleUIView(_ view: CameraView, coordinator: ()) { view.stop() }
}

private final class CameraView: UIView, AVCaptureMetadataOutputObjectsDelegate {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "macdeck.camera")
    private var onFound: ((String) -> Void)?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationWatch: NSKeyValueObservation?

    init(onFound: @escaping (String) -> Void) {
        self.onFound = onFound
        super.init(frame: .zero)
        let preview = layer as! AVCaptureVideoPreviewLayer
        preview.session = session
        preview.videoGravity = .resizeAspectFill
        guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera) else { return }
        let output = AVCaptureMetadataOutput()
        guard session.canAddInput(input), session.canAddOutput(output) else { return }
        session.addInput(input)
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        // Asking for a type the camera can't read crashes.
        guard output.availableMetadataObjectTypes.contains(.qr) else { return }
        output.metadataObjectTypes = [.qr]
        // Otherwise an iPad gives the camera no picture while MacDeck shares the screen.
        if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }
        let rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: preview)
        self.rotation = rotation
        rotationWatch = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak preview] rotation, _ in
            let angle = rotation.videoRotationAngleForHorizonLevelPreview
            DispatchQueue.main.async {
                guard let connection = preview?.connection, connection.isVideoRotationAngleSupported(angle) else { return }
                connection.videoRotationAngle = angle
            }
        }
        let session = session
        queue.async { session.startRunning() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used with storyboards") }

    func stop() {
        let session = session
        queue.async { session.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let onFound, let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
        self.onFound = nil
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onFound(text)
    }
}
