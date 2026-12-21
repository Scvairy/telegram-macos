// Timgram: a folder that hides read chats keeps a chat the user reads in it (opening it, or reading it elsewhere)
// until the user switches to another folder, instead of dropping the row as soon as its unread count reaches zero.
// `ChatListController` owns one set and hands it to `chatListViewForLocation`, which wraps the folder's predicate.

import Foundation
import SwiftSignalKit
import Postbox
import TelegramCore

/// The chats a folder that hides read chats keeps showing after they are read, until the user switches to another
/// folder (`resetIfFolderChanged`). A chat joins when the folder takes it while it is unread. Postbox runs the
/// predicate again for a chat whose read state changes, on its own queue, so the set is guarded.
public final class ChatListKeptReadPeers {
    private let state = Atomic<(folderId: Int32?, peerIds: Set<PeerId>)>(value: (nil, Set()))

    public init() {
    }

    /// Forgets the kept chats when `filter` is another folder than the last one shown.
    public func resetIfFolderChanged(_ filter: ChatListFilter?) {
        let folderId = filter?.id
        let _ = self.state.modify { value in
            if value.folderId == folderId {
                return value
            }
            return (folderId, Set())
        }
    }

    /// The predicate of a folder that hides read chats, keeping the chats it took while they were unread.
    func wrap(_ predicate: ChatListFilterPredicate) -> ChatListFilterPredicate {
        var result = predicate
        let include = predicate.include
        result.include = { [self] peer, isMuted, isUnread, isContact, messageCounterResult in
            if include(peer, isMuted, isUnread, isContact, messageCounterResult) {
                // The folder hides read chats, so a chat it takes is unread.
                let _ = self.state.modify { value in
                    if value.peerIds.contains(peer.id) {
                        return value
                    }
                    var value = value
                    value.peerIds.insert(peer.id)
                    return value
                }
                return true
            }
            if self.state.with({ $0.peerIds.contains(peer.id) }) {
                // Read since: the folder's other rules still apply (muted, chat types).
                return include(peer, isMuted, true, isContact, messageCounterResult)
            }
            return false
        }
        return result
    }
}
