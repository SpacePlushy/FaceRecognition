import CoreGraphics
import Foundation

struct DetectedFace: Identifiable, Equatable {
    let id: UUID
    let boundingBox: CGRect
    var name: String?
    var distance: Float?
    let confidence: Float
}
