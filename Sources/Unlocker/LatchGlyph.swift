import AppKit

enum LatchGlyph: Hashable {
    case watching, paused, needsAttention

    var image: NSImage {
        switch self {
        case .watching: Self.draw(boltThrown: true)
        case .paused: Self.draw(boltThrown: false)
        case .needsAttention:
            NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Latch needs attention") ?? Self.draw(boltThrown: true)
        }
    }

    private static func draw(boltThrown: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            NSColor.black.set()
            if boltThrown {
                let housing = NSBezierPath(roundedRect: NSRect(x: 1, y: 4, width: 10, height: 10), xRadius: 1.8, yRadius: 1.8)
                housing.appendRoundedRect(NSRect(x: 2.7, y: 8.1, width: 4, height: 1.8), xRadius: 0.9, yRadius: 0.9)
                housing.windingRule = .evenOdd
                housing.fill()
                NSRect(x: 10.5, y: 7.2, width: 4.9, height: 3.6).fill()
            } else {
                let housing = NSBezierPath(roundedRect: NSRect(x: 1.6, y: 4.6, width: 8.8, height: 8.8), xRadius: 1.6, yRadius: 1.6)
                housing.lineWidth = 1.2
                housing.stroke()
            }
            catchPlate.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Latch"
        return image
    }

    private static var catchPlate: NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 14, y: 4))
        path.appendArc(from: NSPoint(x: 19, y: 4), to: NSPoint(x: 19, y: 14), radius: 1.8)
        path.appendArc(from: NSPoint(x: 19, y: 14), to: NSPoint(x: 14, y: 14), radius: 1.8)
        for point in [(14, 14), (14, 11.8), (16.6, 11.8), (16.6, 6.2), (14, 6.2)] {
            path.line(to: NSPoint(x: point.0, y: point.1))
        }
        path.close()
        return path
    }
}
