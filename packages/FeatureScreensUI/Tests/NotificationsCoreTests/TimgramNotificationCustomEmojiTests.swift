import Foundation
import TelegramCore
import XCTest
@testable import NotificationsCore

final class TimgramNotificationCustomEmojiTests: XCTestCase {
    private func customEmoji(_ range: Range<Int>, _ fileId: Int64) -> MessageTextEntity {
        return MessageTextEntity(range: range, type: .CustomEmoji(stickerPack: nil, fileId: fileId))
    }

    func testPlacementsFollowTheMessageTextInsideThePreview() {
        let messageText = "hi 😀 and 🐈"
        let entities = [customEmoji(3 ..< 5, 1), customEmoji(10 ..< 12, 2)]
        let placements = timgramNotificationEmojiPlacements(text: "Alice: " + messageText, messageText: messageText, entities: entities)
        XCTAssertEqual(placements, [
            TimgramNotificationEmojiPlacement(range: NSRange(location: 10, length: 2), fileId: 1),
            TimgramNotificationEmojiPlacement(range: NSRange(location: 17, length: 2), fileId: 2),
        ])
    }

    func testNoPlacementsWhenThePreviewHidesTheText() {
        let entities = [customEmoji(0 ..< 2, 1)]
        XCTAssertEqual(timgramNotificationEmojiPlacements(text: "New message", messageText: "😀", entities: entities), [])
    }

    func testOtherEntitiesAndRangesPastTheTextAreIgnored() {
        let entities = [
            MessageTextEntity(range: 0 ..< 2, type: .Bold),
            customEmoji(2 ..< 9, 3),
        ]
        XCTAssertEqual(timgramNotificationEmojiPlacements(text: "😀x", messageText: "😀x", entities: entities), [])
    }
}
