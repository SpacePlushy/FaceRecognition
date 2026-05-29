import AVFoundation
import Combine
import CoreMedia
import Foundation
import ImageIO

final class CameraSession: NSObject, ObservableObject {
    enum AuthState: Equatable {
        case undetermined
        case authorized
        case denied
    }

    @Published private(set) var authState: AuthState = .undetermined
    @Published private(set) var availableDevices: [AVCaptureDevice] = []
    @Published private(set) var currentDevice: AVCaptureDevice?
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var lastError: String?

    let primaryPreviewLayer: AVCaptureVideoPreviewLayer

    private let session = AVCaptureSession()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let videoQueue = DispatchQueue(label: "io.palmisano.FaceRecognition.video",
                                           qos: .userInitiated)

    private var frameHandlerStorage: ((CVPixelBuffer, CGImagePropertyOrientation) -> Void)?
    private let handlerLock = NSLock()

    var frameHandler: ((CVPixelBuffer, CGImagePropertyOrientation) -> Void)? {
        get { handlerLock.withLock { frameHandlerStorage } }
        set { handlerLock.withLock { frameHandlerStorage = newValue } }
    }

    override init() {
        primaryPreviewLayer = AVCaptureVideoPreviewLayer()
        super.init()
        primaryPreviewLayer.session = session
        primaryPreviewLayer.videoGravity = .resizeAspect
    }

    func makeAdditionalPreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer()
        layer.session = session
        layer.videoGravity = .resizeAspect
        return layer
    }

    func start() async {
        await ensureAuthorized()
        guard authState == .authorized else { return }
        refreshDevices()
        if currentDevice == nil, let first = preferredDefault(from: availableDevices) {
            do { try configureSession(for: first) }
            catch { await setError("Could not configure camera: \(error.localizedDescription)") }
        }
        videoQueue.async { [weak self] in
            guard let self else { return }
            if !self.session.isRunning { self.session.startRunning() }
            Task { @MainActor in self.isRunning = self.session.isRunning }
        }
    }

    func stop() {
        videoQueue.async { [weak self] in
            self?.session.stopRunning()
            Task { @MainActor in self?.isRunning = false }
        }
    }

    func switchDevice(to device: AVCaptureDevice) {
        videoQueue.async { [weak self] in
            guard let self else { return }
            do {
                try self.configureSession(for: device)
            } catch {
                Task { @MainActor in
                    self.lastError = "Failed to switch camera: \(error.localizedDescription)"
                }
            }
        }
    }

    private func ensureAuthorized() async {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            await MainActor.run { authState = .authorized }
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            await MainActor.run { authState = granted ? .authorized : .denied }
        case .denied, .restricted:
            await MainActor.run { authState = .denied }
        @unknown default:
            await MainActor.run { authState = .denied }
        }
    }

    private func refreshDevices() {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera],
            mediaType: .video,
            position: .unspecified
        )
        availableDevices = discovery.devices
    }

    private func preferredDefault(from devices: [AVCaptureDevice]) -> AVCaptureDevice? {
        if let builtIn = devices.first(where: { $0.deviceType == .builtInWideAngleCamera }) {
            return builtIn
        }
        return devices.first
    }

    private func configureSession(for device: AVCaptureDevice) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        for input in session.inputs { session.removeInput(input) }

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            throw NSError(domain: "CameraSession", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot add input for \(device.localizedName)"])
        }
        session.addInput(input)

        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }

        if !session.outputs.contains(videoOutput) {
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
            if session.canAddOutput(videoOutput) {
                session.addOutput(videoOutput)
            }
        }

        Task { @MainActor in self.currentDevice = device }
    }

    private func setError(_ message: String) async {
        await MainActor.run { self.lastError = message }
    }
}

extension CameraSession: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let orientation = Self.orientation(for: connection)
        let handler = handlerLock.withLock { frameHandlerStorage }
        handler?(pixelBuffer, orientation)
    }

    private static func orientation(for connection: AVCaptureConnection) -> CGImagePropertyOrientation {
        let angle = connection.videoRotationAngle
        switch Int(angle.rounded()) {
        case 90: return .right
        case 180: return .down
        case 270: return .left
        default: return .up
        }
    }
}

private extension NSLock {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
