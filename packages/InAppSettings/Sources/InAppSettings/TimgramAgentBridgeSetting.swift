import Foundation

/// Timgram: lets AI agents on this Mac read chats, and send with a confirmation, through `TimgramAgentBridge`
/// (AIAssistantUI). Off until the user turns it on.
public enum TimgramAgentBridgeSetting {
    public static let didChangeEnabled = Notification.Name("TimgramAgentBridgeDidChangeEnabled")

    private static let enabledKey = "timgram.agentBridge.enabled"

    public static var isEnabled: Bool {
        return UserDefaults.standard.bool(forKey: enabledKey)
    }

    public static func setEnabled(_ value: Bool) {
        guard value != isEnabled else { return }
        UserDefaults.standard.set(value, forKey: enabledKey)
        NotificationCenter.default.post(name: didChangeEnabled, object: nil)
    }

    public static func observeEnabled(_ update: @escaping (Bool) -> Void) -> () -> Void {
        update(isEnabled)
        let observer = NotificationCenter.default.addObserver(forName: didChangeEnabled, object: nil, queue: .main) { _ in
            update(isEnabled)
        }
        return {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
