import Foundation

public final class ApiEnvironment {
    public static var apiId:Int32 {
        guard let value = (Bundle.main.object(forInfoDictionaryKey: "TimgramApiId") as? String).flatMap(Int32.init), value != 0 else {
            fatalError("TimgramApiId is missing: copy Telegram-Mac/Secrets.example.xcconfig to Telegram-Mac/Secrets.xcconfig and fill it in")
        }
        return value
    }
    public static var apiHash:String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "TimgramApiHash") as? String, !value.isEmpty, !value.hasPrefix("$(") else {
            fatalError("TimgramApiHash is missing: copy Telegram-Mac/Secrets.example.xcconfig to Telegram-Mac/Secrets.xcconfig and fill it in")
        }
        return value
    }
    
    public static var bundleId: String {
        return "me.scvairy.Timgram.macos"
    }
    public static var teamId: String {
        return "BELQ2VF8T9"
    }
    
    
    
    private static let groupContainerLock = NSLock()
    private static var resolvedGroupContainer: URL?

    public static var containerURL: URL? {
        let containerUrl = legacyContainerURL?.appendingPathComponent(prefix)
        if let containerUrl = containerUrl {
            try? FileManager.default.createDirectory(at: containerUrl, withIntermediateDirectories: true, attributes: nil)
            return containerUrl
        }
        return nil
    }
    
    public static func migrate() {
        if isolatedTestProfile != nil {
            return
        }
        if let containerURL = containerURL, let legacy = legacyContainerURL, let sequence = FileManager.default.enumerator(atPath: legacy.path) {
            let contents = try? FileManager.default.contentsOfDirectory(at: containerURL, includingPropertiesForKeys: nil, options: [])
            if let contents = contents, !contents.isEmpty {
                return
            }
            for value in sequence {
                if let value = value as? String {
                    // TIMGRAM: profile locks belong to the group, outside migrated data.
                    if value.hasPrefix(".timgram-profile-") { continue }
                    if !prefixList.contains(value) && !value.hasPrefix("debug-") {
                        try? FileManager.default.moveItem(at: legacy.appendingPathComponent(value), to: containerURL.appendingPathComponent(value))
                    }
                }
            }
        }
    }
    
    public static var legacyContainerURL: URL? {
        groupContainerLock.lock()
        defer { groupContainerLock.unlock() }
        if resolvedGroupContainer == nil {
            #if canImport(Darwin)
            resolvedGroupContainer = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            #else
            resolvedGroupContainer = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent(group, isDirectory: true)
            #endif
        }
        return resolvedGroupContainer
    }
    
    public static var group: String {
        return teamId + "." + bundleId
    }
    
    public static func appData(certificateDigest: String?) -> Data {
        let dict:[String: String] = ["bundleId": bundleId, "data": certificateDigest ?? ""]
        return try! JSONSerialization.data(withJSONObject: dict, options: [])
    }
    public static var language: String {
        return "macos"
    }
    
    public static var isolatedTestProfile: String? {
        guard Configuration.value(for: .source) == "DEBUG", let value = ProcessInfo.processInfo.environment["TG_ISOLATED_PROFILE"], !value.isEmpty, value.count <= 32 else {
            return nil
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        guard value.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return nil
        }
        return value
    }

    public static func removeFreshLoginFolders() {
        guard isolatedTestProfile == nil, let legacy = legacyContainerURL else {
            return
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: legacy.path)) ?? []
        for name in names where name.hasPrefix("debug-fresh") {
            try? FileManager.default.removeItem(at: legacy.appendingPathComponent(name))
        }
    }

    public static var keychainScope: String? {
        let prefix = ApiEnvironment.prefix
        return prefix == "debug" || prefix.hasPrefix("debug-") ? prefix : nil
    }

    public static var prefixList:[String] {
        return ["debug", "stable", "appstore", "beta"]
    }
    
    public static var prefix: String {
        var prefix: String = ""
        switch Configuration.value(for: .source) {
        case "DEBUG":
            if let profile = isolatedTestProfile {
                prefix = "debug-" + profile
            } else {
                prefix = "debug"
            }
        case "STABLE":
            prefix = "stable"
        case "APP_STORE":
            prefix = "appstore"
        default:
            prefix = "beta"
        }
        return prefix
    }
    
    public static var version: String {
        var suffix: String = ""
        
        suffix = Configuration.value(for: .source) ?? "DEBUG"
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? ""
        return "\(shortVersion) \(suffix)"
    }
    
}



