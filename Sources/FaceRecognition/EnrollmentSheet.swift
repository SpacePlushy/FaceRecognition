import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Vision

@MainActor
final class EnrollmentController: ObservableObject {
    enum Phase: Equatable {
        case capturing
        case naming
        case saving
        case finished
        case error(String)
    }

    @Published private(set) var phase: Phase = .capturing
    @Published private(set) var capturedCount: Int = 0
    @Published var name: String = ""

    let targetCaptures: Int = 5
    private let minSpacing: TimeInterval = 0.55

    private var lastCaptureTime: CFAbsoluteTime = 0
    private var embeddings: [[Float]] = []

    private let cameraSession: CameraSession
    private let visionPipeline: VisionPipeline
    private let faceStore: FaceStore?

    init(cameraSession: CameraSession, visionPipeline: VisionPipeline, faceStore: FaceStore?) {
        self.cameraSession = cameraSession
        self.visionPipeline = visionPipeline
        self.faceStore = faceStore
    }

    func start() {
        embeddings = []
        capturedCount = 0
        lastCaptureTime = 0
        phase = .capturing
        visionPipeline.frameObserver = { [weak self] buffer, orientation, observations in
            self?.handleFrame(buffer: buffer, orientation: orientation, observations: observations)
        }
    }

    func cancel() {
        visionPipeline.frameObserver = nil
        embeddings = []
        capturedCount = 0
        phase = .finished
    }

    func save() {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        phase = .saving
        let snapshot = embeddings
        let nameToSave = name
        let store = faceStore
        Task.detached {
            do {
                try store?.enroll(name: nameToSave, embeddings: snapshot)
                await MainActor.run { self.phase = .finished }
            } catch {
                await MainActor.run {
                    self.phase = .error("Could not save: \(error.localizedDescription)")
                }
            }
        }
    }

    private func handleFrame(buffer: CVPixelBuffer,
                              orientation: CGImagePropertyOrientation,
                              observations: [VNFaceObservation]) {
        guard phase == .capturing else { return }
        guard observations.count == 1, let obs = observations.first else { return }

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastCaptureTime >= minSpacing else { return }

        let embedding: [Float]
        do {
            embedding = try visionPipeline.embeddingService.embedding(
                for: buffer,
                faceBoundingBox: obs.boundingBox,
                orientation: orientation
            )
        } catch {
            return
        }

        lastCaptureTime = now
        embeddings.append(embedding)
        let snapshotCount = embeddings.count

        Task { @MainActor in
            self.capturedCount = snapshotCount
            if snapshotCount >= self.targetCaptures {
                self.visionPipeline.frameObserver = nil
                self.phase = .naming
            }
        }
    }
}

struct EnrollmentSheet: View {
    @ObservedObject var controller: EnrollmentController
    let previewLayer: AVCaptureVideoPreviewLayer
    let overlayLayer: FaceOverlayLayer
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            header
            CameraPreviewView(previewLayer: previewLayer, overlayLayer: overlayLayer)
                .frame(minWidth: 480, minHeight: 320)
                .aspectRatio(16.0/9.0, contentMode: .fit)
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8).stroke(.separator, lineWidth: 1)
                )

            switch controller.phase {
            case .capturing:
                capturingView
            case .naming:
                namingView
            case .saving:
                ProgressView("Saving…").controlSize(.regular)
            case .finished:
                Text("Done").onAppear { onDismiss() }
            case .error(let msg):
                VStack(spacing: 12) {
                    Text(msg).foregroundColor(.red).multilineTextAlignment(.center)
                    Button("Close") { onDismiss() }
                }
            }
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 480)
        .onAppear { controller.start() }
        .onDisappear { controller.cancel() }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("Enroll a new face")
                .font(.title2).fontWeight(.semibold)
            Text("Look at the camera. We'll capture \(controller.targetCaptures) samples over a few seconds — turn your head slightly between each capture for better matches.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var capturingView: some View {
        VStack(spacing: 10) {
            ProgressView(value: Double(controller.capturedCount),
                         total: Double(controller.targetCaptures))
                .progressViewStyle(.linear)
            Text("\(controller.capturedCount) / \(controller.targetCaptures) captured")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Cancel", role: .cancel) {
                    controller.cancel()
                    onDismiss()
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
            }
        }
    }

    private var namingView: some View {
        VStack(spacing: 12) {
            TextField("Name", text: $controller.name)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
            HStack {
                Button("Cancel", role: .cancel) {
                    controller.cancel()
                    onDismiss()
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") {
                    controller.save()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(controller.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
