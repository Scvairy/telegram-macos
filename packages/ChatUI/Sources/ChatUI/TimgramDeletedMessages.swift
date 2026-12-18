import Cocoa
import Localization
import Postbox
import TelegramCore
import TelegramTheme
import TelegramUtils
import TGUIKit
import GGFeaturesShared

enum TimgramDeletedMessages {
    static func isDeleted(_ message: Message, group: [Message] = []) -> Bool {
        if group.isEmpty {
            return message.ggIsDeleted
        }
        return group.allSatisfy(\.ggIsDeleted)
    }

    static func iconNames(_ message: Message, group: [Message] = []) -> [String] {
        let messages = group.isEmpty ? [message] : group
        var names: [String] = []
        if let shown = messages.first(where: TimgramSecretMedia.showsAsRegular) {
            names.append(shown.autoclearTimeout?.timeout == viewOnceTimeout ? "Icon_OnceView" : "Icon_SecretTimer")
        }
        if isDeleted(message, group: group) {
            names.append("menu_delete")
        }
        return names
    }

    static func alpha(_ row: ChatHistoryMessageRow?) -> Double? {
        guard let row, let message = row.message else { return nil }
        let group = row.messages.count > 1 ? row.messages : []
        guard isDeleted(message, group: group) else { return nil }
        return Double(GGAntiDeleteSettings.alpha(forTransparency: GGAntiDeleteSettings.transparency.value))
    }
}

extension ChatCompactChrome {
    static func timgramMarkedEdit(_ message: Message, interaction: ChatInteraction, presentation: TelegramPresentationTheme, isIncoming: Bool, lead: CGFloat, isList: Bool,
                                  color: NSColor?, group: [Message]) -> Edit?? {
        guard !interaction.isLogInteraction, !message.isScheduledMessage else { return nil }
        let names = TimgramDeletedMessages.iconNames(message, group: group)
        guard !names.isEmpty else { return nil }
        let gray = color ?? (isList ? presentation.colors.grayText : presentation.chat.grayText(isIncoming, true))
        let side: CGFloat = isList ? 15 : 14
        let bounds = NSMakeSize(.greatestFiniteMagnitude, ChatCompactRowGeometry.rightHeight).bounds
        var x = lead
        var icons: [ChatLoomTextBubble.Check] = []
        for name in names {
            guard let image = ChatLoomDrawnRichTextImages.named(name, color: gray) else { continue }
            var rect = bounds.focus(NSMakeSize(side, side))
            rect.origin.x = x + 2
            icons.append(ChatLoomTextBubble.Check(image: image, frame: rect))
            x = rect.maxX
        }
        guard !icons.isEmpty else { return nil }
        let attribute = group.compactMap(\.editedAttribute).min(by: { $0.date < $1.date }) ?? message.editedAttribute
        let edited = attribute.flatMap { $0.isHidden ? nil : (primaryEdit(message, interaction: interaction, group: group)?.label ?? L.chat.messageEdited) }
        let suffix = attribute.map { " (\(DateSelectorUtil.chatFullDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval($0.date)))))" } ?? ""
        let string = NSAttributedString.initialize(string: edited ?? ".", color: edited == nil ? .clear : gray, font: isList ? .normal(.short) : .normal(.small))
        guard let label = line(string, interactions: TextViewInteractions()) else { return .some(nil) }
        var rect = bounds.focus(label.layoutSize)
        rect.origin.x = x + (edited == nil ? 0 : 2)
        return Edit(label: label, frame: rect, lead: rect.maxX, fullDateSuffix: suffix, icons: icons)
    }
}

extension TimgramDeletedMessages {
    static func restoreMedia(account: Account, peerId: PeerId) {
        let archive = GGAntiDeleteAccounts.shared
        guard archive.count(account: account.id, kind: .deleted, peerId: peerId) > 0, let basePath = archive.basePath(for: account.id) else { return }
        GGAntiDeleteMediaArchive.restore(postbox: account.postbox, basePath: basePath, peerId: peerId, completion: { _ in })
    }
}
