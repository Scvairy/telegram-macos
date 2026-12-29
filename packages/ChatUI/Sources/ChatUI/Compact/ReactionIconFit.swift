import CoreGraphics
import Foundation
import LoomCore
import LoomUI
import SwiftSignalKit

// Some reaction icons come with wide empty margins (the unicorn fills half of its picture) and would look smaller than the others.
enum ReactionIconFit {
    static let smallestShare: CGFloat = 0.7
    static let filledShare: CGFloat = 0.95
    static let largestScale: CGFloat = 2

    static func filling(_ signal: Signal<ImageDataTransformation, NoError>) -> Signal<ImageDataTransformation, NoError> {
        signal |> map(filling)
    }

    static func filling(_ icon: ImageDataTransformation) -> ImageDataTransformation {
        ImageDataTransformation(data: icon.data, prepare: icon.prepare, execute: { arguments, data in
            let picture = icon.execute(arguments, data)
            guard data.fullSizeComplete, let scale = picture?.makeImage().flatMap(scale) else { return picture }
            let enlarged = TransformImageArguments(corners: arguments.corners, imageSize: CGSize(width: arguments.imageSize.width * scale, height: arguments.imageSize.height * scale),
                                                   boundingSize: arguments.boundingSize, resizeMode: arguments.resizeMode, emptyColor: arguments.emptyColor,
                                                   scale: arguments.scale, someObject: arguments.someObject, mirror: arguments.mirror)
            return icon.execute(enlarged, data) ?? picture
        })
    }

    static func scale(_ image: LoomPixelImage) -> CGFloat? {
        guard let share = contentShare(image), share < smallestShare else { return nil }
        return min(largestScale, filledShare / share)
    }

    // The picture is enlarged around its middle, so the farthest visible pixel from the middle decides.
    static func contentShare(_ image: LoomPixelImage) -> CGFloat? {
        guard image.bitsPerPixel == 32, image.width > 0, image.height > 0, let data = image.dataProvider?.data as Data? else { return nil }
        let alpha = image.byteOrderInfo == .order32Little ? 3 : image.alphaInfo == .premultipliedFirst || image.alphaInfo == .first ? 0 : 3
        let width = image.width, height = image.height, rowBytes = image.bytesPerRow
        guard data.count >= rowBytes * (height - 1) + width * 4 else { return nil }
        var farthest: CGFloat = 0
        for y in 0 ..< height {
            for x in 0 ..< width where data[data.startIndex + y * rowBytes + x * 4 + alpha] > 24 {
                farthest = max(farthest, abs(CGFloat(x) + 0.5 - CGFloat(width) / 2) + 0.5, abs(CGFloat(y) + 0.5 - CGFloat(height) / 2) + 0.5)
            }
        }
        return farthest > 0 ? min(1, farthest * 2 / CGFloat(max(width, height))) : nil
    }
}
