import Postbox
import TelegramCore
import TelegramMediaImages
import XCTest

final class TimgramDualRoundVideoTests: XCTestCase {
    // TIMGRAM: [dual-round-video] the frame iPhones send for both cameras, 848x848.
    func testSquareFrameWithBothCamerasHasALayout() throws {
        typealias Rect = TelegramMediaVideoDisplayMetadata.Rect
        let main = Rect(x: 480, y: 480, w: 4800, h: 4800), other = Rect(x: 5987, y: 227, w: 2267, h: 2267)
        func layout(_ events: [TelegramMediaVideoDisplayMetadata.Data]) -> (dual: Bool, primary: Rect)? {
            let attribute = TelegramMediaFileAttribute.Video(duration: 5, size: PixelDimensions(width: 848, height: 848), flags: [.instantRoundVideo], preloadSize: nil, coverTime: nil, videoCodec: nil,
                                                             displayMetadata: .init(events: events.map { .init(pts: 0, isInstant: true, data: $0) }))
            let file = TelegramMediaFile(fileId: MediaId(namespace: 2, id: 9), partialReference: nil, resource: LocalFileMediaResource(fileId: 9), previewRepresentations: [], videoThumbnails: [],
                                         immediateThumbnailData: nil, mimeType: "video/mp4", size: 1024, attributes: [attribute], alternativeRepresentations: [])
            return file.videoMessageLayout.map { ($0.dual, $0.primary) }
        }
        let dual = try XCTUnwrap(layout([.trackMap(primary: main, secondary: other), .layout(swapped: false, pip: true), .trackMap(primary: other, secondary: main)]))
        XCTAssertTrue(dual.dual)
        XCTAssertEqual(dual.primary, main)
        XCTAssertEqual(try XCTUnwrap(layout([.trackMap(primary: other, secondary: main)])).primary, other)
        XCTAssertFalse(try XCTUnwrap(layout([.trackMap(primary: main, secondary: nil)])).dual)
        XCTAssertNil(layout([.trackMap(primary: main, secondary: Rect(x: 4000, y: 227, w: 2267, h: 2267))]))
        XCTAssertNil(layout([.trackMap(primary: main, secondary: Rect(x: 6987, y: 227, w: 2267, h: 2267))]))
    }
}
