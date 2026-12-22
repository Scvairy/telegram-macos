@testable import ChatUI
import AppKit
import ChatCore
import ChatDrawnRows
import ChatHistoryModel
import LoomCore
import Postbox
import TelegramTheme
import XCTest

final class TimgramReadHoldBarTests: XCTestCase {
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
}
