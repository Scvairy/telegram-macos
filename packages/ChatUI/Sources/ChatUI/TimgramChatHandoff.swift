import Foundation
import ChatModeTypes
import ChatHistoryModel
import Postbox
import TelegramContext
import TelegramCore
import TelegramUtils
import ChatCore
import HostedRows

extension ChatController {
    func publishTimgramHandoff() {
        let handoffTarget: Handoff.Target?
        switch chatLocation {
        case let .peer(peerId):
            handoffTarget = mode == .history ? Handoff.Target(screen: .chat, accountPeerId: context.peerId, peerId: peerId) : nil
        case let .thread(message):
            handoffTarget = message.isForumPost ? Handoff.Target(screen: .chat, accountPeerId: context.peerId, peerId: message.peerId, threadId: message.threadId) : nil
        }
        Handoff.publish(owner: self, target: handoffTarget, title: chatInteraction.peer?.displayTitle, lowestVisibleMessage: { [weak self] in
            self?.lowestVisibleCloudMessage()
        })
    }

    private func lowestVisibleCloudMessage() -> MessageIndex? {
        guard isLoaded() else {
            return nil
        }
        let table = genericView.history
        let range = table.visibleRows()
        guard range.location != NSNotFound else {
            return nil
        }
        var result: MessageIndex?
        for index in range.location ..< range.location + range.length {
            if let item = table.item(at: index) as? ChatHistoryMessageRow, let message = item.message, message.id.namespace == Namespaces.Message.Cloud, message.id.peerId == chatLocation.peerId {
                let messageIndex = MessageIndex(message)
                if result.map({ $0 < messageIndex }) ?? true {
                    result = messageIndex
                }
            }
        }
        return result
    }
}
