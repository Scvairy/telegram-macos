import InAppSettings
import LocalAgent
import Localization
import Postbox
import TelegramCore
import XCTest
@testable import AIAssistantUI

final class TimgramAgentSenderTests: XCTestCase {
    private let program = TimgramAgentProgram(id: "test:sender", name: "Agent", signer: "Dev", isRemembered: false)
    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tgas-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let root = (0 ..< 5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        useStrings(try XCTUnwrap(NSDictionary(contentsOf: root.appendingPathComponent("Telegram-Mac/en.lproj/Localizable.strings")) as? [String: String]))
    }

    private func useStrings(_ strings: [String: String]) {
        let entries = strings.map { LocalizationEntry.string(key: $0.key, value: $0.value) }
        let component = LocalizationComponent(languageCode: "en", localizedName: "English", localization: TelegramCore.Localization(version: 0, entries: entries), customPluralizationCode: nil)
        applyUILocalization(LocalizationSettings(primaryComponent: component, secondaryComponent: nil))
    }

    override func tearDown() {
        useStrings([:])
        try? FileManager.default.removeItem(at: folder)
    }

    private func permissions(_ body: (inout TimgramAgentGrant) -> Void = { _ in }, user: LocalAgentPermissions = LocalAgentPermissions(enabled: true)) -> LocalAgentPermissions {
        var grant = TimgramAgentGrant(program: program, isAllowed: true)
        body(&grant)
        return TimgramAgentBridgePolicy.permissions(user: user, grant: grant)
    }

    private func sender(_ environment: SendingEnvironment, _ permissions: LocalAgentPermissions? = nil, isCurrent: Bool = true, sent: @escaping ([EnqueueMessage], PeerId) -> Void = { _, _ in }) -> TimgramAgentSender {
        let rules = permissions ?? self.permissions()
        return TimgramAgentSender(environment: environment, program: program, permissions: { rules }, isCurrent: { isCurrent }, deliver: { sent($0, $1); return true })
    }

    private func error(_ result: Result<some Any, LocalAgentActionError>) -> LocalAgentActionError? {
        if case let .failure(error) = result { return error }
        return nil
    }

    func testEverySendingActionAsksAndIsKnownToDictator() {
        let user = LocalAgentPermissions(enabled: true, fullAccess: true)
        XCTAssertEqual(Set(TimgramAgentSending.parameters.keys), TimgramAgentBridgePolicy.askActions)
        XCTAssertTrue(TimgramAgentSender.actions.isSubset(of: TimgramAgentBridgePolicy.askActions))
        XCTAssertTrue(TimgramAgentBridgePolicy.askActions.isDisjoint(with: TimgramAgentBridgePolicy.readActions))
        for action in TimgramAgentBridgePolicy.askActions {
            XCTAssertNotNil(LocalAgentPermissions.defaultActions[action], action)
            XCTAssertEqual(permissions(user: user).rule(for: action), .confirm, action)
            XCTAssertEqual(permissions({ $0.sending = .never }, user: user).rule(for: action), .deny, action)
            if !TimgramAgentSender.actions.contains(action) {
                XCTAssertTrue(LocalAgentPermissions.isWrite(action), "\(action) could skip the question through Dictator's Always Allow")
            }
        }
    }

    func testUnknownParametersAreRefused() {
        XCTAssertNil(TimgramAgentSending.refusal("send_poll", ["chat": "1", "question": "?", "options": ["a", "b"], "silent": true]))
        XCTAssertNotNil(TimgramAgentSending.refusal("forward_messages", ["topic": 5]))
        XCTAssertNotNil(TimgramAgentSending.refusal("saved_stickers", ["clear": true, "list": "recent"]))
        XCTAssertNotNil(TimgramAgentSending.refusal("share_live_location", ["action": "stop"]))
        XCTAssertNotNil(TimgramAgentSending.refusal("send_message", ["text": String(repeating: "a", count: 40_000)]))
        XCTAssertNil(TimgramAgentSending.refusal("read_messages", ["anything": 1]))
    }

    func testPollCardNamesEverythingThatIsSent() throws {
        let environment = SendingEnvironment()
        var sent: [EnqueueMessage] = []
        let result = sender(environment) { messages, peerId in
            sent = messages
            XCTAssertEqual(peerId, PeerId(1))
        }.perform("send_poll", ["chat": "Ann", "question": "Lunch?\nNow", "options": ["Yes", "No"], "correct": 1, "reply_to": 7, "silent": true], call: "id")
        XCTAssertNil(error(result))
        let card = try XCTUnwrap(environment.confirmations.first)
        XCTAssertEqual(card.title, "Send to Ann (@ann)?")
        XCTAssertEqual(card.text, "In reply to “Ann: Hello there”\nWithout a notification\nQuiz: Lunch? Now\n• Yes\n✓ No\nVotes are anonymous")
        XCTAssertEqual(card.call.flatMap { TimgramAgentCalls.id(inParameters: $0.params) }, "id")
        guard case let .message(_, attributes, _, media, _, reply, _, _, _, _) = try XCTUnwrap(sent.first) else { return XCTFail("Not a message") }
        XCTAssertTrue(media?.media is TelegramMediaPoll)
        XCTAssertEqual(reply?.messageId.id, 7)
        XCTAssertTrue(attributes.contains { $0 is NotificationInfoMessageAttribute })
    }

    func testNothingIsSentWithoutApproval() {
        let params: [String: Any] = ["chat": "Ann", "emoji": "🎯"]
        func attempt(_ environment: SendingEnvironment, _ rules: LocalAgentPermissions? = nil, isCurrent: Bool = true, chat: String = "Ann") -> LocalAgentActionError? {
            var params = params
            params["chat"] = chat
            return error(sender(environment, rules, isCurrent: isCurrent) { _, _ in XCTFail("Sent") }.perform("send_dice", params, call: "id"))
        }
        let declined = SendingEnvironment(), late = SendingEnvironment(), untouched = SendingEnvironment()
        declined.outcome = .declined
        late.outcome = .expired
        XCTAssertEqual(attempt(declined), .declined)
        XCTAssertEqual(attempt(late), .unanswered)
        XCTAssertEqual(attempt(SendingEnvironment(), isCurrent: false), .accessExpired)
        XCTAssertEqual(attempt(untouched, permissions { $0.sending = .never }), .notAllowed("send_dice"))
        XCTAssertEqual(attempt(untouched, permissions(user: LocalAgentPermissions(enabled: false))), .disabled)
        XCTAssertEqual(attempt(untouched, permissions(user: LocalAgentPermissions(enabled: true, blockedChats: ["1"]))), .blocked("Ann"))
        XCTAssertEqual(attempt(untouched, chat: "Secret"), .neverAvailable("Secret"))
        XCTAssertNotNil(attempt(untouched, chat: "Nobody"))
        untouched.passcodeGate.setLocked(true)
        XCTAssertEqual(attempt(untouched), .passcodeLocked)
        XCTAssertTrue(untouched.confirmations.isEmpty)
        let locking = SendingEnvironment()
        locking.onConfirm = { locking.passcodeGate.setLocked(true) }
        XCTAssertEqual(attempt(locking), .passcodeLocked)
    }

    func testOtherKindsDescribeThemselves() throws {
        let environment = SendingEnvironment()
        XCTAssertEqual(try TimgramAgentMessage.checklist(["title": "Trip", "items": ["Tent"], "others_can_add": true]).get().lines,
                       ["Checklist: Trip", "☐ Tent", "Others can add tasks", "Others can tick tasks"])
        let ticked = try TimgramAgentMessage.checklist(["title": "Trip", "items": ["Tent", "Map"], "done": [2], "others_can_complete": false]).get()
        XCTAssertEqual(ticked.lines, ["Checklist: Trip", "☐ Tent", "☑ Map"])
        XCTAssertEqual(ticked.done, [2])
        for bad: Any in [[0], [3], ["x"], 1] { XCTAssertNotNil(error(TimgramAgentMessage.checklist(["title": "Trip", "items": ["Tent", "Map"], "done": bad]))) }
        XCTAssertNotNil(error(TimgramAgentMessage.checklist(["title": "Trip", "items": ["Tent"], "done": [1], "schedule_at": "2099-01-01"])))
        XCTAssertEqual(try TimgramAgentMessage.location(["latitude": 1.5, "longitude": 2, "title": "Cafe", "address": "Main St"], environment: environment).get().lines, ["Location: Cafe, Main St, 1.5, 2.0"])
        XCTAssertNotNil(error(TimgramAgentMessage.location(["latitude": 91, "longitude": 2], environment: environment)))
        XCTAssertNotNil(error(TimgramAgentMessage.dice(["emoji": "🐶"])))
        XCTAssertNotNil(error(TimgramAgentMessage.poll(["question": "?", "options": ["a", 5]], in: environment.chats[0])))
    }

    func testTextMessageDetails() throws {
        let environment = SendingEnvironment()
        var params: [String: Any] = ["chat": "Ann", "text": "Hi", "reply_to": 7, "quote": "Hello", "link_preview": false, "schedule_at": ISO8601DateFormatter().string(from: Date().addingTimeInterval(7200))]
        let lines = try sender(environment).details("send_message", &params).get()
        XCTAssertTrue(params["schedule_at"] is Int)
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines.first, "In reply to “Ann: Hello there”")
        XCTAssertEqual(Array(lines.suffix(2)), ["Quoting “Hello”", "Without a link preview"])
        var past: [String: Any] = ["chat": "Ann", "text": "Hi", "schedule_at": "2020-01-01"]
        XCTAssertNotNil(error(sender(environment).details("send_message", &past)))
        var forward: [String: Any] = ["from_chat": "Ann", "to_chat": "Ann", "message_ids": [7]]
        XCTAssertEqual(try sender(environment).details("forward_messages", &forward).get(), ["• Ann: Hello there"])
    }

    func testInlineResultsAreSentOnlyAfterTheQuery() throws {
        let environment = SendingEnvironment()
        var params: [String: Any] = ["bot": "@gif", "query": "cats", "chat": "Ann", "result_id": "5"]
        XCTAssertNotNil(error(sender(environment).details("send_inline_result", &params)))
        XCTAssertNil(error(sender(environment).perform("inline_query", ["bot": "@gif", "query": "cats", "chat": "Ann"], call: "id")))
        XCTAssertEqual(environment.confirmations.last?.text, "The bot gets this query from your account: “cats”")
        XCTAssertEqual(try sender(environment).details("send_inline_result", &params).get(), ["Result: gif, Funny cat"])
    }

    func testDraftsAreRefusedForMessagesWithoutText() {
        let id = TimgramAgentCalls.shared.begin(program, action: "send_file", params: ["path": "/tmp/a"])
        defer { TimgramAgentCalls.shared.end(id) }
        var draft = LocalAgentConfirmation(title: "", text: "", actionTitle: "")
        draft.handsOff = true
        draft.draft = LocalAgentConfirmation.Draft(chat: "Ann", text: "", tool: "send_file")
        XCTAssertTrue(TimgramAgentBridge.refusesDraft(draft))
        draft.draft = LocalAgentConfirmation.Draft(chat: "Ann", text: "", tool: "send_message")
        XCTAssertFalse(TimgramAgentBridge.refusesDraft(draft))
    }

    func testFilesAreCheckedAndCopied() throws {
        let own = folder.appendingPathComponent("own", isDirectory: true), outside = folder.appendingPathComponent("out", isDirectory: true), stage = folder.appendingPathComponent("stage", isDirectory: true)
        for url in [own.appendingPathComponent("deep"), outside, stage] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        let secret = own.appendingPathComponent("deep/key.txt"), report = outside.appendingPathComponent("report.pdf"), empty = outside.appendingPathComponent("empty")
        try Data("secret".utf8).write(to: secret)
        try Data("report".utf8).write(to: report)
        try Data().write(to: empty)
        let link = outside.appendingPathComponent("photo.jpg"), trap = outside.appendingPathComponent("trap"), door = outside.appendingPathComponent("door"), pipe = outside.appendingPathComponent("pipe")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: report)
        try FileManager.default.createSymbolicLink(at: trap, withDestinationURL: secret)
        try FileManager.default.createSymbolicLink(at: door, withDestinationURL: own)
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        func check(_ path: Any?, _ kind: String? = nil) -> Result<TimgramAgentFile, LocalAgentActionError> {
            return TimgramAgentFile.stage(path, as: kind, refusing: [own], in: stage)
        }
        let file = try check(link.path).get()
        XCTAssertEqual(file.name, "report.pdf")
        XCTAssertEqual(file.kind, .document)
        XCTAssertTrue(file.origin.hasSuffix("/out"))
        try Data("changed".utf8).write(to: report)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: file.path)), Data("report".utf8))
        for path in [secret.path, trap.path, door.appendingPathComponent("deep/key.txt").path, own.path.uppercased() + "/deep/key.txt", empty.path, pipe.path, outside.path, "report.pdf", folder.path + "/none", "/dev/null"] {
            XCTAssertNotNil(error(check(path)), path)
        }
        XCTAssertNotNil(error(check(5)))
        XCTAssertNotNil(error(check(report.path, "photo")))
        XCTAssertNotNil(error(check(report.path, "voice")))
        let large = outside.appendingPathComponent("large.bin")
        XCTAssertTrue(FileManager.default.createFile(atPath: large.path, contents: nil))
        let handle = try FileHandle(forWritingTo: large)
        handle.truncateFile(atOffset: UInt64(TimgramAgentFile.limit + 1))
        handle.closeFile()
        XCTAssertNotNil(error(check(large.path)))
    }

    func testFileKinds() throws {
        func kind(_ name: String, _ asked: String? = nil, _ data: Data = Data([1])) -> TimgramAgentMediaKind? {
            return try? TimgramAgentFile.kind(asked, name: name, data: data).get()
        }
        XCTAssertEqual(["a.jpg", "a.gif", "a.webp", "a.mp4", "a.mp3", "a.zip"].map { kind($0) }, [.photo, .gif, .sticker, .video, .audio, .document])
        XCTAssertEqual(kind("a.mp4", "gif"), .gif)
        XCTAssertEqual(kind("a.mp4", "video_note"), .videoNote)
        XCTAssertEqual(kind("a.jpg", "document"), .document)
        XCTAssertNil(kind("a.mov", "video_note"))
        XCTAssertNil(kind("a.jpg", "nonsense"))
        XCTAssertNil(kind("a.ogg", "voice"))
        XCTAssertEqual(kind("a.ogg", "voice", Data("OggS".utf8) + Data(count: 24) + Data("OpusHead".utf8)), .voice)
        XCTAssertTrue(TimgramAgentMediaKind.canGroup([.photo, .video]))
        XCTAssertFalse(TimgramAgentMediaKind.canGroup([.photo, .document]))
        XCTAssertFalse(TimgramAgentMediaKind.canGroup([.voice, .voice]))
        XCTAssertTrue(TimgramAgentMediaKind.canGroup([.voice]))
    }

    func testAlbumCardAndGrouping() throws {
        let files = ["a.jpg", "b.jpg"].map { TimgramAgentFile(name: $0, origin: "~/Pictures", bytes: 1000, path: "/tmp/\($0)", kind: .photo) }
        let media = files.map { _ in TelegramMediaImage(imageId: MediaId(namespace: 0, id: 1), representations: [], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: []) }
        let entities = [MessageTextEntity(range: 0 ..< 4, type: .TextUrl(url: "https://example.com"))]
        let message = TimgramAgentMessage.files(files, media: media, caption: ("Trip", entities))
        XCTAssertEqual(message.lines.first, "Album of 2 files:")
        XCTAssertTrue(message.lines[1].hasPrefix("Photo: a.jpg (") && message.lines[1].hasSuffix(") from ~/Pictures"))
        XCTAssertEqual(Array(message.lines.suffix(2)), ["Caption: Trip", "Link in the caption: https://example.com"])
        let sent = message.enqueued(to: PeerId(1), delivery: TimgramAgentDelivery(topic: 9)).compactMap { item -> (String, Int64?, Int64?, Int32?)? in
            guard case let .message(text, _, _, _, thread, reply, _, group, _, _) = item else { return nil }
            return (text, thread, group, reply?.messageId.id)
        }
        XCTAssertEqual(sent.map(\.0), ["Trip", ""])
        XCTAssertEqual(sent.map(\.1), [9, 9])
        XCTAssertNotNil(sent[0].2)
        XCTAssertEqual(sent[0].2, sent[1].2)
        XCTAssertEqual(sent[0].3, 9)
    }

    func testOwnFoldersCoverTheWholeGroupContainer() {
        let folders = TimgramAgentFile.ownFolders(account: "/Users/a/Library/Group Containers/TEAM.app/stable/account-1").map(\.path)
        XCTAssertEqual(folders.first, "/Users/a/Library/Group Containers/TEAM.app")
        XCTAssertTrue(folders.contains(URL(fileURLWithPath: TimgramAgentBridge.defaultSocketPath).deletingLastPathComponent().path))
    }

    func testNamesCannotReshapeTheCard() {
        XCTAssertEqual(TimgramAgentSending.line("a\u{202E}gpj\nSend 👨‍👩‍👧"), "a gpj Send 👨‍👩‍👧")
    }
}

private final class SendingEnvironment: LocalAgentEnvironment {
    let passcodeGate = LocalAgentPasscodeGate(locked: false)
    var outcome = LocalAgentPendingConfirmation.Outcome.approved
    var confirmations: [LocalAgentConfirmation] = []
    var onConfirm: (() -> Void)?
    let chats = [
        LocalAgentChat(id: "1", title: "Ann", kind: .user, username: "ann", unread: nil),
        LocalAgentChat(id: "2", title: "Secret", kind: .secret, username: nil, unread: nil),
        LocalAgentChat(id: "3", title: "GIFs", kind: .bot, username: "gif", unread: nil),
    ]

    func resolveChat(_ reference: String) -> LocalAgentChat? {
        return chats.first { $0.id == reference || $0.title == reference || "@" + ($0.username ?? "") == reference }
    }

    func confirm(_ confirmation: LocalAgentConfirmation) -> LocalAgentPendingConfirmation.Outcome {
        confirmations.append(confirmation)
        onConfirm?()
        return outcome
    }

    func messages(ids: [Int32], in chat: LocalAgentChat) -> [LocalAgentMessage]? {
        return ids.map { LocalAgentMessage(id: $0, date: 0, from: chat.title, outgoing: false, text: "Hello\nthere") }
    }

    func inlineQuery(bot: LocalAgentChat, query: String, chat: LocalAgentChat) -> Result<[[String: Any]], LocalAgentActionError> {
        return .success([["id": "5", "type": "gif", "title": "Funny cat"]])
    }

    func recentChats(limit: Int) -> [LocalAgentChat] { chats }
    func messages(in chat: LocalAgentChat, limit: Int) -> [LocalAgentMessage] { [] }
    func unreadCount() -> (messages: Int32, chats: Int32) { (0, 0) }
    func openChat(_ chat: LocalAgentChat) -> Bool { false }
    func draft(_ text: String, in chat: LocalAgentChat) -> Bool { false }
    func send(_ text: String, to chat: LocalAgentChat) -> Bool { false }
}
