import Colors; import Foundation
import ChatHistoryModel
import LoomCore
import TelegramTheme
import HostedRows

public final class ChatLoomUnreadRowItem: HostedRowItem {
    public let text: String
    public let presentation: TelegramPresentationTheme
    private let vertical: Bool

    public let timgramRead: (() -> Void)?
    public init?(_ initialSize: NSSize, entry: ChatHistoryEntry, presentation: TelegramPresentationTheme, text: String? = nil, timgramRead: (() -> Void)? = nil) {
        self.timgramRead = timgramRead
        guard case .UnreadEntry = entry else { return nil }
        self.text = text ?? ChatPresentationDocument.historyHeader.record("unread")?["text"]?.asString ?? ""
        self.presentation = presentation
        self.vertical = entry.additionalData.monoforumState == .vertical
        super.init(initialSize, stableId: entry.stableId)
    }

    public func layers(width: CGFloat, height: CGFloat, fill: String, ink: String, accent: String = "") -> Value? {
        ChatPresentationDocument.historyHeader.record("unreadRow", [
            "w": .double(width), "h": .double(height), "m": ChatHistoryMetrics.current.header,
            "vertical": .bool(vertical), "text": .string(text), "fill": .string(fill), "ink": .string(ink),
            "accent": .string(accent)
        ])?["layers"]
    }

    // TIMGRAM: a narrow chat puts the held bar's action on a second line.
    private var heldHeight: (width: CGFloat, value: CGFloat)?
    public override var height: CGFloat {
        let standard = ChatHistoryMetrics.current.unreadRowHeight
        guard timgramRead != nil, text.contains("\n") else { return standard }
        let width = self.width
        if let heldHeight, heldHeight.width == width { return heldHeight.value }
        let value = ChatPresentationDocument.historyHeader.record("heldHeight", [
            "w": .double(width), "h": .double(standard), "m": ChatHistoryMetrics.current.header,
            "vertical": .bool(vertical), "text": .string(text)
        ])?["height"]?.asDouble.map { CGFloat($0) } ?? standard
        heldHeight = (width, value)
        return value
    }
    public override var canBeAnchor: Bool { false }
    public override var instantlyResize: Bool { true }
    public override var backdorColor: PlatformColor { .clear }
    public override var accessibilityLabel: String? { text.replacingOccurrences(of: "\n", with: " ") }
}
