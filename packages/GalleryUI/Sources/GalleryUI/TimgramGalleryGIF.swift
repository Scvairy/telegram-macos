import Foundation
import CoreGraphics
import TelegramCore
import TelegramContext

final class TimgramGIFVideoItem: MGalleryVideoItem {
}

func timgramGalleryGIFItem(_ context: any AccountContextProtocol, _ entry: GalleryEntry, _ pagerSize: NSSize) -> MGalleryItem {
    return TimgramGIFVideoItem(context, entry, pagerSize)
}

extension MGalleryItem {
    var timgramIsGIF: Bool {
        return self is MGalleryGIFItem || self is TimgramGIFVideoItem
    }

    var timgramGIFFile: TelegramMediaFile? {
        if let item = self as? MGalleryGIFItem {
            return item.media
        }
        if let item = self as? TimgramGIFVideoItem {
            return item.media
        }
        return nil
    }
}
