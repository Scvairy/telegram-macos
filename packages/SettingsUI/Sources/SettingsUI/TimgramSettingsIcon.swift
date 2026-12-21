import AppKit
import LoomCore

enum TimgramSettingsIcon {
    private static let side: CGFloat = 24
    private static let bleed: CGFloat = 3
    private static var icons: [CGFloat: LoomPixelImage] = [:]

    static func image(scale: CGFloat) -> LoomPixelImage? {
        let factor = max(1, scale)
        if let icon = icons[factor] { return icon }
        let pixels = Int(side * factor)
        var rect = CGRect(x: 0, y: 0, width: pixels, height: pixels).insetBy(dx: -bleed * factor, dy: -bleed * factor)
        guard let source = Bundle.main.image(forResource: "TimgramIcon")?.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: pixels, height: pixels).insetBy(dx: -bleed * factor, dy: -bleed * factor))
        let icon = context.makeImage()
        icons[factor] = icon
        return icon
    }
}
