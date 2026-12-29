import AccountTestSupport
import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore
import XCTest
@testable import TelegramContext

final class TimgramKeepOneTimeMediaTests: XCTestCase {
    private static let hook: Void = TimgramKeepOneTimeMedia.register()
    private let id = MessageId(peerId: PeerId(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(5)), namespace: Namespaces.Message.Cloud, id: 1)

    override func setUp() { super.setUp(); Self.hook }
    override func tearDown() { TimgramKeepOneTimeMedia.setEnabled(true); super.tearDown() }

    func testMediaStaysWhenAnUpdateSaysItExpired() throws {
        for timeout in [viewOnceTimeout, 10] {
            for (enabled, bySameId) in [(true, true), (true, false), (false, true), (false, false)] {
                TimgramKeepOneTimeMedia.setEnabled(enabled)
                let postbox = try openStorage(), name = "\(timeout) \(enabled) \(bySameId)"
                try value(postbox.transaction { [self] in _ = $0.addMessages([message(voice, timer: (timeout, nil))], location: .Random) })
                // An update of the stored message, and the server's new copy of it.
                let expired = message(TelegramMediaExpiredContent(data: .voiceMessage), timer: bySameId ? (timeout, 100) : nil)
                try value(postbox.transaction { [id] in
                    if bySameId { $0.updateMessage(id, update: { _ in .update(expired) }) } else { _ = $0.addMessages([expired], location: .Random) }
                })
                let stored = try XCTUnwrap(try value(postbox.transaction { [id] in $0.getMessage(id) }))
                XCTAssertEqual(stored.media.count, 1, name)
                XCTAssertEqual((stored.media.first as? TelegramMediaFile)?.fileId, enabled ? voice.fileId : nil, name)
                XCTAssertEqual(stored.media.first is TelegramMediaExpiredContent, !enabled, name)
                guard enabled else { continue }
                let timers = stored.attributes.compactMap { $0 as? AutoclearTimeoutMessageAttribute }
                XCTAssertEqual(timers.map(\.timeout), [timeout], name)
                XCTAssertEqual(timers.map(\.countdownBeginTime), [nil], "a started timer would fire again: \(name)")
            }
        }
    }

    func testAnOrdinaryChangeOfMediaIsStored() throws {
        let postbox = try openStorage(), other = file(8)
        try value(postbox.transaction { [self] in _ = $0.addMessages([message(voice, timer: nil)], location: .Random) })
        try value(postbox.transaction { [self] in $0.updateMessage(id, update: { _ in .update(message(other, timer: nil)) }) })
        let stored = try value(postbox.transaction { [id] in $0.getMessage(id) })
        XCTAssertEqual((stored?.media.first as? TelegramMediaFile)?.fileId, other.fileId)
    }

    func testTheCleanupLeavesFilesWhileTheSwitchIsOn() throws {
        let postbox = try openStorage(), box = postbox.mediaBox
        try value(postbox.transaction { [self] in _ = $0.addMessages([message(TelegramMediaExpiredContent(data: .voiceMessage), timer: nil)], location: .Random) })
        box.storageBox.add(reference: .init(peerId: id.peerId.toInt64(), messageNamespace: UInt8(id.namespace), messageId: id.id), to: Data("once".utf8), contentType: 0)
        let path = box.basePath + "/once"
        try Data([1]).write(to: URL(fileURLWithPath: path))
        for enabled in [true, false] {
            TimgramKeepOneTimeMedia.setEnabled(enabled)
            try value(postbox.removeExpiredMedia() |> map { _ in } |> then(.single(())))
            XCTAssertEqual(FileManager.default.fileExists(atPath: path), enabled)
        }
    }

    private var voice: TelegramMediaFile { file(7) }

    private func file(_ id: Int64) -> TelegramMediaFile {
        TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.CloudFile, id: id), partialReference: nil,
            resource: CloudDocumentMediaResource(datacenterId: 2, fileId: id, accessHash: id, size: 1, fileReference: nil, fileName: nil), previewRepresentations: [], videoThumbnails: [],
            immediateThumbnailData: nil, mimeType: "audio/ogg", size: 1, attributes: [.Audio(isVoice: true, duration: 1, title: nil, performer: nil, waveform: nil)], alternativeRepresentations: [])
    }

    private func message(_ media: Media, timer: (Int32, Int32?)?) -> StoreMessage {
        StoreMessage(id: id, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: 1, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: nil,
                     text: "", attributes: timer.map { [AutoclearTimeoutMessageAttribute(timeout: $0.0, countdownBeginTime: $0.1)] } ?? [], media: [media])
    }

    @discardableResult private func value<T>(_ signal: Signal<T, NoError>) throws -> T {
        let done = expectation(description: "Read the storage")
        var value: T?
        let disposable = (signal |> take(1) |> deliverOnMainQueue).start(next: { value = $0; done.fulfill() })
        defer { disposable.dispose() }
        wait(for: [done], timeout: 10)
        return try XCTUnwrap(value)
    }

    private func openStorage() throws -> Postbox {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { Postbox.sharedQueue.sync { try? FileManager.default.removeItem(at: root) } }
        return try OfflineAccount.database(at: root.path)
    }
}
