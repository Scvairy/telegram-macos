import XCTest
import InputView
import ChatDrawnRows
import InputTextView
@testable import ChatUI

final class TimgramCopyLinkTests: XCTestCase {
    func testHiddenURLKeepsFullTarget() {
        let url = "https://example.org/__file__?data=" + String(repeating: "a", count: 320)
        let label = NSAttributedString(string: "Скачать чек-лист", attributes: [TextInputAttributes.textUrl: TextInputTextUrlAttribute(url: url)])
        XCTAssertEqual(timgramLinkCopyText(label), url)
    }

    func testPreviewWrapsLiteralURLAndForwardsClick() {
        let url = "https://example.org/__file__?path=" + String(repeating: "a", count: 320)
        var clicked = false
        let preview = TimgramLinkPreviewItem(url: url, handler: { clicked = true })
        XCTAssertEqual(preview.title, url)
        XCTAssertEqual(preview.rowFields["title"] as? String, url)
        XCTAssertFalse(preview.removeTail)
        XCTAssertEqual(preview.overrideWidth, 300)
        preview.handler?()
        XCTAssertTrue(clicked)
    }

    func testVisibleURLAndEmptyTarget() {
        let url = "https://example.org/path"
        XCTAssertEqual(timgramLinkCopyText(NSAttributedString(string: url)), url)
        XCTAssertEqual(timgramLinkCopyText(NSAttributedString(string: url, attributes: [TextInputAttributes.textUrl: TextInputTextUrlAttribute(url: "")])), url)
    }
}
