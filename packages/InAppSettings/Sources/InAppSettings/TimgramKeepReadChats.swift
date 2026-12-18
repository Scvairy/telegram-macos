import Foundation

/// Timgram: a folder that hides read chats keeps a chat read in it until the user switches folders
/// (`ChatListKeptReadPeers`). Read when a folder's list is built, so a change applies from the next folder switch.
public enum TimgramKeepReadChats {
    public static let didChangeEnabled = Notification.Name("TimgramKeepReadChatsDidChangeEnabled")

    private static let enabledKey = "timgram.folders.keepReadChats"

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
