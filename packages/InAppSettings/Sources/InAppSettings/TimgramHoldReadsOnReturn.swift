import Foundation

/// Timgram: a chat on screen when the app is left (another app activated, the window hidden, closed or minimized)
/// marks nothing read on return until the user clicks Mark as Read in its header (`TimgramReadHold` in ChatUI).
public enum TimgramHoldReadsOnReturn {
    public static let didChangeEnabled = Notification.Name("TimgramHoldReadsOnReturnDidChangeEnabled")

    private static let enabledKey = "timgram.chats.holdReadsOnReturn"

    public static var isEnabled: Bool {
        return UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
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
