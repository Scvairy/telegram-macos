import AppKit
import ImageIO
import os
import Postbox
import SwiftSignalKit
import TelegramCore
import PlatformServices
import LoomUI
import FoundationUtils
import TelegramUtils

public enum TimgramNotificationBodies {
    private static let lock = NSLock()
    private static var bodies: [String: NSAttributedString] = [:]
    private static var order: [String] = []
    private static let capacity = 32

    static func store(_ body: NSAttributedString, for identifier: String) {
        lock.lock()
        defer { lock.unlock() }
        if bodies[identifier] == nil {
            order.append(identifier)
        }
        bodies[identifier] = body
        while order.count > capacity {
            bodies.removeValue(forKey: order.removeFirst())
        }
    }

    public static func take(for identifier: String) -> NSAttributedString? {
        lock.lock()
        defer { lock.unlock() }
        guard let body = bodies.removeValue(forKey: identifier) else {
            return nil
        }
        order.removeAll { $0 == identifier }
        return body
    }
}

let timgramNotificationEmojiLog = OSLog(subsystem: "me.scvairy.Timgram", category: "notificationEmoji")

struct TimgramNotificationEmojiPlacement: Equatable {
    let range: NSRange
    let fileId: Int64
}

func timgramNotificationEmojiPlacements(text: String, messageText: String, entities: [MessageTextEntity]) -> [TimgramNotificationEmojiPlacement] {
    var custom: [(range: Range<Int>, fileId: Int64)] = []
    for entity in entities {
        if case let .CustomEmoji(_, fileId) = entity.type {
            custom.append((entity.range, fileId))
        }
    }
    guard !custom.isEmpty, !messageText.isEmpty else {
        return []
    }
    let nsText = text as NSString
    let location = nsText.range(of: messageText).location
    guard location != NSNotFound else {
        return []
    }
    let messageLength = (messageText as NSString).length
    return custom.compactMap { item in
        guard item.range.lowerBound >= 0, item.range.upperBound <= messageLength, !item.range.isEmpty else {
            return nil
        }
        return TimgramNotificationEmojiPlacement(range: NSRange(location: location + item.range.lowerBound, length: item.range.count), fileId: item.fileId)
    }
}

func timgramDeliverWithCustomEmoji(account: Account, message: Message, notification: PlatformNotificationRequest, deliver: @escaping () -> Void) {
    let text = notification.body
    let identifier = notification.identifier
    guard #available(macOS 15.0, *) else {
        deliver()
        return
    }
    let placements = timgramNotificationEmojiPlacements(text: text, messageText: message.text, entities: message.attributes.compactMap { $0 as? TextEntitiesMessageAttribute }.first?.entities ?? [])
    guard !placements.isEmpty else {
        deliver()
        return
    }
    var fileIds: [Int64] = []
    for placement in placements where !fileIds.contains(placement.fileId) && fileIds.count < 10 {
        fileIds.append(placement.fileId)
    }
    os_log("%{public}d emoji placements, %{public}d files", log: timgramNotificationEmojiLog, type: .info, placements.count, fileIds.count)
    _ = (timgramNotificationEmojiImages(account: account, fileIds: fileIds)
    |> timeout(3.0, queue: Queue.concurrentDefaultQueue(), alternate: .single([:]))
    |> take(1)
    |> deliverOnMainQueue).start(next: { images in
        if let body = timgramNotificationBody(text: text, placements: placements, images: images) {
            TimgramNotificationBodies.store(body, for: identifier)
        }
        deliver()
    })
}

private let timgramEmojiPointSize = NSMakeSize(64, 64)
private let timgramEmojiQueue = Queue(name: "timgram.notificationEmoji", qos: .userInitiated)

private func timgramNotificationEmojiImages(account: Account, fileIds: [Int64]) -> Signal<[Int64: CGImage], NoError> {
    return TelegramEngine(account: account).stickers.resolveInlineStickers(fileIds: fileIds)
    |> take(1)
    |> mapToSignal { files -> Signal<[Int64: CGImage], NoError> in
        os_log("%{public}d of %{public}d emoji files resolved", log: timgramNotificationEmojiLog, type: .info, files.count, fileIds.count)
        let signals = files.values.map { file in
            timgramNotificationEmojiImage(account: account, file: file) |> map { (file.fileId.id, $0) }
        }
        if signals.isEmpty {
            return .single([:])
        }
        return combineLatest(signals) |> map { pairs in
            var result: [Int64: CGImage] = [:]
            for (fileId, image) in pairs {
                if let image {
                    result[fileId] = image
                }
            }
            return result
        }
    }
}

private func timgramNotificationEmojiImage(account: Account, file: TelegramMediaFile) -> Signal<CGImage?, NoError> {
    let reference = FileMediaReference.standalone(media: file)
    let isVideo = file.isVideoEmoji || file.isVideoSticker || file.fileName == "webm-preview"
    let size = file.dimensions?.size.aspectFitted(timgramEmojiPointSize) ?? timgramEmojiPointSize
    let arguments = TransformImageArguments(corners: ImageCorners(), imageSize: size, boundingSize: size, intrinsicInsets: NSEdgeInsets())
    let transformations: [Signal<ImageDataTransformation, NoError>]
    if file.mimeType == "image/webp" {
        transformations = [chatMessageSticker(postbox: account.postbox, file: reference, small: false, scale: 2.0, fetched: true)]
    } else {
        let frames = isVideo ? [0] : [0, 30, 60, 90, 120]
        transformations = frames.map { frame in
            chatMessageAnimatedSticker(postbox: account.postbox, file: reference, small: false, scale: 2.0, size: size, fetched: true, thumbAtFrame: frame, isVideo: isVideo)
        }
    }
    let images = transformations.map { transformation in
        transformation
        |> filter { $0.data.fullSizeComplete }
        |> take(1)
        |> deliverOn(timgramEmojiQueue)
        |> map { data -> CGImage? in
            return data.execute(arguments, data.data)?.makeImage()
        }
    }
    let isTemplate = file.isCustomTemplateEmoji
    let fileId = file.fileId.id
    let mimeType = file.mimeType
    return combineLatest(images) |> map { candidates -> CGImage? in
        var best: (image: CGImage, visible: Int)?
        for candidate in candidates {
            guard let candidate, let normalized = timgramNormalized(candidate) else {
                continue
            }
            let visible = timgramVisiblePixelCount(normalized)
            if best == nil || visible > best!.visible {
                best = (normalized, visible)
            }
        }
        os_log("emoji %{public}lld: %{public}@, %{public}d frames tried, %{public}d visible pixels, template %{public}d", log: timgramNotificationEmojiLog, type: .info, fileId, mimeType, candidates.count, best?.visible ?? -1, isTemplate ? 1 : 0)
        guard let best, best.visible > 0 else {
            return nil
        }
        if isTemplate {
            return timgramTinted(best.image, color: timgramNotificationTextColor())
        }
        return best.image
    }
}

private func timgramNotificationTextColor() -> CGColor {
    let isDark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    return isDark ? CGColor(gray: 1.0, alpha: 1.0) : CGColor(gray: 0.0, alpha: 1.0)
}

private func timgramContext(side: Int) -> CGContext? {
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
        return nil
    }
    return CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}

private func timgramNormalized(_ image: CGImage) -> CGImage? {
    let side = max(image.width, image.height)
    guard side > 0, let context = timgramContext(side: side) else {
        return nil
    }
    let rect = CGRect(x: (side - image.width) / 2, y: (side - image.height) / 2, width: image.width, height: image.height)
    context.draw(image, in: rect)
    return context.makeImage()
}

private func timgramVisiblePixelCount(_ image: CGImage) -> Int {
    guard let data = image.dataProvider?.data as Data? else {
        return 0
    }
    let bytesPerRow = image.bytesPerRow
    var count = 0
    for y in 0 ..< image.height {
        let row = y * bytesPerRow
        for x in 0 ..< image.width where data[row + x * 4 + 3] != 0 {
            count += 1
        }
    }
    return count
}

private func timgramTinted(_ image: CGImage, color: CGColor) -> CGImage? {
    guard let context = timgramContext(side: image.width) else {
        return image
    }
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    context.draw(image, in: rect)
    context.setBlendMode(.sourceIn)
    context.setFillColor(color)
    context.fill(rect)
    return context.makeImage()
}

private func timgramScaled(_ image: CGImage, side: Int) -> CGImage? {
    if image.width == side {
        return image
    }
    guard let context = timgramContext(side: side) else {
        return nil
    }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    return context.makeImage()
}

@available(macOS 15.0, *)
private func timgramGlyph(_ image: CGImage, description: String) -> NSAdaptiveImageGlyph? {
    let sides = [40, 64, 96, 128].filter { $0 <= image.width }
    let tiles = sides.isEmpty ? [image.width] : sides
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, "public.heic" as CFString, tiles.count, nil) else {
        return nil
    }
    let metadata = CGImageMetadataCreateMutable()
    CGImageMetadataSetValueWithPath(metadata, nil, "tiff:\(kCGImagePropertyTIFFDocumentName)" as CFString, UUID().uuidString as CFString)
    CGImageMetadataSetValueWithPath(metadata, nil, "dc:description" as CFString, description as CFString)
    let options = [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
    for (index, side) in tiles.enumerated() {
        guard let tile = timgramScaled(image, side: side) else {
            return nil
        }
        if index == 0 {
            CGImageDestinationAddImageAndMetadata(destination, tile, metadata, options)
        } else {
            CGImageDestinationAddImage(destination, tile, options)
        }
    }
    guard CGImageDestinationFinalize(destination) else {
        return nil
    }
    return NSAdaptiveImageGlyph(imageContent: data as Data)
}

@available(macOS 15.0, *)
private func timgramNotificationBody(text: String, placements: [TimgramNotificationEmojiPlacement], images: [Int64: CGImage]) -> NSAttributedString? {
    let body = NSMutableAttributedString(string: text)
    var glyphs: [Int64: NSAdaptiveImageGlyph] = [:]
    var placed = 0
    for placement in placements.sorted(by: { $0.range.location > $1.range.location }) {
        guard NSMaxRange(placement.range) <= body.length, let image = images[placement.fileId] else {
            continue
        }
        let glyph: NSAdaptiveImageGlyph
        if let cached = glyphs[placement.fileId] {
            glyph = cached
        } else if let made = timgramGlyph(image, description: body.attributedSubstring(from: placement.range).string) {
            glyph = made
            glyphs[placement.fileId] = made
        } else {
            continue
        }
        body.replaceCharacters(in: placement.range, with: NSAttributedString(adaptiveImageGlyph: glyph, attributes: [:]))
        placed += 1
    }
    os_log("%{public}d glyphs placed", log: timgramNotificationEmojiLog, type: .info, placed)
    return placed > 0 ? body : nil
}
