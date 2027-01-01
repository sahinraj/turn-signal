import AppKit
import SwiftUI
import Vision

/// A colorful stand-in for a desktop, so glass has something to show through.
@MainActor
final class Desktop: NSWindow {
    init() {
        let frame = NSScreen.screens.first?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        contentView = NSHostingView(rootView: Wallpaper())
        setFrame(frame, display: true)
    }

    private struct Wallpaper: View {
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            LinearGradient(
                colors: scheme == .dark
                    ? [Color(red: 0.06, green: 0.16, blue: 0.36), Color(red: 0.36, green: 0.16, blue: 0.26)]
                    : [Color(red: 0.56, green: 0.79, blue: 0.98), Color(red: 0.97, green: 0.78, blue: 0.71)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        }
    }
}

/// What the screen shows where a window is.
@MainActor
struct Photo {
    struct Failure: Error { var words: String }

    struct Line: CustomStringConvertible {
        var words: String
        /// From the top left of the picture.
        var frame: CGRect
        /// Lower than the real one for thin type, whose edges blend with what's behind.
        var contrast: Double
        var description: String {
            "\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height)) \(contrast.formatted(.number.precision(.fractionLength(1))))  \(words)"
        }
    }

    private let picture: NSBitmapImageRep
    private static let margin: CGFloat = 24

    var size: String { "\(picture.pixelsWide)x\(picture.pixelsHigh)" }

    init(of window: NSWindow, to file: URL) throws {
        guard let screen = NSScreen.screens.first else { throw Failure(words: "There is no screen") }
        let area = window.frame.insetBy(dx: -Self.margin, dy: -Self.margin).intersection(screen.frame).integral
        let camera = Process()
        camera.executableURL = URL(filePath: "/usr/sbin/screencapture")
        // It counts from the top of the screen, and AppKit from the bottom.
        let place = [area.minX, screen.frame.maxY - area.maxY, area.width, area.height].map { "\(Int($0))" }
        camera.arguments = ["-x", "-R" + place.joined(separator: ","), file.path]
        try camera.run()
        camera.waitUntilExit()
        guard camera.terminationStatus == 0, let data = try? Data(contentsOf: file), let picture = NSBitmapImageRep(data: data)
        else { throw Failure(words: "The screen couldn't be photographed. Is Screen Recording allowed?") }
        self.picture = picture
    }

    /// Red, green and blue at one spot, counted from the top left. Nil outside the picture.
    func color(x: Int, y: Int) -> [CGFloat]? {
        picture.colorAt(x: x, y: y).map { [$0.redComponent, $0.greenComponent, $0.blueComponent] }
    }

    /// Puts every picture in a folder on one big sheet, so a person can look at all of them in one file.
    static func sheet(of folder: URL, to file: URL) throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let pictures = files.compactMap { try? Data(contentsOf: $0) }.compactMap { NSBitmapImageRep(data: $0)?.cgImage }
        let rows = stride(from: 0, to: pictures.count, by: 4).map { Array(pictures[$0..<min($0 + 4, pictures.count)]) }
        let wide = rows.map { $0.reduce(0) { $0 + $1.width } }.max() ?? 0
        let heights = rows.map { $0.map(\.height).max() ?? 0 }
        guard
            let paper = CGContext(
                data: nil, width: wide, height: heights.reduce(0, +), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure(words: "There are no pictures for the sheet") }
        var top = paper.height
        for (row, height) in zip(rows, heights) {
            var left = 0
            for picture in row {
                paper.draw(picture, in: CGRect(x: left, y: top - picture.height, width: picture.width, height: picture.height))
                left += picture.width
            }
            top -= height
        }
        guard let image = paper.makeImage(), let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw Failure(words: "The sheet couldn't be drawn") }
        try data.write(to: file)
    }

    /// Looks only at the middle, so the backdrop doesn't make an empty window look full.
    var shareOfCommonestColor: Double {
        var counts: [Int: Int] = [:]
        var total = 0
        let (wide, high) = (picture.pixelsWide, picture.pixelsHigh)
        for y in stride(from: high / 8, to: high * 7 / 8, by: 3) {
            for x in stride(from: wide / 8, to: wide * 7 / 8, by: 3) {
                guard let color = picture.colorAt(x: x, y: y) else { continue }
                let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { Int($0 * 31) }
                counts[parts[0] << 10 | parts[1] << 5 | parts[2], default: 0] += 1
                total += 1
            }
        }
        return total == 0 ? 1 : Double(counts.values.max() ?? 0) / Double(total)
    }

    func text() throws -> [Line] {
        guard let image = enlarged() else { throw Failure(words: "The picture couldn't be read") }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US"]
        request.customWords = ["Codex", "Antigravity", "Copilot"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        let (wide, high) = (CGFloat(picture.pixelsWide), CGFloat(picture.pixelsHigh))
        return (request.results ?? []).compactMap { found in
            guard let words = found.topCandidates(1).first?.string else { return nil }
            let box = found.boundingBox
            let frame = CGRect(
                x: box.minX * wide, y: (1 - box.maxY) * high, width: box.width * wide, height: box.height * high)
            return Line(words: words, frame: frame, contrast: contrast(in: frame))
        }
    }

    /// Between what's most common in an area, which is its background, and what differs most from that.
    private func contrast(in area: CGRect) -> Double {
        var lights: [Double] = []
        for y in Int(area.minY)..<min(Int(area.maxY), picture.pixelsHigh) {
            for x in Int(area.minX)..<min(Int(area.maxX), picture.pixelsWide) {
                guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { part in
                    part <= 0.04045 ? Double(part) / 12.92 : pow((Double(part) + 0.055) / 1.055, 2.4)
                }
                lights.append(0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2])
            }
        }
        guard !lights.isEmpty else { return 1 }
        lights.sort()
        let back = Dictionary(grouping: lights) { Int($0 * 40) }.max { $0.value.count < $1.value.count }!.value
        let behind = back[back.count / 2]
        func ratio(_ light: Double) -> Double { (max(light, behind) + 0.05) / (min(light, behind) + 0.05) }
        return max(ratio(lights[lights.count / 100]), ratio(lights[lights.count - 1 - lights.count / 100]))
    }

    /// Small type reads better at twice the size.
    private func enlarged() -> CGImage? {
        guard let image = picture.cgImage else { return nil }
        let (wide, high) = (image.width * 2, image.height * 2)
        guard
            let canvas = CGContext(
                data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return image }
        canvas.interpolationQuality = .high
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
        return canvas.makeImage()
    }

    /// Reading a picture gets spaces and punctuation wrong now and then, and letters hardly ever.
    static func letters(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
}
