import Darwin
import InAppSettings
import LocalAgent
import XCTest
@testable import AIAssistantUI

final class TimgramAgentBridgeTests: XCTestCase {
    private let known: Set<String> = ["read_messages", "send_message", "delete_chat", "batch", "ui_press", "screenshot"]

    private let program = TimgramAgentProgram(id: "test:program", name: "Agent", signer: "Dev", isRemembered: false)

    private func grant(_ allowed: Bool = true, _ body: (inout TimgramAgentGrant) -> Void = { _ in }) -> TimgramAgentGrant {
        var grant = TimgramAgentGrant(program: program, isAllowed: allowed)
        body(&grant)
        return grant
    }

    func testOnlyListedActionsAreAllowed() {
        var user = LocalAgentPermissions(enabled: true, fullAccess: true, actions: ["delete_chat": .allow], blockedChats: ["42"])
        user.alwaysAllow = []
        let permissions = TimgramAgentBridgePolicy.permissions(user: user, grant: grant(), known: known)
        XCTAssertFalse(permissions.fullAccess)
        XCTAssertEqual(permissions.writeCap, .confirm)
        XCTAssertEqual(permissions.blockedChats, ["42"])
        XCTAssertEqual(permissions.actions["read_messages"], .allow)
        XCTAssertEqual(permissions.actions["send_message"], .confirm)
        for action in ["delete_chat", "batch", "ui_press", "screenshot"] {
            XCTAssertEqual(permissions.actions[action], .deny, action)
        }
        XCTAssertFalse(TimgramAgentBridgePolicy.permissions(user: LocalAgentPermissions(enabled: false), grant: grant(), known: known).enabled)
    }

    func testWorksWithoutDictator() throws {
        let url = try XCTUnwrap(TimgramAgentBridge.catalogURL)
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let tools = try XCTUnwrap(catalog["tools"] as? [[String: Any]])
        XCTAssertEqual(Set(tools.compactMap { $0["name"] as? String }), TimgramAgentBridgePolicy.readActions.union(TimgramAgentBridgePolicy.askActions))
        XCTAssertTrue(tools.allSatisfy { ($0["rule"] as? String).flatMap(LocalAgentRule.init(rawValue:)) != nil })

        func user(_ json: String?, hasDictator: Bool) -> LocalAgentPermissions {
            return TimgramAgentBridgePolicy.userPermissions(json.map { Data($0.utf8) }, exists: json != nil, hasDictator: hasDictator)
        }
        let off = #"{"version":2,"enabled":false,"blockedChats":["42"]}"#
        XCTAssertTrue(user(nil, hasDictator: false).enabled)
        XCTAssertTrue(user(off, hasDictator: false).enabled)
        XCTAssertEqual(user(off, hasDictator: false).blockedChats, ["42"])
        XCTAssertFalse(user(off, hasDictator: true).enabled)
        XCTAssertFalse(user("broken", hasDictator: false).enabled)
        XCTAssertFalse(TimgramAgentBridgePolicy.userPermissions(nil, exists: true, hasDictator: false).enabled)
    }

    func testEachProgramHasItsOwnRules() {
        var user = LocalAgentPermissions(enabled: true)
        func rules(_ grant: TimgramAgentGrant?) -> LocalAgentPermissions {
            return TimgramAgentBridgePolicy.permissions(user: user, grant: grant, known: known)
        }
        XCTAssertFalse(rules(nil).enabled)
        XCTAssertFalse(rules(grant(false)).enabled)
        XCTAssertEqual(rules(grant()).savedMessages, .confirm)
        XCTAssertEqual(rules(grant { $0.savedMessages = .allow }).savedMessages, .allow)
        XCTAssertEqual(rules(grant { $0.savedMessages = .never }).savedMessages, .deny)
        XCTAssertEqual(rules(grant { $0.sending = .never }).actions["send_message"], .deny)
        user.savedMessages = .deny
        XCTAssertEqual(rules(grant { $0.savedMessages = .allow }).savedMessages, .deny)
    }

    func testAQuestionAboutACallNamesItsProgram() throws {
        let id = TimgramAgentCalls.shared.begin(program, action: "send_message", params: ["text": "Hi"], details: ["Without a notification"])
        var question = LocalAgentConfirmation(title: "Send as you?", text: "To Ann: Hi", actionTitle: "Send")
        question.draft = LocalAgentConfirmation.Draft(chat: "Ann", text: "Hi", tool: "send_message")
        question.call = LocalAgentDeferredCall(action: "send_message", params: ["text": "Hi", TimgramAgentCalls.parameter: id], chatKey: nil)
        var draft = question
        draft.handsOff = true
        XCTAssertTrue(TimgramAgentBridge.refusesDraft(draft))
        XCTAssertFalse(TimgramAgentBridge.refusesDraft(question))
        var outcomes: [LocalAgentPendingConfirmation.Outcome] = []
        XCTAssertTrue(TimgramAgentBridge.confirm(question) { outcomes.append($0) })
        let request = try XCTUnwrap(TimgramAgentRequests.shared.current)
        XCTAssertEqual(request.title, "Agent: Send as you?")
        XCTAssertEqual(request.info, "Without a notification\nTo Ann: Hi")
        TimgramAgentRequests.shared.answer(request.id, .accepted)
        XCTAssertEqual(outcomes, [.approved])
        TimgramAgentCalls.shared.end(id)
        XCTAssertFalse(TimgramAgentBridge.confirm(question) { outcomes.append($0) }, "Dictator's own questions stay in its chat")
        XCTAssertFalse(TimgramAgentBridge.refusesDraft(draft))
        XCTAssertEqual(outcomes, [.approved])
    }

    func testCallerIsTheProgramBehindTheScript() throws {
        for path in ["/bin/zsh", "/usr/bin/python3", "/opt/Python.app/Contents/MacOS/Python", "/usr/local/bin/node"] {
            XCTAssertTrue(TimgramAgentCaller.isLauncher(path), path)
        }
        XCTAssertFalse(TimgramAgentCaller.isLauncher("/Applications/claude.app/Contents/MacOS/claude"))
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "sleep 5; true"]
        try shell.run()
        defer { shell.terminate() }
        let parent = try XCTUnwrap(TimgramAgentCaller.program(pid: getpid()))
        XCTAssertEqual(TimgramAgentCaller.program(pid: shell.processIdentifier), parent)
        XCTAssertNil(TimgramAgentCaller.program(pid: 0x7ffffff))
        let system = try XCTUnwrap(TimgramAgentCaller.program(pid: 1))
        XCTAssertFalse(system.name.isEmpty)
    }

    func testNamesCannotReshapeTheQuestion() {
        XCTAssertEqual(TimgramAgentCaller.displayName(" Claude\nCode\u{202E} "), "Claude Code")
        XCTAssertEqual(TimgramAgentCaller.displayName(String(repeating: "a", count: 90)).count, 40)
    }

    func testAgentsCannotSetDictatorFlags() {
        XCTAssertEqual(TimgramAgentBridgePolicy.parameters(["chat": "me", "_host": true, "_said": "x"]).keys.sorted(), ["chat"])
    }

    func testRefusesOtherActionsBeforeLookingForAnAccount() {
        let answer = TimgramAgentBridge.answer(["action": "delete_chat"], from: program)
        XCTAssertEqual(answer["ok"] as? Bool, false)
        XCTAssertEqual(answer["error"] as? String, "Timgram doesn't offer delete_chat to agents.")
        XCTAssertEqual(TimgramAgentBridge.answer(["action": "list_chats"], from: nil)["ok"] as? Bool, false)
    }

    func testServiceStillHasTheFieldsTheBridgeReads() {
        let labels = Mirror(reflecting: LocalAgentActionService()).children.compactMap(\.label)
        XCTAssertTrue(labels.contains("dispatcher"))
    }

    func testMediaBecomesBase64() {
        let value = TimgramAgentBridge.jsonReady(["name": "a", "data": LocalAgentPayload(data: Data("abc".utf8)), "list": [Data("d".utf8)]]) as? [String: Any]
        XCTAssertEqual(value?["data"] as? String, "YWJj")
        XCTAssertEqual(value?["list"] as? [String], ["ZA=="])
    }

    func testServerAnswersAndKeepsItsFilesPrivate() throws {
        let folder = "/tmp/tgab-\(getpid())"
        let path = folder + "/s"
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let server = TimgramAgentBridgeServer(socketPath: path, handler: { request, program in ["ok": true, "result": request["action"] ?? "", "program": program?.id ?? ""] })
        try server.start()
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(try ask(path, "{\"action\":\"list_chats\"}\n")["result"] as? String, "list_chats")
        XCTAssertEqual(try ask(path, "{\"action\":\"list_chats\"}\n")["program"] as? String, TimgramAgentCaller.program(pid: getpid())?.id)
        XCTAssertEqual(try ask(path, "nonsense\n")["ok"] as? Bool, false)
        XCTAssertThrowsError(try TimgramAgentBridgeServer(socketPath: path, handler: { request, _ in request }).start())
        server.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    private func ask(_ path: String, _ text: String) throws -> [String: Any] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        process.arguments = ["-U", path]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(Data(text.utf8))
        let data = output.fileHandleForReading.readDataToEndOfFile()
        input.fileHandleForWriting.closeFile()
        process.waitUntilExit()
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
