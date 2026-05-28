import AVFoundation
import AppKit
import QuartzCore

final class FaceOverlayLayer: CALayer {
    var faces: [DetectedFace] = [] {
        didSet { redraw() }
    }

    /// The preview layer whose coordinate space we map into.
    /// Held weakly to avoid retain cycles; required for accurate aspect-aware conversion.
    weak var previewLayer: AVCaptureVideoPreviewLayer?

    override init() {
        super.init()
        contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        masksToBounds = true
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    private func redraw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sublayers?.forEach { $0.removeFromSuperlayer() }

        for face in faces {
            let rect = pixelRect(forVisionRect: face.boundingBox)
            guard !rect.isNull, rect.width > 1, rect.height > 1 else { continue }

            let box = CAShapeLayer()
            box.path = CGPath(rect: rect, transform: nil)
            box.strokeColor = strokeColor(for: face).cgColor
            box.fillColor = NSColor.clear.cgColor
            box.lineWidth = 2
            addSublayer(box)

            if let label = labelText(for: face) {
                let text = CATextLayer()
                text.string = label
                text.font = NSFont.systemFont(ofSize: 13, weight: .medium)
                text.fontSize = 13
                text.foregroundColor = NSColor.white.cgColor
                text.backgroundColor = strokeColor(for: face).withAlphaComponent(0.85).cgColor
                text.alignmentMode = .center
                text.contentsScale = contentsScale
                text.cornerRadius = 3
                text.masksToBounds = true
                let pad: CGFloat = 6
                let height: CGFloat = 20
                text.frame = CGRect(
                    x: rect.minX,
                    y: max(0, rect.minY - height - 2),
                    width: max(rect.width, label.estimatedWidth(fontSize: 13) + pad * 2),
                    height: height
                )
                addSublayer(text)
            }
        }
        CATransaction.commit()
    }

    private func pixelRect(forVisionRect visionRect: CGRect) -> CGRect {
        if let pl = previewLayer {
            return pl.layerRectConverted(fromMetadataOutputRect: visionRect)
        }
        let w = bounds.width
        let h = bounds.height
        let flippedY = 1.0 - (visionRect.origin.y + visionRect.height)
        return CGRect(
            x: visionRect.origin.x * w,
            y: flippedY * h,
            width: visionRect.width * w,
            height: visionRect.height * h
        )
    }

    private func strokeColor(for face: DetectedFace) -> NSColor {
        guard let name = face.name else { return .systemGreen }
        return name == "Unknown" ? .systemOrange : .systemGreen
    }

    private func labelText(for face: DetectedFace) -> String? {
        guard let name = face.name else { return nil }
        if let d = face.distance {
            return String(format: "%@  d=%.2f", name, d)
        }
        return name
    }
}

private extension String {
    func estimatedWidth(fontSize: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let size = (self as NSString).size(withAttributes: [.font: font])
        return size.width
    }
}
