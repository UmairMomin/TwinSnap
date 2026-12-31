import AppKit

/// The "Snapping twins" logo on a 100-point grid, y pointing down. `AppIcon.icns` is drawn from the same shapes.
enum Logo {
    /// One twin with its eyes as holes, for even-odd filling.
    static func twin(mirrored: Bool) -> CGPath {
        let path = CGMutablePath()
        path.addPath(body(mirrored: mirrored))
        for eye in eyes(mirrored: mirrored) {
            path.addEllipse(in: CGRect(x: eye.x - 3.4, y: eye.y - 3.4, width: 6.8, height: 6.8))
        }
        return path
    }

    static func body(mirrored: Bool) -> CGPath {
        var tilt = tilt(mirrored: mirrored)
        return CGPath(roundedRect: CGRect(x: 17, y: 38, width: 24, height: 46), cornerWidth: 12, cornerHeight: 12,
                      transform: &tilt)
    }

    /// Eye centres, apart from the body so they can move.
    static func eyes(mirrored: Bool) -> [CGPoint] {
        [27.5, 36.0].map { CGPoint(x: $0, y: 50).applying(tilt(mirrored: mirrored)) }
    }

    private static func tilt(mirrored: Bool) -> CGAffineTransform {
        let tilt = CGAffineTransform(translationX: 29, y: 84).rotated(by: .pi / 15).translatedBy(x: -29, y: -84)
        return mirrored ? tilt.concatenating(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 100, ty: 0)) : tilt
    }

    static let snapLines: CGPath = {
        let path = CGMutablePath()
        for (from, to) in [((50, 13), (50, 23)), ((34, 17), (38.5, 26)), ((66, 17), (61.5, 26))] as [((Double, Double), (Double, Double))] {
            path.move(to: CGPoint(x: from.0, y: from.1))
            path.addLine(to: CGPoint(x: to.0, y: to.1))
        }
        return path
    }()

    static func draw(in context: CGContext, left: CGColor, right: CGColor, lineWidth: CGFloat) {
        for (color, mirrored) in [(left, false), (right, true)] {
            context.addPath(twin(mirrored: mirrored))
            context.setFillColor(color)
            context.fillPath(using: .evenOdd)
        }
        context.addPath(snapLines)
        context.setStrokeColor(right)
        context.setLineCap(.round)
        context.setLineWidth(lineWidth)
        context.strokePath()
    }

    /// A template image, so macOS colours it for light and dark menu bars. Its snap lines are thicker to stay visible.
    static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: rect.width / 78, y: rect.height / 78)
            context.translateBy(x: -11, y: -7.5)
            draw(in: context, left: .black, right: .black, lineWidth: 8)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "TwinSnap"
        return image
    }()
}
