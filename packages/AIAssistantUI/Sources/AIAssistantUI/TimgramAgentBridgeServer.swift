import Darwin
import Foundation
import InAppSettings

/// Timgram: one JSON object per connection, ended by a newline, answered the same way. The folder and the socket are
/// open to this user only.
final class TimgramAgentBridgeServer {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    /// Dictator's package drops the parameters of a longer call from its question, and with them the caller.
    static let requestLimit = 48 * 1024

    private let socketPath: String
    private let handler: ([String: Any], TimgramAgentProgram?) -> [String: Any]
    private let queue = DispatchQueue(label: "timgram.agent-bridge", qos: .userInitiated, attributes: .concurrent)
    private var source: DispatchSourceRead?

    init(socketPath: String, handler: @escaping ([String: Any], TimgramAgentProgram?) -> [String: Any]) {
        self.socketPath = socketPath
        self.handler = handler
    }

    deinit {
        stop()
    }

    func start() throws {
        guard source == nil else { return }
        guard var address = TimgramAgentBridgeServer.address(socketPath) else {
            throw Failure(description: "bad socket path \(socketPath)")
        }
        let folder = (socketPath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard chmod(folder, 0o700) == 0 else { throw posixFailure("chmod") }
        guard !TimgramAgentBridgeServer.isServed(socketPath) else {
            throw Failure(description: "another Timgram already serves \(socketPath)")
        }
        unlink(socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw posixFailure("socket") }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(socketPath, 0o600) == 0, listen(fd, 8) == 0 else {
            let failure = posixFailure("bind")
            close(fd)
            throw failure
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.accept(on: fd) }
        source.setCancelHandler { close(fd) }
        self.source = source
        source.resume()
    }

    func stop() {
        guard let source else { return }
        source.cancel()
        self.source = nil
        unlink(socketPath)
    }

    private func accept(on listener: Int32) {
        while true {
            let client = Darwin.accept(listener, nil, nil)
            guard client >= 0 else { return }
            var user = uid_t(0), group = gid_t(0)
            guard getpeereid(client, &user, &group) == 0, user == getuid() else {
                close(client)
                continue
            }
            let handler = self.handler
            queue.async {
                autoreleasepool { TimgramAgentBridgeServer.serve(client, handler: handler) }
            }
        }
    }

    private static func serve(_ client: Int32, handler: ([String: Any], TimgramAgentProgram?) -> [String: Any]) {
        defer { close(client) }
        _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
        _ = fcntl(client, F_SETFD, FD_CLOEXEC)
        var timeout = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var noSignal: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        // Looked up first: the caller may quit once it has sent the request.
        let program = TimgramAgentCaller.program(client: client)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while data.last != 0x0A {
            let count = read(client, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0, data.count + count <= requestLimit else { return }
            data.append(buffer, count: count)
        }
        let answer: [String: Any]
        if let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            answer = handler(request, program)
        } else {
            answer = TimgramAgentBridge.failure("The request isn't a JSON object.")
        }
        guard var reply = try? JSONSerialization.data(withJSONObject: answer) else { return }
        reply.append(0x0A)
        reply.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let count = write(client, raw.baseAddress! + offset, raw.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return }
                offset += count
            }
        }
    }

    private static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        guard !bytes.isEmpty, bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }

    private static func isServed(_ path: String) -> Bool {
        guard var address = address(path) else { return false }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        } == 0
    }

    private func posixFailure(_ call: String) -> Failure {
        return Failure(description: "\(call): \(String(cString: strerror(errno)))")
    }
}
