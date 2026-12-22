import AppKit
import ChatHistoryModel
import InputDataUI
import InputTextView
import InputView
import LoomAppKit
import PlatformMac
@_spi(LoomTools) import LoomUI
import Postbox
import TelegramCore
import TelegramTheme
import XCTest
@testable import ChatUI

private final class PointerWindow: Window {
    var pointer = NSPoint.zero
    override var mouseLocationOutsideOfEventStream: NSPoint { pointer }
}

private final class PrivatePasteboardPlatform: PlatformServicing {
    private let base: PlatformServicing
    let pasteboard: PlatformPasteboard

    init(_ base: PlatformServicing) {
        self.base = base
        pasteboard = NSPasteboard.withUniqueName().platformPasteboard
    }

    var workspace: PlatformWorkspace { base.workspace }
    var accessibility: PlatformAccessibility { base.accessibility }
    var screens: PlatformScreens { base.screens }
    var cursor: PlatformCursor { base.cursor }
    var haptics: PlatformHaptics { base.haptics }
    var sounds: PlatformSounds { base.sounds }
    var notifications: PlatformNotifications { base.notifications }
    var filePanels: PlatformFilePanels { base.filePanels }
    var sharing: PlatformSharing { base.sharing }
    var application: PlatformApplication { base.application }
    var input: PlatformInput { base.input }
    var glass: PlatformGlassFactory { base.glass }
    var mapSnapshots: PlatformMapSnapshots { base.mapSnapshots }
    var mediaControls: PlatformMediaControls { base.mediaControls }
    var location: PlatformLocation { base.location }
    var userVerification: PlatformUserVerification { base.userVerification }
    var fonts: PlatformFonts { base.fonts }
    var compositor: PlatformCompositor { base.compositor }
    func isolatedService(_ helper: IsolatedHelper) -> IsolatedService { base.isolatedService(helper) }
    func pasteboard(named name: String) -> PlatformPasteboard { base.pasteboard(named: name) }
}

extension ChatHistoryMediaModeTests {
    private enum Gesture: CaseIterable { case drag, double, triple }

    private func selectAndCopy(_ message: (Peer) throws -> Message, gesture: Gesture, redraws: Bool, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        applyMacEnglishStrings()
        var copied = ""
        try cardContext { context, peer, interaction in
            let frame = CGRect(x: 0, y: 0, width: 460, height: 400)
            let window = PointerWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            context.playbackWindow = window
            defer { selectManager.removeAll(); context.playbackWindow = nil; window.close() }
            let model = try ChatLoomHistoryModel(frame: XCTUnwrap(window.contentView).bounds)
            let host = try XCTUnwrap(ChatLoomHistoryListHost(model: model, context: interaction.context, environment: LoomUIEnvironment { LoomUIContext(theme: .light, localize: { $0 }) }, bubbleShape: .direct))
            window.contentView?.addSubview(model.container)
            let item = try XCTUnwrap(ChatCompactTextItem(frame.size, entry: cardEntry(message(peer)), interaction: interaction, presentation: theme, channelCommentButton: false))
            _ = item.makeSize(frame.width)
            model.merge(with: ChatHistoryTransition(deleted: [], inserted: [(0, item)], updated: [], state: .down(false)))
            let view = try XCTUnwrap(host.list.loomView)
            view.updateNow()
            let selection = ChatSelectText(source: host)
            selection.initializeHandlers(for: window, chatInteraction: interaction)
            defer { selection.removeHandlers(for: window) }

            let key = try XCTUnwrap(host.list.drawnKey(for: item))
            let target = try XCTUnwrap(host.list.drawnTarget(for: item))
            let text = try XCTUnwrap(target.selectables.last)
            let rect = target.rootRect(text.frame)
            let start = view.convert(CGPoint(x: rect.minX + 4, y: rect.minY + 8), to: nil)
            let end = view.convert(CGPoint(x: rect.maxX - 4, y: rect.minY + 8), to: nil)
            func send(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int) throws {
                window.pointer = point
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)))
            }
            switch gesture {
            case .drag:
                try send(.leftMouseDown, start, clicks: 1)
                for step in 1 ... 4 {
                    try send(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * CGFloat(step) / 4, y: start.y), clicks: 1)
                }
                try send(.leftMouseUp, end, clicks: 1)
            case .double, .triple:
                for click in 1 ... (gesture == .double ? 2 : 3) {
                    try send(.leftMouseDown, start, clicks: click)
                    try send(.leftMouseUp, start, clicks: click)
                }
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            if redraws {
                item.redraw()
                view.updateNow()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            let highlighted = host.list.drawnTarget(for: item)?.selectables.filter { $0.layout.hasSelectText }.map { $0.layout.selectedRange.range } ?? []
            XCTAssertTrue(window.firstResponder === selectManager, "\(gesture)", file: file, line: line)
            let expected = selectManager.renderSelectedText(copying: true)?.text ?? ""
            let platform = Platform.current
            let isolated = PrivatePasteboardPlatform(platform)
            Platform.install(isolated)
            defer { Platform.install(platform) }
            window.copyFromFirstResponder(self)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            copied = isolated.pasteboard.string(forType: .string) ?? ""
            XCTAssertEqual(copied, expected, "\(gesture) \(redraws)", file: file, line: line)
        }
        return copied
    }

    func testSelectedChannelPostWithLinkIsWhatCopyReceives() throws {
        let text = "Read CONTRIBUTING.md.\n\n2. Pick a task"
        let link = (text as NSString).range(of: "CONTRIBUTING.md")
        for redraws in [false, true] {
            for gesture in Gesture.allCases {
                let copied = try selectAndCopy({
                    self.plainTextMessage(chat: $0, text: text).withUpdatedAttributes([TextEntitiesMessageAttribute(entities: [
                        MessageTextEntity(range: link.location ..< NSMaxRange(link), type: .TextUrl(url: "https://example.org/CONTRIBUTING.md"))])])
                }, gesture: gesture, redraws: redraws)
                XCTAssertFalse(copied.isEmpty, "\(gesture) \(redraws)")
            }
        }
    }

    func testRelaidRowDoesNotKeepAHighlightCopyCannotSee() throws {
        applyMacEnglishStrings()
        try cardContext { _, peer, interaction in
            let item = try XCTUnwrap(ChatCompactTextItem(CGSize(width: 460, height: 400), entry: cardEntry(plainTextMessage(chat: peer, text: "1. Read CONTRIBUTING.md and then pick a task from the list of tasks for contributors.\n2. Pick")),
                                                         interaction: interaction, presentation: theme, channelCommentButton: false))
            defer { selectManager.removeAll() }
            _ = item.makeSize(460)
            func body() throws -> ChatHostSelectableText { try XCTUnwrap(Mirror(reflecting: item).descendant("body") as? ChatHostSelectableText) }
            let range = NSRange(location: 3, length: 20)
            try body().selectedRange.range = range
            try selectManager.add(range: range, layout: body(), header: nil, stableId: item.stableId, index: 0)
            _ = item.makeSize(300)
            XCTAssertEqual(try body().selectedRange.range, range)
            selectManager.removeAll()
            XCTAssertFalse(try body().hasSelectText)
        }
    }

    func testCopyJoinsTheSelectedTextWithoutAPlan() throws {
        let (text, copy) = SelectManager.joined(["Read this", nil, "", "then that"], copies: [
            ChatTextCopy(text: "Read this", attributes: [.bold(0 ..< 4)]), nil, nil, ChatTextCopy(text: "then that", attributes: [.bold(5 ..< 9)])])
        XCTAssertEqual(text, "Read this\nthen that")
        XCTAssertEqual(copy?.text, text)
        XCTAssertEqual(copy?.attributes, [.bold(0 ..< 4), .bold(15 ..< 19)])
    }

    func testSelectedHistoryTextIsWhatCopyReceives() throws {
        let numbered = "1. Read CONTRIBUTING.md."
        for redraws in [false, true] {
            for gesture in Gesture.allCases {
                let plain = try selectAndCopy({ self.plainTextMessage(chat: $0, text: numbered) }, gesture: gesture, redraws: redraws)
                XCTAssertFalse(plain.isEmpty, "plain \(gesture) \(redraws)")
                let rich = try selectAndCopy({
                    self.plainTextMessage(chat: $0, text: "").withUpdatedAttributes([RichTextMessageAttribute(instantPage: InstantPage(
                        blocks: [.paragraph(.plain("Steps")), .list(items: [.text(.plain("Read CONTRIBUTING.md."), nil, nil)], ordered: true)],
                        media: [:], isComplete: true, rtl: false, url: "", views: nil), fullInstantPage: nil)])
                }, gesture: gesture, redraws: redraws)
                XCTAssertFalse(rich.isEmpty, "rich \(gesture) \(redraws)")
            }
        }
    }
}
