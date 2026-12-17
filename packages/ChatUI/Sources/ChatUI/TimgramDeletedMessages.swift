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

    static let deletedMark = "\u{1F5D1}\u{FE0F}"
    static let selfDestructingMark = "\u{1F4A3}"

    static func label(_ message: Message, group: [Message] = [], edited: String?) -> String? {
        var marks: [String] = []
        if (group.isEmpty ? [message] : group).contains(where: TimgramSecretMedia.showsAsRegular) {
            marks.append(selfDestructingMark)
        }
        if isDeleted(message, group: group) {
            marks.append(deletedMark)
        }
        guard !marks.isEmpty else { return nil }
        return (marks + [edited].compactMap { $0 }).joined(separator: " ")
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
        let attribute = group.compactMap(\.editedAttribute).min(by: { $0.date < $1.date }) ?? message.editedAttribute
        let edited = attribute.flatMap { $0.isHidden ? nil : (primaryEdit(message, interaction: interaction, group: group)?.label ?? L.chat.messageEdited) }
        let suffix = attribute.map { " (\(DateSelectorUtil.chatFullDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval($0.date)))))" } ?? ""
        guard let text = TimgramDeletedMessages.label(message, group: group, edited: edited) else { return nil }
        let string = NSAttributedString.initialize(string: text, color: color ?? (isList ? presentation.colors.grayText : presentation.chat.grayText(isIncoming, true)), font: isList ? .normal(.short) : .normal(.small))
        guard let label = line(string, interactions: TextViewInteractions()) else { return .some(nil) }
        var rect = NSMakeSize(.greatestFiniteMagnitude, ChatCompactRowGeometry.rightHeight).bounds.focus(label.layoutSize)
        rect.origin.x = lead + 2
        return Edit(label: label, frame: rect, lead: rect.maxX, fullDateSuffix: suffix)
    }
}

extension TimgramDeletedMessages {
    static func restoreMedia(account: Account, peerId: PeerId) {
        let archive = GGAntiDeleteAccounts.shared
        guard archive.count(account: account.id, kind: .deleted, peerId: peerId) > 0, let basePath = archive.basePath(for: account.id) else { return }
        GGAntiDeleteMediaArchive.restore(postbox: account.postbox, basePath: basePath, peerId: peerId, completion: { _ in })
    }
}
