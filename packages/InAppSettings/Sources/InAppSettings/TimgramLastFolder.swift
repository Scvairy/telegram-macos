import Foundation

public enum TimgramLastFolder {
    public static let didChangeEnabled = Notification.Name("TimgramLastFolderDidChangeEnabled")

    private static let enabledKey = "timgram.folders.rememberLast"
    private static func folderKey(_ accountId: Int64) -> String {
        return "timgram.folders.last.\(accountId)"
    }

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

    public static func save(_ folderId: Int32, accountId: Int64) {
        guard isEnabled else { return }
        UserDefaults.standard.set(Int(folderId), forKey: folderKey(accountId))
    }

    public static func savedFolderId(accountId: Int64) -> Int32? {
        guard isEnabled, let value = UserDefaults.standard.object(forKey: folderKey(accountId)) as? Int else {
            return nil
        }
        return Int32(truncatingIfNeeded: value)
    }
}
