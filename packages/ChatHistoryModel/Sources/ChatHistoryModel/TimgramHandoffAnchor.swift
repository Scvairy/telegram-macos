import Foundation
import Postbox
import SwiftSignalKit

public enum TimgramHandoffAnchor {
    private static let pending = Atomic<MessageIndex?>(value: nil)

    public static func setBottom(_ index: MessageIndex?) {
        _ = pending.swap(index)
        guard let index else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
            _ = pending.modify { $0 == index ? nil : $0 }
        }
    }

    public static func searchLocation(_ messageId: MessageId, string: String?, range: NSRange?) -> ChatHistoryInitialSearchLocation {
        if let index = pending.with({ $0 }), index.id == messageId {
            return .index(index, string, range)
        }
        return .id(messageId, string, range)
    }

    static func takeBottom(_ messageId: MessageId) -> Bool {
        var matches = false
        _ = pending.modify { current in
            if current?.id == messageId {
                matches = true
                return nil
            }
            return current
        }
        return matches
    }
}
