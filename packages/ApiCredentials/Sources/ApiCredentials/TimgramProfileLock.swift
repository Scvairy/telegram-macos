import Cocoa

public enum TimgramProfileLock {
    public static func acquire(_ profile: URL) -> Bool {
        let path = profile.resolvingSymlinksInPath()
        let file = path.deletingLastPathComponent().appendingPathComponent(".timgram-profile-\(path.lastPathComponent).lock")
        let descriptor = open(file.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else {
            NSLog("Timgram profile lock open failed (%d)", errno)
            return false
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            let failure = errno
            if failure == EINTR { continue }
            if failure == EWOULDBLOCK {
                if let pid = Int32(String(decoding: handle.readData(ofLength: 16), as: UTF8.self)),
                   let owner = NSRunningApplication(processIdentifier: pid),
                   owner.bundleIdentifier == Bundle.main.bundleIdentifier {
                    owner.activate(options: [])
                }
            } else {
                NSLog("Timgram profile lock failed (%d)", failure)
            }
            close(descriptor)
            return false
        }
        // TIMGRAM: keep the descriptor open until process exit, including Postbox shutdown.
        handle.truncateFile(atOffset: 0)
        handle.write(Data(String(getpid()).utf8))
        return true
    }
}
