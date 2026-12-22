import AppKit
import ColorPalette
import InputDataUI
import LoomUI
import TelegramTheme
import LoomAppKit

enum GalleryMenuPresentation {
    static func run(in view: LoomView, event: NSEvent, anchor: NSView, betterInside: Bool = false, _ body: () -> Void) {
        run(in: view, options: LoomMenuOptions(event: event, anchor: anchor, betterInside: betterInside), body)
    }

    static func run(in view: LoomView, options: LoomMenuOptions, _ body: () -> Void) {
        var options = options
        options.presentation = darkPalette
        options.context = InputDataUIHooks.shared.loomEnvironment(theme.withUpdatedColors(darkPalette))?.context
        view.withMenu(options, body)
        raiseMenu(above: view.window)
    }

    static func runInAppTheme(in view: LoomView, event: NSEvent, anchor: NSView, _ body: () -> Void) {
        var options = LoomMenuOptions(event: event, anchor: anchor)
        options.presentation = theme.colors
        options.context = InputDataUIHooks.shared.loomEnvironment(theme)?.context
        view.withMenu(options, body)
        raiseMenu(above: view.window)
    }

    // TIMGRAM: menus open at pop-up level, below the full-screen video window at screen saver level.
    private static func raiseMenu(above owner: NSWindow?) {
        guard let owner else { return }
        for window in NSApp.windows where window.isVisible && window.level.rawValue <= owner.level.rawValue && isMenu(window) {
            window.level = NSWindow.Level(rawValue: owner.level.rawValue + 1)
        }
    }

    private static func isMenu(_ window: NSWindow) -> Bool {
        window.contentView?.subviews.contains { $0.subviews.first?.identifier == LoomMenuPanel.identifier } == true
    }

    static func event(at anchor: NSView) -> NSEvent? {
        if let current = Platform.current.input.nativeEvent, current.window === anchor.window {
            return current
        }
        guard let window = anchor.window else { return nil }
        return NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: anchor.convert(NSPoint(x: anchor.bounds.midX, y: anchor.bounds.midY), to: nil),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )
    }
}
