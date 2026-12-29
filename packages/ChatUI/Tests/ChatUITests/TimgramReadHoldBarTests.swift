@testable import ChatUI
import AppKit
import ChatCore
import ChatHistoryModel
import LoomCore
import Postbox
import SwiftSignalKit
import struct TelegramCore.Namespaces
import TelegramTheme
import XCTest

final class TimgramReadHoldBarTests: XCTestCase {
    private func index(_ id: Int32) -> MessageIndex {
        let peerId = PeerId(namespace: Namespaces.Peer.CloudChannel, id: PeerId.Id._internalFromInt64Value(1))
        return MessageIndex(id: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: id), timestamp: id)
    }

    func testHeldUnreadBarUsesItsEntireBackground() throws {
        let entry = ChatHistoryEntry.UnreadEntry(MessageIndex.absoluteLowerBound(), .bubble, TelegramTheme.theme, .init(nil, .init()))
        var taps = 0
        let item = try XCTUnwrap(ChatLoomUnreadRowItem(NSMakeSize(320, 32), entry: entry, presentation: TelegramTheme.theme, text: "Unread messages.\nTap to read", timgramRead: { taps += 1 }))
        let row = try XCTUnwrap(ChatLoomDrawnService.unread(item, width: 320, height: item.height))
        XCTAssertTrue(row.families.contains(.service))
        XCTAssertEqual(row.regions.count, 1)
        XCTAssertEqual(row.regions.first?.frame.width, 320)
        XCTAssertEqual(item.accessibilityLabel, "Unread messages. Tap to read")
        let labels = (row.documentLayers?.asList ?? []).compactMap { layer -> LoomRecord? in
            guard case let .record(fields) = layer, fields["t"]?.text == "label" else { return nil }
            return fields
        }
        XCTAssertEqual(labels.map { $0["text"]?.text ?? "" }, ["Unread messages.", "Tap to read"])
        XCTAssertNotEqual(labels.first?["c"], labels.last?["c"])
        let shortHeight = item.height
        _ = item.makeSize(150)
        XCTAssertGreaterThan(item.height, shortHeight)
        _ = item.makeSize(320)
        XCTAssertEqual(item.height, shortHeight)
        XCTAssertTrue(ChatLoomDrawnService.perform(try XCTUnwrap(row.regions.first).region, item: item))
        XCTAssertEqual(taps, 1)
        let plain = try XCTUnwrap(ChatLoomUnreadRowItem(NSMakeSize(320, 32), entry: entry, presentation: TelegramTheme.theme))
        XCTAssertTrue(try XCTUnwrap(ChatLoomDrawnService.unread(plain, width: 320, height: plain.height)).regions.isEmpty)
    }

    func testGhostModeHoldsReadsFromTheOpeningAndPlacesATopicsRow() {
        let hold = TimgramReadHold(), ghost = ValuePromise<Bool>(true)
        var held: [Bool] = []
        hold.followGhost(ghost.get())
        let disposable = hold.held.start(next: { held.append($0) })
        defer { disposable.dispose() }
        XCTAssertTrue(hold.isHeld)
        hold.release()
        XCTAssertTrue(hold.isHeld, "neither a send nor leaving the chat ends it")
        ghost.set(false)
        XCTAssertFalse(hold.isHeld)
        XCTAssertEqual(held, [true, false])

        let newest = TimgramReadHold.ThreadTail(threadId: 1, incoming: [index(1), index(2), index(3)], reachesNewest: true, opening: index(1))
        XCTAssertEqual(newest.edge(unreadCount: 2, isOpeningLive: true), index(2).peerLocalPredecessor())
        XCTAssertNil(newest.edge(unreadCount: 0, isOpeningLive: true))
        let middle = TimgramReadHold.ThreadTail(threadId: 1, incoming: [index(1), index(2)], reachesNewest: false, opening: index(1))
        XCTAssertEqual(middle.edge(unreadCount: 40, isOpeningLive: true), index(1))
        XCTAssertNil(middle.edge(unreadCount: 40, isOpeningLive: false))
        XCTAssertEqual(middle.edge(unreadCount: 39, read: .init(threadId: 1, index: index(2)), isOpeningLive: true), index(2), "a partial read moves the row down")
        XCTAssertEqual(middle.edge(unreadCount: 39, read: .init(threadId: 2, index: index(2)), isOpeningLive: true), index(1), "another topic's read")
    }

    func testReadButtonShowsPastTheReadEdgeOnly() {
        func needed(_ unread: Int32, _ visible: Int32?, _ edge: Int32?, row: Bool = false) -> Bool {
            TimgramReadButton.isNeeded(unreadCount: unread, visible: visible.map(index), edge: edge.map(index), showsUnreadRow: row)
        }
        XCTAssertTrue(needed(2, 5, 4))
        XCTAssertFalse(needed(2, 5, 5), "everything on screen has just been read")
        XCTAssertFalse(needed(2, 3, 5), "scrolled up, the row is below the screen")
        XCTAssertTrue(needed(2, 5, nil))
        XCTAssertFalse(needed(0, 5, 4))
        XCTAssertFalse(needed(2, nil, 4))
        XCTAssertFalse(needed(2, 5, 4, row: true))
    }

    func testReadButtonSkipsAShortMissingRowAndHidesAtOnce() {
        let button = TimgramReadButton()
        var shown: [Bool] = []
        button.show = { shown.append($0) }
        func passDelay() {
            let done = expectation(description: "delay")
            DispatchQueue.main.asyncAfter(deadline: .now() + TimgramReadButton.appearanceDelay * 2) { done.fulfill() }
            wait(for: [done], timeout: 5)
        }
        button.update(isNeeded: true)
        button.update(isNeeded: false)
        passDelay()
        XCTAssertEqual(shown, [])
        button.update(isNeeded: true)
        button.update(isNeeded: true)
        passDelay()
        XCTAssertEqual(shown, [true])
        button.update(isNeeded: false)
        XCTAssertEqual(shown, [true, false])
    }
}
