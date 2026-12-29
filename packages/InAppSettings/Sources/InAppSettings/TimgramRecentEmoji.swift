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

func timgramMergeEmoji(_ messages: [Message], transaction: Transaction) {
    let plain = messages.flatMap { $0.text.recentEmojiCandidates }
    var custom: [MediaId] = []
    for message in messages {
        for case let attribute as TextEntitiesMessageAttribute in message.attributes {
            for entity in attribute.entities {
                if case let .CustomEmoji(_, fileId) = entity.type {
                    custom.append(MediaId(namespace: Namespaces.Media.CloudFile, id: fileId))
                }
            }
        }
    }
    guard !plain.isEmpty || !custom.isEmpty else { return }
    transaction.updatePreferencesEntry(key: ApplicationSpecificPreferencesKeys.recentEmoji) { entry in
        let value = entry?.get(RecentUsedEmoji.self) ?? RecentUsedEmoji.defaultSettings
        var emoji = value.emojies
        for item in plain {
            emoji = recentEmojiUsing(item, in: emoji)
        }
        var seen = Set<MediaId>()
        let animated = (custom.reversed() + value.animated).filter { seen.insert($0).inserted }
        return PreferencesEntry(RecentUsedEmoji(emojies: emoji, animated: Array(animated.prefix(32)), skinModifiers: value.skinModifiers))
    }
}
