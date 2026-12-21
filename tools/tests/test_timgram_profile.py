from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
POSTBOX = ROOT / "submodules/telegram-ios/submodules/Postbox/Sources"
LOCK = ROOT / "packages/ApiCredentials/Sources/ApiCredentials/TimgramProfileLock.swift"


class TimgramProfileTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def compile(self, source, main):
        script = self.root / "main.swift"
        script.write_text(main)
        binary = self.root / "test"
        subprocess.run(["xcrun", "swiftc", source, script, "-o", binary], check=True)
        return binary

    def test_profile_ownership(self):
        binary = self.compile(LOCK, """
import Foundation
let profile = URL(fileURLWithPath: CommandLine.arguments[1])
guard TimgramProfileLock.acquire(profile) else { exit(2) }
if CommandLine.arguments.count == 3 {
    print("ready")
    fflush(stdout)
    _ = readLine()
}
""")
        profile = self.root / "debug"
        other = self.root / "debug-other"
        alias = self.root / "alias"
        profile.mkdir()
        other.mkdir()
        alias.symlink_to(profile)
        with subprocess.Popen([binary, profile, "wait"], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True) as owner:
            try:
                self.assertEqual(owner.stdout.readline().strip(), "ready")
                for path in (profile, alias):
                    self.assertEqual(subprocess.run([binary, path], timeout=5).returncode, 2)
                subprocess.run([binary, other], timeout=5, check=True)
            finally:
                owner.kill()
        subprocess.run([binary, profile], timeout=5, check=True)

    def test_stale_draft_view(self):
        binary = self.compile(POSTBOX / "PeerMergedOperationLogView.swift", """
typealias PeerOperationLogTag = UInt8
typealias PeerId = Int
public struct PeerMergedOperationLogEntry {
    let tag: UInt8 = 11
    let peerId: Int
    let mergedIndex: Int32
    let tagLocalIndex: Int32 = 1
}
enum PeerMergedOperationLogOperation {
    case append(PeerMergedOperationLogEntry), remove(UInt8, Int, Set<Int32>), updateContents(PeerMergedOperationLogEntry)
}
final class PostboxImpl {
    var rows: [PeerMergedOperationLogEntry] = []
    var peerOperationLogTable: PostboxImpl { self }
    var peerMergedOperationLogIndexTable: PostboxImpl { self }
    func tailIndex(tag: UInt8) -> Int32? { rows.last?.mergedIndex }
    func getMergedEntries(tag: UInt8, peerId: Int? = nil, fromIndex: Int32, limit: Int) -> [PeerMergedOperationLogEntry] {
        Array(rows.filter { $0.mergedIndex >= fromIndex && (peerId == nil || peerId == $0.peerId) }.prefix(limit))
    }
}
let db = PostboxImpl()
let a = PeerMergedOperationLogEntry(peerId: 1, mergedIndex: 1)
let b = PeerMergedOperationLogEntry(peerId: 2, mergedIndex: 2)
let c = PeerMergedOperationLogEntry(peerId: 3, mergedIndex: 3)
db.rows = [a, b]
let view = MutablePeerMergedOperationLogView(postbox: db, tag: 11, filterByPeerId: nil, limit: 2)
db.rows = []
precondition(view.replay(postbox: db, operations: [.remove(11, 2, [2])]))
precondition(view.entries.isEmpty && view.tailIndex == nil)
db.rows = [c]
precondition(view.replay(postbox: db, operations: [.append(c)]))
precondition(view.entries.map { $0.peerId } == [3])
db.rows = [a, b, c]
precondition(view.replay(postbox: db, operations: [.append(a), .append(b), .append(c)]))
precondition(view.entries.map { $0.peerId } == [1, 2] && view.tailIndex == 3)
db.rows = [b, c]
precondition(view.replay(postbox: db, operations: [.remove(11, 1, [1]), .append(c)]))
precondition(view.entries.map { $0.peerId } == [2, 3])
precondition(!view.replay(postbox: db, operations: [.remove(12, 2, [2])]))
""")
        subprocess.run([binary], check=True, cwd=self.root)


if __name__ == "__main__":
    unittest.main()
