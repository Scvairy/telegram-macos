import Cocoa

public extension DictatorArtwork {
    static func settingsIcon(scale: CGFloat) -> CGImage? {
        icon(size: 24).flatMap { settingsIcon($0, scale: scale) }
    }

    internal static func settingsIcon(_ source: CGImage, scale: CGFloat) -> CGImage? {
        let factor = max(1, scale)
        let side = Int(24 * factor)
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let border = -3 * factor
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: border, dy: border))
        return context.makeImage()
    }
}
