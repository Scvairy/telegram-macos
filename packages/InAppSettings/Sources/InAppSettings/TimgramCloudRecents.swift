import Foundation
import CryptoKit
import Postbox
import SwiftSignalKit
import TelegramCore

private struct CloudRecentsState: Codable {
    var local: [String: [String]] = [:]
    var imported: [String: String] = [:]
}

private struct CloudRecentsPacket: Codable {
    let revision: String
    let values: [String]
}

private let stickerList = Namespaces.OrderedItemList.CloudRecentStickers
private let stateKey = applicationSpecificPreferencesKey(71002)

private func stickerIDs(_ transaction: Transaction) -> [String] {
    transaction.getOrderedListItems(collectionId: stickerList).compactMap { entry in
        entry.contents.get(RecentMediaItem.self).map { String($0.media.fileId.id) }
    }
}

private func promoteStickers(_ values: [String], transaction: Transaction) {
    let entries = transaction.getOrderedListItems(collectionId: stickerList)
    var known: [Int64: OrderedItemListEntry] = [:]
    for entry in entries {
        if let file = entry.contents.get(RecentMediaItem.self) { known[file.media.fileId.id] = entry }
    }
    for value in values.reversed() {
        guard let id = Int64(value) else { continue }
        let mediaId = MediaId(namespace: Namespaces.Media.CloudFile, id: id)
        if let entry = known[id] {
            transaction.addOrMoveToFirstPositionOrderedItemListItem(collectionId: stickerList, item: entry, removeTailIfCountExceeds: 20)
        } else if let file = transaction.getMedia(mediaId) as? TelegramMediaFile, file.isSticker, !file.isCustomEmoji,
                  let contents = CodableEntry(RecentMediaItem(file)) {
            transaction.addOrMoveToFirstPositionOrderedItemListItem(collectionId: stickerList, item: OrderedItemListEntry(id: RecentMediaItemId(mediaId).rawValue, contents: contents), removeTailIfCountExceeds: 20)
        }
    }
}

private func cloudKey(_ account: Account) -> String {
    let identity = "\(account.testingEnvironment):\(account.peerId.toInt64())"
    let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    return "timgram.recents.1." + digest
}

private func watchRecents(account: Account, engine: TelegramEngine, key: String) -> Disposable {
    let store = NSUbiquitousKeyValueStore.default
    let postbox = account.postbox
    let kinds = ["emoji", "custom", "stickers"]
    let updates = Signal<Void, NoError> { subscriber in
        let observer = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main) { _ in
            subscriber.putNext(())
        }
        subscriber.putNext(())
        return ActionDisposable { NotificationCenter.default.removeObserver(observer) }
    }
    let views = postbox.combinedView(keys: [.orderedItemList(id: stickerList), emojiViewKey])
    return (combineLatest(views, updates)
    |> deliverOnMainQueue
    |> mapToQueue { _, _ -> Signal<Void, NoError> in
        guard store.bool(forKey: key) else { return .single(()) }
        var packets: [String: CloudRecentsPacket] = [:]
        for kind in kinds {
            guard let data = store.data(forKey: key + "." + otherDevice + "." + kind), data.count < 16384,
                  let packet = try? JSONDecoder().decode(CloudRecentsPacket.self, from: data),
                  packet.values.count <= 20, packet.values.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 128 }) else { continue }
            packets[kind] = packet
        }
        return postbox.transaction { transaction -> CloudRecentsState in
            transaction.getPreferencesEntry(key: stateKey)?.get(CloudRecentsState.self) ?? CloudRecentsState()
        }
        |> mapToSignal { previous -> Signal<Void, NoError> in
            let incoming = packets.filter { previous.imported[$0.key] != $0.value.revision }
            return resolveEmoji(incoming["custom"]?.values ?? [], engine: engine)
            |> mapToSignal { files -> Signal<Void, NoError> in
                return postbox.transaction { transaction -> Void in
                    guard store.bool(forKey: key) else { return }
                    var state = previous
                    let before = recentValues(transaction)
                    for kind in kinds {
                        let values = before[kind] ?? []
                        let ownKey = key + "." + thisDevice + "." + kind
                        if values != previous.local[kind] || store.data(forKey: ownKey) == nil, !values.isEmpty || previous.local[kind] != nil {
                            let packet = CloudRecentsPacket(revision: UUID().uuidString, values: values)
                            if let data = try? JSONEncoder().encode(packet) {
                                store.set(data, forKey: ownKey)
                            }
                        }
                        if let packet = incoming[kind] {
                            state.imported[kind] = packet.revision
                            if packet.values != values && !packet.values.isEmpty {
                                if kind == "stickers" { promoteStickers(packet.values, transaction: transaction) }
                                else { promoteEmoji(kind, packet.values, files: files, transaction: transaction) }
                            }
                        }
                    }
                    state.local = recentValues(transaction)
                    if state.local != previous.local || state.imported != previous.imported {
                        transaction.updatePreferencesEntry(key: stateKey) { _ in PreferencesEntry(state) }
                    }
                }
            }
        }
    }).start()
}

private let thisDevice = "mac"
private let otherDevice = "ios"
private let emojiViewKey = PostboxViewKey.preferences(keys: [ApplicationSpecificPreferencesKeys.recentEmoji])

private func recentValues(_ transaction: Transaction) -> [String: [String]] {
    let emoji = transaction.getPreferencesEntry(key: ApplicationSpecificPreferencesKeys.recentEmoji)?.get(RecentUsedEmoji.self)
    return ["emoji": Array((emoji?.emojies ?? []).prefix(20)),
            "custom": (emoji?.animated ?? []).prefix(20).map { String($0.id) },
            "stickers": stickerIDs(transaction)]
}

private func resolveEmoji(_ values: [String], engine: TelegramEngine) -> Signal<[Int64: TelegramMediaFile], NoError> {
    .single([:])
}

private func promoteEmoji(_ kind: String, _ values: [String], files: [Int64: TelegramMediaFile], transaction: Transaction) {
    transaction.updatePreferencesEntry(key: ApplicationSpecificPreferencesKeys.recentEmoji) { entry in
        let old = entry?.get(RecentUsedEmoji.self) ?? .defaultSettings
        var plain = old.emojies
        var custom = old.animated
        if kind == "emoji" {
            var seen = Set<String>()
            plain = Array((values.flatMap { $0.recentEmojiCandidates } + plain).filter { seen.insert($0).inserted }.prefix(35))
        } else {
            var seen = Set<MediaId>()
            let ids = values.compactMap { Int64($0) }.map { MediaId(namespace: Namespaces.Media.CloudFile, id: $0) }
            custom = Array((ids + custom).filter { seen.insert($0).inserted }.prefix(32))
        }
        return PreferencesEntry(RecentUsedEmoji(emojies: plain, animated: custom, skinModifiers: old.skinModifiers))
    }
}

public func timgramCloudRecents(account: Account, engine: TelegramEngine) -> Disposable {
    let store = NSUbiquitousKeyValueStore.default
    let disposable = watchRecents(account: account, engine: engine, key: cloudKey(account))
    store.synchronize()
    return disposable
}
