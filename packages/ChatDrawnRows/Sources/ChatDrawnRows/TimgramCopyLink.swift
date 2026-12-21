import Foundation
import InputView
import InputTextView
import LoomUI
import LoomCore

public func timgramLinkCopyText(_ selected: NSAttributedString) -> String {
    if selected.length > 0,
       let link = selected.attribute(TextInputAttributes.textUrl, at: 0, effectiveRange: nil) as? TextInputTextUrlAttribute,
       !link.url.isEmpty {
        return link.url
    }
    return selected.string
}

public final class TimgramLinkPreviewItem: ContextMenuItem {
    public convenience init(url: String, handler: (() -> Void)?) {
        self.init(url, handler: handler, removeTail: false, overrideWidth: 300)
    }

    // TIMGRAM: Keep Markdown delimiters in URLs literal and use MenuRow's wrapped text.
    public override var rowFields: [String: Any] {
        ["title": title, "spans": Value.null]
    }
}
