import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomTelegram
@testable import LoomUI

final class TimgramInlinePhotosTests: XCTestCase {
    private static let loom: URL = {
        if let path = ProcessInfo.processInfo.environment["TIMGRAM_CHAT_LOOM"] { return URL(fileURLWithPath: path) }
        var directory = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { directory.deleteLastPathComponent() }
        return directory.appendingPathComponent("ChatUI/Sources/ChatUI/Loom")
    }()

    private func rows(_ count: Int, columns: Int, revision: Int) -> Value {
        .list((0..<count).map { row in
            ["id": .string("\(row)"), "kind": "mediaRow", "title": "", "detail": "", "gridWidth": .double(Double(columns * 100 + 30)), "gridScale": 2, "columns": .null,
             "cells": .list((0..<columns).map { cell in
                ["revision": .string("\(revision * 100_000 + row * columns + cell)"), "width": 106, "height": 100, "gif": false, "stickerText": .null, "hasSet": false, "sticker": .null]
             })]
        })
    }

    func testPhotoResultsStayResponsiveWhileTypingScrollingAndPaging() throws {
        let libraries = LoomTelegramLibraries.registry()
        let source = try String(contentsOf: Self.loom.appendingPathComponent("chat.inputcontext.loom"), encoding: .utf8)
        let document = try LoomCompiler.compile(source, prelude: LoomPrelude.telegram, libraries: libraries, trust: .app, modules: LoomScreenBuild.moduleFiles(root: Self.loom))
        var context = LoomUIContext(theme: .light, localize: { $0 })
        context.libraries = libraries
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = LoomView(document: document, context: context, frame: NSRect(x: 0, y: 0, width: 660, height: 800), trust: .app)
        view.keepsLayoutOnResize = true
        view.runtime.rowHeightHint = { _, value in
            guard case let .record(row) = value else { return nil }
            return row["height"]?.asDouble.map { CGFloat($0) }
        }
        var scrolls = 0
        view.onScroll = { _ in scrolls += 1 }
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 660, height: 800))
        window.contentView = container
        container.addSubview(view)

        func place() {
            view.runtime.handle("place", [[0, 0, 660, 800], [0, 750, 660, 50], .null, .null, true, 0.4, "spring"])
        }
        func timed(_ name: String, _ work: () -> Void) {
            let start = ProcessInfo.processInfo.systemUptime
            work()
            view.updateNow()
            let time = ProcessInfo.processInfo.systemUptime - start
            print("TIMGRAM \(name) \(Int(time * 1000)) ms")
            XCTAssertLessThan(time, 0.5, name)
        }
        for query in 0..<4 {
            timed("query \(query)") {
                place()
                _ = view.runtime.handle("update", [rows(9, columns: 6, revision: query), "inline", -1, true, "@pic cat"])
            }
            if view.runtime.value(of: "pendingTop")?.isTruthy == true { timed("placed") { _ = view.runtime.handle("placed", []) } }
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        for page in 2...12 {
            timed("page \(page)") {
                place()
                _ = view.runtime.handle("update", [rows(9 * page, columns: 6, revision: 3), "inline", -1, false, "@pic cat"])
            }
            guard let scroll = view.firstScroll() else { return XCTFail("no scroll") }
            timed("scroll \(page)") {
                for step in 1...20 {
                    view.scroll(scroll, toOffset: CGFloat(Double(page - 1) * 900 * Double(step) / 20), animated: false)
                    view.updateNow()
                }
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        let settled = scrolls
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(scrolls, settled, "the list keeps scrolling on its own")
    }
}
