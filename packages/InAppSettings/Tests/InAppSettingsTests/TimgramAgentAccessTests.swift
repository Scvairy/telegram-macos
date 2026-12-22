import XCTest
@testable import InAppSettings

final class TimgramAgentAccessTests: XCTestCase {
    private var defaults: UserDefaults!
    private lazy var suite = "TimgramAgentAccessTests.\(name)"
    private let signed = TimgramAgentProgram(id: "signed:A:b", name: "Claude Code", signer: "Anthropic", isRemembered: true)
    private let script = TimgramAgentProgram(id: "process:1:2", name: "agent", signer: nil, isRemembered: false)

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testOnlySignedProgramsSurviveARestart() {
        let access = TimgramAgentAccess(defaults: defaults)
        access.decide(signed, allowed: true)
        access.decide(script, allowed: true)
        access.update(signed.id) { $0.savedMessages = .never }
        XCTAssertEqual(access.grants.count, 2)
        let restarted = TimgramAgentAccess(defaults: defaults)
        XCTAssertEqual(restarted.grants.map(\.program), [signed])
        XCTAssertEqual(restarted.grant(for: signed.id)?.savedMessages, .never)
        restarted.remove(signed.id)
        XCTAssertTrue(TimgramAgentAccess(defaults: defaults).grants.isEmpty)
    }

    func testSendingAlwaysAsks() {
        let access = TimgramAgentAccess(defaults: defaults)
        access.decide(signed, allowed: true)
        access.update(signed.id) { $0.sending = .allow }
        XCTAssertEqual(access.grant(for: signed.id)?.sending, .ask)
    }

    func testARefusedProgramStaysRefused() {
        let access = TimgramAgentAccess(defaults: defaults)
        access.decide(signed, allowed: false)
        XCTAssertEqual(TimgramAgentAccess(defaults: defaults).grant(for: signed.id)?.isAllowed, false)
    }

    func testQuestionsWaitInLineAndRepeatsShareTheAnswer() {
        let requests = TimgramAgentRequests()
        func question(_ id: String) -> TimgramAgentRequest {
            return TimgramAgentRequest(id: id, title: id, info: "", accept: "Yes", decline: "No")
        }
        var shown: [String?] = []
        let stop = requests.observe { shown.append($0?.id) }
        var answers: [String] = []
        requests.ask(question("a"), timeout: 60) { answers.append("a1 \($0)") }
        requests.ask(question("a"), timeout: 60) { answers.append("a2 \($0)") }
        requests.ask(question("b"), timeout: 0.05) { answers.append("b \($0)") }
        requests.answer("a", .accepted)
        requests.answer("a", .declined)
        XCTAssertEqual(answers, ["a1 accepted", "a2 accepted"])
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(answers.last, "b expired")
        requests.ask(question("c"), timeout: 60) { answers.append("c \($0)") }
        requests.declineAll()
        XCTAssertEqual(answers.last, "c declined")
        XCTAssertEqual(shown, [nil, "a", "b", nil, "c", nil])
        stop()
    }
}
