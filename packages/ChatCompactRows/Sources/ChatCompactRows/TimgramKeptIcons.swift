import ChatCore
import ChatDrawnRows
import Foundation
import LoomCore
import PlatformServices
import Postbox
import TelegramCore

enum TimgramKeptIcons {
    private static let side: CGFloat = 14
    private static let gap: CGFloat = 2

    static func images(_ messages: [Message], interaction: ChatInteraction, ink: PlatformColor) -> [LoomPixelImage] {
        guard let message = messages.first, !interaction.isLogInteraction, !message.isScheduledMessage else { return [] }
        return TimgramDeletedMessages.iconNames(message, group: messages).compactMap { ChatLoomDrawnRichTextImages.named($0, color: ink) }
    }

    static func width(_ icons: [LoomPixelImage]) -> CGFloat {
        CGFloat(icons.count) * (side + gap)
    }

    static func marks(_ icons: [LoomPixelImage], after lead: CGFloat) -> [(name: String, mark: ChatLoomTextBubble.Check)] {
        icons.enumerated().map { index, image in
            let x = lead + gap + CGFloat(index) * (side + gap)
            return ("kept\(index)", .init(image: image, frame: CGRect(x: x, y: (ChatCompactRowGeometry.rightHeight - side) / 2, width: side, height: side)))
        }
    }
}
