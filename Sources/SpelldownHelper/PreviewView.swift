import AppKit
import SwiftUI

/// Draws the very image that is read, aspect-fit, with the box outlines on top.
/// Updated directly (not through SwiftUI state) so camera frames do not re-render the window.
final class PreviewNSView: NSView {
    private let imageLayer = CALayer()
    private let outlineLayer = CAShapeLayer()
    private var imageSize = CGSize.zero
    private var outlines: [[CGPoint]] = []

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        imageLayer.contentsGravity = .resize
        outlineLayer.fillColor = nil
        outlineLayer.strokeColor = NSColor.systemTeal.cgColor
        outlineLayer.lineWidth = 3
        outlineLayer.lineJoin = .round
        layer?.addSublayer(imageLayer)
        layer?.addSublayer(outlineLayer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ image: CGImage) {
        let size = CGSize(width: image.width, height: image.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = image
        if size != imageSize {
            imageSize = size
            place()
        }
        CATransaction.commit()
    }

    /// Back to plain black, with no picture and no outlines.
    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = nil
        imageSize = .zero
        outlines = []
        outlineLayer.path = nil
        CATransaction.commit()
    }

    func show(outlines: [[CGPoint]]) {
        self.outlines = outlines
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place()
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place()
        CATransaction.commit()
    }

    private func place() {
        guard imageSize.width > 0, imageSize.height > 0 else { return }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let frame = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                           width: size.width, height: size.height)
        imageLayer.frame = frame
        outlineLayer.frame = bounds

        let path = CGMutablePath()
        for corners in outlines where corners.count > 2 {
            // Outlines have a top-left origin; this view's origin is bottom-left.
            path.addLines(between: corners.map {
                CGPoint(x: frame.minX + $0.x * frame.width, y: frame.maxY - $0.y * frame.height)
            })
            path.closeSubpath()
        }
        outlineLayer.path = path
    }
}

struct PreviewView: NSViewRepresentable {
    let view: PreviewNSView
    func makeNSView(context: Context) -> PreviewNSView { view }
    func updateNSView(_ nsView: PreviewNSView, context: Context) {}
}
