import AVFoundation
import AppKit
import SwiftUI

struct CameraPreviewView: NSViewRepresentable {
    let previewLayer: AVCaptureVideoPreviewLayer
    let overlayLayer: FaceOverlayLayer?

    func makeNSView(context: Context) -> PreviewHostView {
        let view = PreviewHostView()
        view.install(preview: previewLayer, overlay: overlayLayer)
        return view
    }

    func updateNSView(_ nsView: PreviewHostView, context: Context) {
        nsView.install(preview: previewLayer, overlay: overlayLayer)
    }
}

final class PreviewHostView: NSView {
    private var installedPreview: AVCaptureVideoPreviewLayer?
    private var installedOverlay: FaceOverlayLayer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
    }

    func install(preview: AVCaptureVideoPreviewLayer, overlay: FaceOverlayLayer?) {
        guard let host = layer else { return }
        if installedPreview !== preview {
            installedPreview?.removeFromSuperlayer()
            installedPreview = preview
            host.addSublayer(preview)
        }
        if installedOverlay !== overlay {
            installedOverlay?.removeFromSuperlayer()
            installedOverlay = overlay
            if let overlay {
                overlay.previewLayer = preview
                host.addSublayer(overlay)
            }
        }
        layoutLayers()
    }

    override func layout() {
        super.layout()
        layoutLayers()
    }

    private func layoutLayers() {
        guard let host = layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        installedPreview?.frame = host.bounds
        installedOverlay?.frame = host.bounds
        CATransaction.commit()
    }
}
