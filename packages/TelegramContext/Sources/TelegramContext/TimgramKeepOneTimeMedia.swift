import Foundation
import TelegramCore

/// Timgram: media that opens once or for a limited time stays in its chat and on the disk after it was opened, here or
/// on another device. On unless switched off: a cleanup run before the owner sees the switch can't be undone.
public enum TimgramKeepOneTimeMedia {
    public static let didChangeEnabled = Notification.Name("TimgramKeepOneTimeMediaDidChangeEnabled")

    private static let enabledKey = "timgram.chats.keepOneTimeMedia"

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

    /// Call before an account opens.
    public static func register() {
        GGUpdateHooks.keepsOpenedMedia.register({ isEnabled })
    }
}
