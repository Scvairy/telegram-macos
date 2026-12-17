import Cocoa
import LoomUI
import TGUIKit

func timgramShowGalleryVideoMenu(_ menu: ContextMenu, loomView: LoomView?, anchorView: NSView, fallback: () -> NSEvent?) {
    guard let event = loomView?.pressTapEvent ?? NSApp.currentEvent ?? fallback() else { return }
    AppMenu.show(menu: menu, event: event, for: anchorView)
    guard let ownerLevel = anchorView.window?.level, let menuWindow = contextOnScreen(), menuWindow.level.rawValue <= ownerLevel.rawValue else { return }
    menuWindow.level = NSWindow.Level(rawValue: ownerLevel.rawValue + 1)
}
