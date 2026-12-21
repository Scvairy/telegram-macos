import Cocoa
import ChatHistoryModel
import ChatListUI
import ChatModeTypes
import ChatUI
import PeerInfoUI
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore

extension AppDelegate {
    func continueHandoff(_ target: Handoff.Target, shared: Signal<SharedApplicationContext, NoError>, fallback: @escaping (AccountRecordId) -> Void) {
        _ = (shared
        |> take(1)
        |> mapToSignal { $0.sharedContext.activeAccounts |> take(1) }
        |> deliverOnMainQueue).start(next: { [weak self] activeAccounts in
            guard let recordId = activeAccounts.accounts.first(where: { $0.1.peerId == target.accountPeerId })?.0 else {
                return
            }
            self?.openHandoff(target, recordId: recordId, fallback: fallback)
        })
    }

    private func openHandoff(_ target: Handoff.Target, recordId: AccountRecordId, fallback: @escaping (AccountRecordId) -> Void) {
        if self.deferUntilPasscodeUnlock({ [weak self] in self?.openHandoff(target, recordId: recordId, fallback: fallback) }) {
            return
        }
        guard let context = activeContext(for: nil), context.account.id == recordId else {
            fallback(recordId)
            return
        }
        switch target.screen {
        case .chat:
            let messageId = target.message?.id
            TimgramHandoffAnchor.setBottom(target.message)
            if let threadId = target.threadId {
                _ = ForumUI.openTopic(threadId, peerId: target.peerId, context: context, messageId: messageId).start()
            } else {
                navigateToChat(navigation: context.bindings.rootNavigation(), context: context, chatLocation: .peer(target.peerId), focusTarget: .init(messageId: messageId))
            }
        case .info:
            PeerInfoController.push(navigation: context.bindings.rootNavigation(), context: context, peerId: target.peerId)
        }
    }
}
