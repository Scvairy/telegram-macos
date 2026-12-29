import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore

private let expiredMediaQueue = Queue(name: "ExpiredMedia", qos: .background)

private extension Transaction {
    func isExpired(_ entry: StorageBox.Entry) -> Bool {
        let users = entry.references.filter { $0.peerId != 0 }
        return !users.isEmpty && users.allSatisfy { user in
            let id = MessageId(peerId: PeerId(user.peerId), namespace: Int32(user.messageNamespace), id: user.messageId)
            return id.peerId.namespace == Namespaces.Peer.CloudUser && getMessage(id)?.media.contains { $0 is TelegramMediaExpiredContent } == true
        }
    }
}

public extension Postbox {
    /// Goes through the storage register page by page. Each page starts after the last one ended, so the stack does not grow with the register.
    func removeExpiredMedia(pageSize: Int = 200) -> Signal<Never, NoError> {
        Signal { subscriber in
            // TIMGRAM: the owner can keep media that opens once.
            guard !TimgramKeepOneTimeMedia.isEnabled else {
                subscriber.putCompletion()
                return EmptyDisposable
            }
            let current = MetaDisposable()
            func remove(after page: Data?) {
                let running = MetaDisposable()
                current.set(running)
                var following: Data?
                running.set(self.removeExpiredMedia(onPageAfter: page, pageSize: pageSize).start(next: { following = $0 }, completed: {
                    if let following { remove(after: following) } else { subscriber.putCompletion() }
                }))
            }
            remove(after: nil)
            return current
        }
    }

    /// Cleans one page and gives the start of the next one, or nil after the last.
    private func removeExpiredMedia(onPageAfter page: Data?, pageSize: Int) -> Signal<Data?, NoError> {
        let box = mediaBox, register = box.storageBox, files = FileManager.default, previews = box.basePath + "/cache/"
        return register.enumerateItems(startingWith: page, limit: pageSize) |> mapToSignal { ids, next in
            register.get(ids: ids)
            |> mapToSignal { entries in self.transaction { transaction in entries.filter(transaction.isExpired).map { MediaResourceId(String(decoding: $0.id, as: UTF8.self)) } } }
            |> mapToSignal { $0.isEmpty ? .single([]) : box.removeCachedResourcesWithResult($0) }
            |> deliverOn(expiredMediaQueue)
            |> map { removed in
                let names = Set(removed.map(\.stringRepresentation))
                register.remove(ids: names.map { Data($0.utf8) })
                for name in next == nil || !names.isEmpty ? (try? files.contentsOfDirectory(atPath: previews)) ?? [] : [] {
                    let id = String(name.prefix { $0 != ":" }), file = box.basePath + "/" + id
                    if names.contains(id) || id.hasPrefix("secret-file-") && (fileSize(file) ?? fileSize(file + "_partial") ?? 0) == 0 { try? files.removeItem(atPath: previews + name) }
                }
                return next
            }
        }
    }
}
