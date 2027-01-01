import AppKit

/// The app's mark: three chevrons that light up when someone needs you.
enum Mark {
    enum State: Equatable {
        case idle
        /// How many of the three are lit.
        case needsYou(lit: Int)
        case paused
        case problem
    }

    /// A template image, so macOS colors it for the menu bar it's in. Shape alone carries the meaning.
    static func image(_ state: State) -> NSImage {
        let image = NSImage(size: NSSize(width: 21, height: 16), flipped: false) { _ in
            NSColor.black.set()
            for index in 0..<3 {
                let isLit = if case .needsYou(let lit) = state { index < lit } else { false }
                chevron(x: 2.5 + Double(index) * 5.5, width: isLit ? 3 : 1.3).stroke()
            }
            switch state {
            case .paused:
                // Two bars, cut out of the chevrons so they read at this size.
                cut(NSRect(x: 11.5, y: 0, width: 9.5, height: 9))
                NSRect(x: 13.5, y: 1, width: 2, height: 6.5).fill()
                NSRect(x: 17, y: 1, width: 2, height: 6.5).fill()
            case .problem:
                cut(NSRect(x: 13, y: 0, width: 8, height: 7.5))
                NSBezierPath(ovalIn: NSRect(x: 14.5, y: 0.5, width: 5.5, height: 5.5)).fill()
            case .idle, .needsYou: break
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func chevron(x: Double, width: Double) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: 3))
        path.line(to: NSPoint(x: x + 4, y: 8))
        path.line(to: NSPoint(x: x, y: 13))
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    private static func cut(_ rect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(rect)
    }
}
