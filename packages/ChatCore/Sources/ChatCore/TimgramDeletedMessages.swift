import Foundation
import Localization
import Postbox
import TelegramCore
import TelegramTheme
import TelegramUtils
import LoomAppKit
import GGFeaturesShared

public enum TimgramDeletedMessages {
    public static func isDeleted(_ message: Message, group: [Message] = []) -> Bool {
        if group.isEmpty {
            return message.ggIsDeleted
        }
        return group.allSatisfy(\.ggIsDeleted)
    }

    public static func iconNames(_ message: Message, group: [Message] = []) -> [String] {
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

    public static func alpha(_ row: ChatHistoryMessageRow?) -> Double? {
        guard let row, let message = row.message else { return nil }
        let group = row.messages.count > 1 ? row.messages : []
        guard isDeleted(message, group: group) else { return nil }
        return Double(GGAntiDeleteSettings.alpha(forTransparency: GGAntiDeleteSettings.transparency.value))
    }
}

extension TimgramDeletedMessages {
    public static func restoreMedia(account: Account, peerId: PeerId) {
        let archive = GGAntiDeleteAccounts.shared
        guard archive.count(account: account.id, kind: .deleted, peerId: peerId) > 0, let basePath = archive.basePath(for: account.id) else { return }
        GGAntiDeleteMediaArchive.restore(postbox: account.postbox, basePath: basePath, peerId: peerId, completion: { _ in })
    }
}
