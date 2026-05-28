import AVFoundation
import Combine
import CoreGraphics
import Foundation
import ImageIO
import Vision

final class VisionPipeline: ObservableObject {
    @Published private(set) var faces: [DetectedFace] = []
    @Published private(set) var processedFPS: Double = 0

    let faceStore: FaceStore?
    let embeddingService: EmbeddingService

    /// When true, each detected face is matched against `faceStore`.
    var matchingEnabled: Bool = false
    /// Maximum embedding distance for a match to be accepted as a known person.
    var matchThreshold: Float = 0.6

    /// Optional secondary observer for frames that have already been detected
    /// (used by the enrollment flow). Called on the vision queue, synchronously
    /// with the same `CVPixelBuffer` Vision processed.
    var frameObserver: ((CVPixelBuffer, CGImagePropertyOrientation, [VNFaceObservation]) -> Void)?

    private var frameTimestamps: [CFAbsoluteTime] = []
    private let fpsWindow = 30
    private let timestampQueue = DispatchQueue(label: "io.palmisano.FaceRecognition.fps")

    init(faceStore: FaceStore?, embeddingService: EmbeddingService) {
        self.faceStore = faceStore
        self.embeddingService = embeddingService
    }

    /// Called from the camera's video queue.
    func process(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation)
        do { try handler.perform([request]) }
        catch { return }

        let observations = request.results ?? []
        var detected: [DetectedFace] = []
        detected.reserveCapacity(observations.count)

        let doMatching = matchingEnabled && faceStore != nil
        for obs in observations {
            var face = DetectedFace(
                id: UUID(),
                boundingBox: obs.boundingBox,
                name: nil,
                distance: nil,
                confidence: obs.confidence
            )
            if doMatching {
                if let embedding = try? embeddingService.embedding(
                    for: pixelBuffer,
                    faceBoundingBox: obs.boundingBox,
                    orientation: orientation
                ) {
                    if let match = faceStore?.match(embedding: embedding, threshold: matchThreshold) {
                        face.name = match.name
                        face.distance = match.distance
                    } else {
                        face.name = "Unknown"
                    }
                }
            }
            detected.append(face)
        }

        frameObserver?(pixelBuffer, orientation, observations)

        let now = CFAbsoluteTimeGetCurrent()
        let fps = recordFrameAndComputeFPS(at: now)
        Task { @MainActor in
            self.faces = detected
            self.processedFPS = fps
        }
    }

    private func recordFrameAndComputeFPS(at t: CFAbsoluteTime) -> Double {
        timestampQueue.sync {
            frameTimestamps.append(t)
            if frameTimestamps.count > fpsWindow {
                frameTimestamps.removeFirst(frameTimestamps.count - fpsWindow)
            }
            guard let first = frameTimestamps.first, frameTimestamps.count >= 2 else { return 0 }
            let span = t - first
            return span > 0 ? Double(frameTimestamps.count - 1) / span : 0
        }
    }
}
