import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import Vision

final class EmbeddingService {
    enum EmbeddingError: Error {
        case invalidCropRegion
        case featurePrintFailed
        case unsupportedElementType
    }

    private let marginFactor: CGFloat = 0.2

    func embedding(for pixelBuffer: CVPixelBuffer,
                   faceBoundingBox: CGRect,
                   orientation: CGImagePropertyOrientation) throws -> [Float] {
        let cropped = try cropFace(
            pixelBuffer: pixelBuffer,
            faceBoundingBox: faceBoundingBox,
            orientation: orientation
        )
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(ciImage: cropped, options: [:])
        try handler.perform([request])
        guard let observation = request.results?.first as? VNFeaturePrintObservation else {
            throw EmbeddingError.featurePrintFailed
        }
        return try Self.floats(from: observation)
    }

    private func cropFace(pixelBuffer: CVPixelBuffer,
                          faceBoundingBox: CGRect,
                          orientation: CGImagePropertyOrientation) throws -> CIImage {
        let raw = CIImage(cvPixelBuffer: pixelBuffer)
        let oriented = raw.oriented(orientation)
        let extent = oriented.extent

        var x = faceBoundingBox.origin.x * extent.width
        var y = faceBoundingBox.origin.y * extent.height
        var w = faceBoundingBox.width * extent.width
        var h = faceBoundingBox.height * extent.height

        let mx = w * marginFactor
        let my = h * marginFactor
        x -= mx; y -= my; w += mx * 2; h += my * 2

        x = max(0, x)
        y = max(0, y)
        w = min(w, extent.width - x)
        h = min(h, extent.height - y)
        guard w > 1, h > 1 else { throw EmbeddingError.invalidCropRegion }

        let crop = CGRect(x: x + extent.origin.x,
                          y: y + extent.origin.y,
                          width: w, height: h)
        return oriented.cropped(to: crop)
    }

    static func floats(from observation: VNFeaturePrintObservation) throws -> [Float] {
        let data = observation.data
        switch observation.elementType {
        case .float:
            return data.withUnsafeBytes { raw -> [Float] in
                let buf = raw.bindMemory(to: Float.self)
                return Array(buf)
            }
        case .double:
            return data.withUnsafeBytes { raw -> [Float] in
                let buf = raw.bindMemory(to: Double.self)
                return buf.map { Float($0) }
            }
        default:
            throw EmbeddingError.unsupportedElementType
        }
    }
}
