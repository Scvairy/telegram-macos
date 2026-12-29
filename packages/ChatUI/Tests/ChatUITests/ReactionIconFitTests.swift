import LoomCore
import LoomUI
import XCTest
@testable import ChatUI

final class ReactionIconFitTests: XCTestCase {
    private func icon(share: CGFloat, complete: Bool = true) -> ImageDataTransformation {
        ImageDataTransformation(data: ImageRenderData(nil, Data([1]), complete), execute: { arguments, _ in
            var drawing = LoomPictureDrawing(size: arguments.drawingSize, scale: 2)
            let side = arguments.imageSize.width * share
            drawing.fill(CGRect(x: (arguments.boundingSize.width - side) / 2, y: (arguments.boundingSize.height - side) / 2, width: side, height: side), .black)
            return drawing.render()
        })
    }

    private func drawnShare(_ icon: ImageDataTransformation) throws -> CGFloat {
        let size = CGSize(width: 16, height: 16)
        let arguments = TransformImageArguments(corners: LoomImageOptions(), imageSize: size, boundingSize: size, scale: 2)
        let image = try XCTUnwrap(ReactionIconFit.filling(icon).execute(arguments, icon.data)?.makeImage())
        XCTAssertEqual(image.width, 32)
        return try XCTUnwrap(ReactionIconFit.contentShare(image))
    }

    func testAnIconWithWideMarginsGrowsToTheOthers() throws {
        XCTAssertGreaterThan(try drawnShare(icon(share: 0.5)), 0.9)
    }

    func testAnIconThatFillsItsPictureStays() throws {
        for share in [CGFloat(0.75), 0.875, 1] { XCTAssertEqual(try drawnShare(icon(share: share)), share, accuracy: 0.04) }
    }

    func testAPreviewOfAnUnfinishedIconStays() throws {
        XCTAssertEqual(try drawnShare(icon(share: 0.5, complete: false)), 0.5, accuracy: 0.04)
    }
}
