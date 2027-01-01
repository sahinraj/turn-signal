import SwiftUI
import TurnSignalCore

extension Color {
    /// The three colors that carry meaning. Everything else is the system's own.
    static let needsYou = Color(light: 0xA35400, dark: 0xFFB340)
    static let finished = Color(light: 0x0B6F6A, dark: 0x62D3CA)
    static let failed = Color(light: 0xB62F27, dark: 0xFF8B81)
    static let lamp = Color(light: 0xFF9F0A, dark: 0xFF9F0A)

    init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                blue: Double(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension View {
    /// A floating sheet of glass. Liquid Glass where macOS has it, and the older blurred material before that.
    func glassCard(radius: CGFloat = 22, tint: Color? = nil, isInteractive: Bool = false) -> some View {
        modifier(GlassCard(radius: radius, tint: tint, isInteractive: isInteractive))
    }
}

private struct GlassCard: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var radius: CGFloat
    var tint: Color?
    var isInteractive: Bool

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                content.glassEffect(.regular.tint(tint?.opacity(0.22)).interactive(isInteractive), in: shape)
            } else {
                older(content)
            }
        #else
            older(content)
        #endif
    }

    private func older(_ content: Content) -> some View {
        content
            .background {
                if reduceTransparency {
                    shape.fill(Color(nsColor: .windowBackgroundColor))
                } else {
                    BlurBehindWindow(radius: radius)
                }
            }
            .background((tint ?? .clear).opacity(0.18), in: shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(0.1)) }
    }
}

/// Groups glass so neighbouring sheets are drawn together, as macOS 26 wants.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                GlassEffectContainer(spacing: spacing) { content }
            } else {
                content
            }
        #else
            content
        #endif
    }
}

/// SwiftUI's own materials blend with what's in the window. The panel has nothing in it but the cards, so this blends
/// with what's behind it.
private struct BlurBehindWindow: NSViewRepresentable {
    var radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        let side = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
