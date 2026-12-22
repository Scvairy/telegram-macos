import Cocoa
import InputDataUI
import LoomUI

extension GalleryMenuPresentation {
    // TIMGRAM: menus open at pop-up level, below the full-screen video window at screen saver level.
    static func raiseMenu(above owner: NSWindow?) {
        guard let owner else { return }
        for window in NSApp.windows where window.isVisible && window.level.rawValue <= owner.level.rawValue && isMenu(window) {
            window.level = NSWindow.Level(rawValue: owner.level.rawValue + 1)
        }
    }

    private static func isMenu(_ window: NSWindow) -> Bool {
        window.contentView?.subviews.contains { $0.subviews.first?.identifier == LoomMenuPanel.identifier } == true
    }
}
