import Foundation
import InputDataUI
import XCTest
import LoomCore
import LoomUI
@testable import ChatListUI

final class PeerListOverlayTests: XCTestCase {
    private func overlay(_ name: String) throws -> LoomView {
        let document = try LoomScreenSource.bundled(id: name, bundle: .module).bundledDocument()
        let view = LoomView(document: document, frame: CGRect(x: 0, y: 0, width: 320, height: 400), trust: .app, rendersInitially: false)
        view.passesThroughUnpainted = true
        view.backgroundToken = "clear"
        view.userInterfaceLayoutDirection = .leftToRight
        return view
    }

    func testHeaderPassesThroughWindowDragSearchSeparatorAndChatRows() throws {
        let view = try overlay("chatlist.header")
        view.runtime.handle("configure", [.record(["mode": "plain", "search": false, "servers": true, "apps": true, "skin": true])])
        view.runtime.set("metrics", .record([
            "width": 320, "height": 400, "buttons": 72, "sidebar": 0, "header": 72, "left": 72, "scale": 2
        ]))
        view.runtime.set("bottom", .record(["button": [246, 262, 64, 64]]))
        view.updateNow()
        for (x, y) in [(20, 25), (149, 24), (80, 65), (100, 89), (120, 220)] {
            XCTAssertFalse(view.takesClick(at: CGPoint(x: x, y: y)), "unexpected hit at \(x), \(y)")
        }
        for (x, y) in [(15, 60), (250, 20), (290, 20), (290, 60), (250, 268), (278, 294)] {
            XCTAssertTrue(view.takesClick(at: CGPoint(x: x, y: y)), "missing hit at \(x), \(y)")
        }
        let top = try XCTUnwrap(view.hitID(at: CGPoint(x: 278, y: 294)) { _ in true })
        XCTAssertTrue(top == "scroll-up" && view.visualStyle(ofElement: top)?.swallowsScroll == false)
        view.userInterfaceLayoutDirection = .rightToLeft
        view.updateNow()
        XCTAssertTrue(view.takesClick(at: CGPoint(x: 20, y: 25)))
        XCTAssertTrue(view.takesClick(at: CGPoint(x: 35, y: 298)))
        XCTAssertFalse(view.takesClick(at: CGPoint(x: 70, y: 65)))
        XCTAssertFalse(view.takesClick(at: CGPoint(x: 278, y: 294)))
        view.runtime.handle("configure", [.record(["mode": "plain", "search": true])])
        view.updateNow()
        let searchingTop = try XCTUnwrap(view.hitID(at: CGPoint(x: 35, y: 298)) { _ in true })
        XCTAssertTrue(searchingTop == "scroll-up" && view.visualStyle(ofElement: searchingTop)?.swallowsScroll == true)
    }

    func testForumTitleTakesClicksAndDragsOverTheCollapsedStories() throws {
        let document = try LoomScreenSource.bundled(id: "chatlist.header", bundle: .module).bundledDocument()
        let stories = NSView(frame: .zero)
        let view = LoomView(document: document, frame: CGRect(x: 0, y: 0, width: 445, height: 400), media: { element, _ in
            element.style.image == "chatlist.header.stories" ? LoomHostedControl(stories, opacity: true) : nil
        }, trust: .app, rendersInitially: false)
        view.passesThroughUnpainted = true
        view.backgroundToken = "clear"
        view.userInterfaceLayoutDirection = .leftToRight
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        defer { window.close() }
        var events: [String] = []
        view.onEmit = { name, _ in events.append(name) }
        view.runtime.handle("configure", [.record(["mode": "plain", "short": true, "single": true, "forumPeer": true, "otherStories": true])])
        view.runtime.set("metrics", .record([
            "width": 445, "height": 400, "buttons": 0, "sidebar": 0, "header": 0, "left": 0, "scale": 2
        ]))
        view.runtime.set("facts", .record(["forum": true, "retina": true]))
        view.runtime.set("forum", .record(["title": "Lab Forum", "status": "3 members", "controlsInset": 0]))
        view.runtime.set("title", .record(["text": "Chats", "status": false, "statusKey": "", "statusWidth": 0, "statusHeight": 0]))
        view.runtime.set("stories", .record(["shown": true, "count": 3, "progress": 0, "height": 30, "offset": 0]))
        view.runtime.set("swipe", 0)
        view.updateNow()
        let title = CGPoint(x: 222, y: 20)
        XCTAssertTrue(view.hitTest(view.convert(title, to: view.superview)) === view)
        XCTAssertEqual(view.interactiveElement(at: CGPoint(x: 25, y: 25))?.style.id, "header-back")
        func send(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        view.mouseDown(with: try send(.leftMouseDown, title))
        view.mouseUp(with: try send(.leftMouseUp, title))
        XCTAssertEqual(events, ["profile"])
        view.mouseDown(with: try send(.leftMouseDown, title))
        view.mouseDragged(with: try send(.leftMouseDragged, CGPoint(x: 240, y: 24)))
        view.mouseDragged(with: try send(.leftMouseDragged, CGPoint(x: 260, y: 28)))
        view.mouseUp(with: try send(.leftMouseUp, CGPoint(x: 260, y: 28)))
        XCTAssertEqual(events, ["profile", "dragWindow"])
    }

    func testForumSeparatorDoesNotInterceptRows() throws {
        let view = try overlay("chatlist.header")
        view.runtime.handle("configure", [.record(["mode": "forum", "full": false])])
        view.runtime.set("metrics", .record([
            "width": 320, "height": 400, "buttons": 0, "sidebar": 0, "header": 0, "left": 0, "scale": 2
        ]))
        view.updateNow()
        XCTAssertFalse(view.takesClick(at: CGPoint(x: 0.5, y: 200)))
    }

    func testSearchFadeSurvivesFoldingTheListIntoPagesAndBack() throws {
        TestTheme.scaledOnce
        let host = PeerListPane()
        let page = try XCTUnwrap(LoomScreens.controller("chatlist.pane", environment: LoomUIEnvironment { LoomUIContext(theme: .light, localize: { $0 }) }, state: ["contacts": false, "navigation": .null], native: ["pane": host]) as? LoomScreenController)
        page.loadViewIfNeeded(CGRect(x: 0, y: 0, width: 320, height: 400))
        let root = try XCTUnwrap(page.loomView)
        let list = try overlay("chatlist.header")
        host.listOverlay = LoomHostedControl(list, opacity: true)
        root.handle("metrics", [90, 400, 320, 50, 90])
        let search = try overlay("chatlist.header")
        host.presentSearch(LoomHostedControl(search, opacity: true), animated: true)
        root.updateNow()
        XCTAssertTrue(list.isDescendant(of: root))
        let pages = try overlay("chatlist.header")
        pages.addSubview(list)
        host.listOverlay = LoomHostedControl(pages, opacity: true)
        root.updateNow()
        XCTAssertTrue(list.superview === pages && list.layer?.opacity == 1)
        XCTAssertTrue(pages.isDescendant(of: root))
        XCTAssertEqual(root.runtime.value(of: "opacity"), .int(0))
        host.listOverlay = LoomHostedControl(list, opacity: true)
        host.closeSearch(animated: false)
        root.updateNow()
        XCTAssertNil(pages.superview)
        XCTAssertTrue(list.isDescendant(of: root))
        XCTAssertEqual(root.runtime.value(of: "opacity"), .int(1))
    }

    func testDockReleasesHitsDuringDismissal() throws {
        let view = try overlay("chatlist.dock")
        view.updateNow()
        view.handle("place", [.record([
            "showDownloads": true, "showUndo": true, "downloads": [20, 208, 280, 30], "downloadsExit": [20, 300, 280, 30],
            "undo": [12, 152, 296, 44], "undoExit": [12, 300, 296, 44]
        ]), 0.2])
        XCTAssertTrue(view.takesClick(at: CGPoint(x: 125, y: 220)))
        XCTAssertTrue(view.takesClick(at: CGPoint(x: 270, y: 180)))
        XCTAssertFalse(view.takesClick(at: CGPoint(x: 30, y: 115)))
        XCTAssertFalse(view.takesClick(at: CGPoint(x: 40, y: 240)))
        XCTAssertFalse(view.takesClick(at: CGPoint(x: 120, y: 300)))
        view.handle("place", [.record(["showDownloads": false, "showUndo": false]), 0.2])
        XCTAssertFalse(view.takesClick(at: CGPoint(x: 270, y: 180)))
        XCTAssertFalse(view.takesClick(at: CGPoint(x: 125, y: 220)))
    }
}
