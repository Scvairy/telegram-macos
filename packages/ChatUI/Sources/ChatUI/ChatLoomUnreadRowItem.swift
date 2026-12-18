import AppKit
import ChatHistoryModel
import Localization
import LoomUI
import SwiftSignalKit
import TelegramTheme
import HostedRows
import TGUIKit

final class ChatLoomUnreadRowItem: HostedRowItem {
    static let preparationQueue = Queue(name: "chat.history.unread.text")
    private static let preparedText: NSCache<NSAttributedString, PreparedText> = {
        let cache = NSCache<NSAttributedString, PreparedText>()
        cache.countLimit = 16
        return cache
    }()

    private final class PreparedText {
        let layout: LoomHostTextLayout

        init(_ layout: LoomHostTextLayout) {
            self.layout = layout
        }
    }

    // TIMGRAM: keep the normal one-line separator outside a hold.
    static func text(presentation: TelegramPresentationTheme, held: Bool = false) -> NSAttributedString {
        guard held else {
            return .initialize(string: L.messages.unreadMark, color: presentation.colors.grayText, font: .normal(.text))
        }
        return heldText(L.timgram.chatTapToRead, presentation: presentation)
    }

    static func heldText(_ title: String, presentation: TelegramPresentationTheme, inline: Bool = false) -> NSAttributedString {
        let label = NSMutableAttributedString(attributedString: .initialize(string: title, color: presentation.colors.grayText, font: .normal(.text)))
        if let split = title.firstIndex(of: "\n") {
            if inline {
                label.replaceCharacters(in: NSRange(split...split, in: title), with: " ")
            }
            label.addAttribute(.foregroundColor, value: presentation.colors.accent, range: NSRange(title.index(after: split)..., in: title))
        }
        return NSAttributedString(attributedString: label)
    }

    static func cachedLayout(for text: NSAttributedString) -> LoomHostTextLayout? {
        preparedText.object(forKey: text)?.layout
    }

    static func prepare(_ text: NSAttributedString) -> LoomHostTextLayout? {
        if let layout = cachedLayout(for: text) { return layout }
        // TIMGRAM: shape both lines of the held bar together.
        let prepared = text.string.contains("\n") ? TextSystem.prepareParagraph(text, maxWidth: .greatestFiniteMagnitude, centered: true) : TextSystem.prepareSingleLine(text, maxWidth: .greatestFiniteMagnitude)
        guard let layout = prepared else { return nil }
        preparedText.setObject(PreparedText(layout), forKey: text)
        return layout
    }

    // TIMGRAM: keep both layouts ready so resizing never splits the action mid-phrase.
    private let wrappedText: LoomHostTextLayout
    private let inlineText: LoomHostTextLayout?
    var text: LoomHostTextLayout {
        guard let inlineText else { return wrappedText }
        let metrics = ChatHistoryMetrics.current
        let offset = hasVerticalTopic ? abs(metrics.serviceVerticalTopicOffset) : 0
        let available = width - 2 * (metrics.unreadHorizontalInset + offset)
        return inlineText.size.width <= available ? inlineText : wrappedText
    }
    let presentation: TelegramPresentationTheme
    let hasVerticalTopic: Bool

    // TIMGRAM: the action belongs to the scrolling row.
    let timgramRead: (() -> Void)?

    init?(_ initialSize: NSSize, entry: ChatHistoryEntry, presentation: TelegramPresentationTheme, text: LoomHostTextLayout, timgramRead: (() -> Void)? = nil) {
        self.timgramRead = timgramRead
        guard case .UnreadEntry = entry else { return nil }
        self.wrappedText = text
        if timgramRead != nil {
            self.inlineText = Self.prepare(Self.heldText(text.string as String, presentation: presentation, inline: true))
        } else {
            self.inlineText = nil
        }
        self.presentation = presentation
        self.hasVerticalTopic = entry.additionalData.monoforumState == .vertical
        super.init(initialSize, stableId: entry.stableId)
    }

    // TIMGRAM: allow space for the second line inside the standard strip.
    override var height: CGFloat {
        let metrics = ChatHistoryMetrics.current
        return timgramRead == nil ? metrics.unreadRowHeight : max(metrics.unreadRowHeight, ceil(text.size.height) + metrics.unreadVerticalInset * 2 + 10)
    }
    override var canBeAnchor: Bool { false }
    override var instantlyResize: Bool { true }
    override var backdorColor: NSColor { .clear }
}
