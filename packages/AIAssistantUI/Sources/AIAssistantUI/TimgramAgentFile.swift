import Darwin
import Foundation
import LocalAgent
import PlatformServices

struct TimgramAgentFile {
    let name: String
    let origin: String
    let bytes: Int
    let path: String
    let kind: TimgramAgentMediaKind

    static let limit = LocalAgentActionDispatcher.maxFileBytes
    static let staging = FileManager.default.temporaryDirectory.appendingPathComponent("timgram-agent-files", isDirectory: true)
    private static let keptFor: TimeInterval = 24 * 60 * 60

    static func newFolder() throws -> URL {
        let manager = FileManager.default
        for old in (try? manager.contentsOfDirectory(at: staging, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            if let created = (try? old.resourceValues(forKeys: [.creationDateKey]))?.creationDate, Date().timeIntervalSince(created) > keptFor {
                try? manager.removeItem(at: old)
            }
        }
        let folder = staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder
    }

    static func ownFolders(account basePath: String) -> [URL] {
        var root = URL(fileURLWithPath: basePath)
        let parts = root.pathComponents
        if let index = parts.firstIndex(of: "Group Containers"), index + 1 < parts.count {
            root = URL(fileURLWithPath: NSString.path(withComponents: Array(parts[0 ... index + 1])))
        }
        return [root, URL(fileURLWithPath: TimgramAgentBridge.defaultSocketPath).deletingLastPathComponent(), LocalAgentPermissions.defaultURL.deletingLastPathComponent(), staging]
    }

    static func stage(_ value: Any?, as asked: String?, refusing folders: [URL], in folder: URL) -> Result<TimgramAgentFile, LocalAgentActionError> {
        guard let path = value as? String, path.hasPrefix("/"), !path.contains("\0"), path.utf8.count <= Int(PATH_MAX) else {
            return .failure(.invalid("path must be the absolute path of a file on this Mac"))
        }
        let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let descriptor = Darwin.open(source.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return .failure(.invalid("Timgram can't read a file at \(path)")) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return .failure(.invalid("\(path) isn't a regular file")) }
        guard info.st_size > 0 else { return .failure(.invalid("\(path) is empty")) }
        guard info.st_size <= limit else { return .failure(.invalid("files are at most 40 MB")) }
        guard !isInside(source, folders), identity(source) == Identity(info) else {
            return .failure(.invalid("Timgram doesn't send files from its own data folders"))
        }
        guard let data = read(handle), !data.isEmpty, data.count <= limit else { return .failure(.failed("\(path) couldn't be read")) }
        let name = cleanName(source.lastPathComponent)
        return kind(asked, name: name, data: data).flatMap { kind in
            let copy = folder.appendingPathComponent(UUID().uuidString, isDirectory: true).appendingPathComponent(name)
            do {
                try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try data.write(to: copy)
            } catch {
                return .failure(.failed("Timgram couldn't copy \(name)"))
            }
            let origin = TimgramAgentSending.line((source.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
            let file = TimgramAgentFile(name: name, origin: origin, bytes: data.count, path: copy.path, kind: kind)
            return (kind == .videoNote ? file.videoNoteProblem : nil).map { .failure(.invalid($0)) } ?? .success(file)
        }
    }

    static func kind(_ asked: String?, name: String, data: Data) -> Result<TimgramAgentMediaKind, LocalAgentActionError> {
        let type = (name as NSString).pathExtension.lowercased()
        let natural: TimgramAgentMediaKind
        switch LocalAgentFile.kind(for: name) {
        case .photo: natural = type == "gif" ? .gif : type == "webp" ? .sticker : .photo
        case .video: natural = .video
        case .audio: natural = .audio
        default: natural = .document
        }
        guard let asked else { return .success(natural) }
        guard let kind = TimgramAgentMediaKind(rawValue: asked) else {
            return .failure(.invalid("as must be document, photo, video, gif, sticker, voice, video_note or audio"))
        }
        switch kind {
        case .document, natural: return .success(kind)
        case .gif where natural == .video: return .success(kind)
        case .videoNote where type == "mp4": return .success(kind)
        case .voice:
            let isOpus = data.starts(with: Data("OggS".utf8)) && data.prefix(64).range(of: Data("OpusHead".utf8)) != nil
            return isOpus ? .success(kind) : .failure(.invalid("a voice message must be an Ogg file with Opus sound, for example from ffmpeg -i in.m4a -c:a libopus out.ogg"))
        default: return .failure(.invalid("\(name) can't be sent as \(asked)"))
        }
    }

    private var videoNoteProblem: String? {
        guard let video = Platform.current.mediaFiles?.video(path: path) else { return "\(name) isn't a video" }
        guard abs(video.size.width - video.size.height) < 1, video.size.width <= 640 else { return "a video message must be square, at most 640 by 640" }
        return video.duration <= 60.5 ? nil : "a video message is at most a minute long"
    }

    private struct Identity: Hashable {
        let device: dev_t
        let file: ino_t

        init(_ info: stat) {
            (device, file) = (info.st_dev, info.st_ino)
        }
    }

    private static func identity(_ url: URL) -> Identity? {
        var info = stat()
        return stat(url.path, &info) == 0 ? Identity(info) : nil
    }

    private static func isInside(_ file: URL, _ folders: [URL]) -> Bool {
        let refused = Set(folders.compactMap(identity))
        var current = file
        while current.path != "/" {
            current = current.deletingLastPathComponent()
            if let found = identity(current), refused.contains(found) { return true }
        }
        return false
    }

    private static func read(_ handle: FileHandle) -> Data? {
        guard #available(macOS 10.15.4, *) else { return handle.readData(ofLength: limit + 1) }
        return (try? handle.read(upToCount: limit + 1)) ?? nil
    }

    private static func cleanName(_ name: String) -> String {
        let clean = TimgramAgentSending.line(name, limit: Int.max).replacingOccurrences(of: ":", with: "")
        guard clean.count > 120 else { return clean.isEmpty ? "file" : clean }
        let type = (clean as NSString).pathExtension
        return type.isEmpty || type.count > 12 ? String(clean.prefix(120)) : clean.prefix(119 - type.count) + "." + type
    }
}
