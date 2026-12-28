import AccountTestSupport
import Foundation
import LoomUI
import SwiftSignalKit
import TelegramCore
import XCTest
@testable import GalleryPlayer
@testable import GalleryUI

final class GalleryNativePlayerTests: XCTestCase {
    func testBothPlayersPublishBufferingAndLayOutTheirNativeView() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let account = try OfflineAccount.open(at: path.path).account
        let resource = LocalFileMediaResource(fileId: 1, size: 128)
        let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: 1), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "video/mp4", size: 128, attributes: [], alternativeRepresentations: [])
        let reference = FileMediaReference.standalone(media: file)
        let players: [UniversalVideoContentView] = [
            NativeMediaPlayer(account: account, reference: reference),
            NativeMediaPlayer(account: account, reference: reference, chunked: true, preventsCapture: true),
        ]
        for player in players {
            let buffering = expectation(description: "Buffering \(type(of: player))")
            let ranges = (player.bufferingStatus |> take(1)).start(next: { status in
                XCTAssertTrue(Thread.isMainThread)
                XCTAssertEqual(status?.1, 128)
                XCTAssertEqual(status?.0.ranges.isEmpty, true)
                buffering.fulfill()
            })
            wait(for: [buffering], timeout: 3)
            ranges.dispose()
            XCTAssertEqual(player.duration, 0)
            XCTAssertNil(player.videoQualityState())
            let video = SVideoView(frame: CGRect(x: 0, y: 0, width: 200, height: 140), mediaPlayer: player)
            video.layout()
            XCTAssertTrue(player.view.superview === video)
            XCTAssertEqual(player.view.frame, video.bounds)
            video.frame.size = CGSize(width: 320, height: 180)
            video.layout()
            XCTAssertEqual(player.view.frame, video.bounds)
            XCTAssertEqual(player.view.surface.bounds.size, video.bounds.size)
            video.setCurrentScrubblingState(.waitingForData, live: true)
            let preview = try XCTUnwrap(video.subviews.compactMap { $0 as? LoomPresentationHost }.first?.layer)
            for isInFullScreen in [true, false] {
                video.set(isInFullScreen: isInFullScreen)
                XCTAssertEqual(preview.contentsGravity, isInFullScreen ? .resizeAspect : .resize)
            }
            // The layers of subviews join the tree only when their window draws.
            let window = NSWindow(contentRect: video.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView?.addSubview(video)
            video.layer?.contents = try solidImage(.red)
            XCTAssertGreaterThan(try cornerRed(of: video), 200)
            video.set(isInFullScreen: true)
            XCTAssertEqual(try cornerRed(of: video), 0)
            video.replace(mediaPlayer: NativeMediaPlayer(postbox: postbox, reference: reference))
            XCTAssertEqual(try cornerRed(of: video), 0)
            video.replace(mediaPlayer: player)
            video.set(isInFullScreen: false)
            XCTAssertGreaterThan(try cornerRed(of: video), 200)
            video.rotation = GalleryVideoRotation(degrees: 90)
            XCTAssertEqual(player.view.frameCenterRotation, 90)
            XCTAssertEqual(player.view.surface.bounds.size, CGSize(width: 180, height: 101))
        }
        let settled = expectation(description: "Finished writing the temporary storage")
        let media = account.postbox.mediaBox
        let opening = combineLatest(account.postbox.transaction { _ in }, media.storageBox.totalSize(), media.cacheStorageBox.totalSize())
        let writes = (opening |> take(1)).start(completed: { settled.fulfill() })
        wait(for: [settled], timeout: 15)
        writes.dispose()
    }

    private func bitmap(_ width: Int, _ height: Int) throws -> CGContext {
        try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func solidImage(_ color: NSColor) throws -> CGImage {
        let context = try bitmap(4, 4)
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return try XCTUnwrap(context.makeImage())
    }

    private func cornerRed(of view: NSView) throws -> Int {
        view.window?.displayIfNeeded()
        let context = try bitmap(Int(view.bounds.width), Int(view.bounds.height))
        try XCTUnwrap(view.layer).render(in: context)
        let image = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        return Int((try XCTUnwrap(image.colorAt(x: 2, y: 2)).redComponent * 255).rounded())
    }
}
