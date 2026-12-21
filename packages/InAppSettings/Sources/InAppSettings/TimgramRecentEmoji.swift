import Postbox
import SwiftSignalKit
import TelegramCore

public func timgramRecentEmojiSync(account: Account) -> Disposable {
    let ownId = account.peerId
    let postbox = account.postbox
    return (timgramOutgoingCloudMessages.signal()
    |> filter { author, _ in author == ownId }
    |> mapToQueue { _, id -> Signal<Void, NoError> in
        return postbox.transaction { transaction -> Void in
            guard let message = transaction.getMessage(id), message.author?.id == ownId,
                  !message.flags.contains(.Incoming), !message.flags.contains(.CopyProtected),
                  message.forwardInfo == nil else { return }
            timgramMergeEmoji([message], transaction: transaction)
        }
    }).start()
}
