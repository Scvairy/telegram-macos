import XCTest
@testable import LoomCompiler
@testable import LoomCore
import LoomTelegram

final class TimgramSettingsFlowTests: XCTestCase {
    private func file(_ name: String) -> URL {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        return root.appendingPathComponent("SettingsUI/Sources/SettingsUI/Loom/\(name).loom")
    }

    private func elements(_ runtime: LoomRuntime, _ match: (Element) -> Bool) -> [Element] {
        _ = runtime.flush()
        var out: [Element] = []
        func visit(_ e: Element) { if match(e) { out.append(e) }; e.children.forEach(visit) }
        visit(runtime.root)
        return out
    }

    private func ids(_ runtime: LoomRuntime) -> [String] {
        elements(runtime, { !$0.style.id.isEmpty }).map { $0.style.id }
    }

    private func tap(_ runtime: LoomRuntime, _ id: String) throws {
        let row = try XCTUnwrap(elements(runtime, { $0.style.id == id }).first, id)
        runtime.perform(action: try XCTUnwrap(row.style.onTap), on: row)
    }

    private static let antiDeleteBase = ["antiDelete", "keepOwn", "keepSelfDestructing", "editHistory"]

    private static func state(ghostMode: Bool, antiDelete: Bool = false) -> Value {
        var fields: [String: Value] = ["ready": .bool(true), "ghostMode": .bool(ghostMode), "antiDelete": .bool(antiDelete)]
        for key in ["hideReadReceipts", "hideStoryViews", "hideOnline", "hideTyping", "rememberLastFolder", "keepReadChats", "holdReadsOnReturn", "keepOneTimeMedia", "agentBridge", "keepOwn", "keepSelfDestructing",
                    "secretChats", "keepMedia", "editHistory", "excludeGroups", "excludeChannels", "excludeBots"] {
            fields[key] = .bool(false)
        }
        return .record(fields)
    }

    private final class Harness {
        var calls: [String] = []
        var push: ((Value) -> Void)?
        var pushAgents: ((Value) -> Void)?
        let libraries = LoomTelegramLibraries.registry()

        init() {
            libraries.implementSource("timgramSettings.state") { [unowned self] _, _, update in
                self.push = update
                return { self.push = nil }
            }
            libraries.implementSource("timgramSettings.agents") { [unowned self] _, _, update in
                self.pushAgents = update
                return { self.pushAgents = nil }
            }
            for action in ["setAgent", "removeAgent"] {
                libraries.implementAction("timgramSettings." + action) { [unowned self] args, _ in
                    self.calls.append(([action] + args.map { $0.text }).joined(separator: " "))
                }
            }
            libraries.implementAction("timgramSettings.toggle") { [unowned self] args, _ in
                self.calls.append((["toggle"] + args.map { $0.text }).joined(separator: " "))
            }
        }
    }

    private func runtime(_ h: Harness, _ name: String = "settings.timgram") throws -> LoomRuntime {
        let doc = try compileFeatureLoom(file(name), libraries: h.libraries)
        let runtime = LoomRuntime(document: doc, initialState: [:], libraries: h.libraries, trust: .app)
        runtime.activateSources()
        _ = runtime.flush()
        return runtime
    }

    private func pump(_ runtime: LoomRuntime) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        _ = runtime.flush()
    }

    func testGhostModePartsShowOnlyWhileItIsOn() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(ghostMode: false))
        XCTAssertEqual(ids(runtime), ["ghostMode"] + Self.antiDeleteBase + ["rememberLastFolder", "keepReadChats", "holdReadsOnReturn", "keepOneTimeMedia", "agentBridge"])
        h.push?(Self.state(ghostMode: true))
        XCTAssertEqual(ids(runtime), ["ghostMode", "hideReadReceipts", "hideStoryViews", "hideOnline", "hideTyping"] + Self.antiDeleteBase + ["rememberLastFolder", "keepReadChats", "holdReadsOnReturn", "keepOneTimeMedia", "agentBridge"])
    }

    func testDeletedMessageOptionsShowOnlyWhileSaving() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(ghostMode: false, antiDelete: true))
        XCTAssertEqual(ids(runtime), ["ghostMode"] + Self.antiDeleteBase + ["keepMedia", "secretChats", "excludeGroups", "excludeChannels", "excludeBots", "rememberLastFolder", "keepReadChats", "holdReadsOnReturn", "keepOneTimeMedia", "agentBridge"])
        for id in ["antiDelete", "keepMedia", "excludeBots"] {
            try tap(runtime, id)
        }
        pump(runtime)
        XCTAssertEqual(h.calls, ["toggle antiDelete", "toggle keepMedia", "toggle excludeBots"])
    }

    func testSwitchesToggleTheirSetting() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(ghostMode: true))
        for id in ["ghostMode", "hideReadReceipts", "hideTyping", "rememberLastFolder", "keepReadChats", "holdReadsOnReturn", "keepOneTimeMedia", "agentBridge"] {
            try tap(runtime, id)
        }
        pump(runtime)
        XCTAssertEqual(h.calls, ["toggle ghostMode", "toggle hideReadReceipts", "toggle hideTyping", "toggle rememberLastFolder", "toggle keepReadChats", "toggle holdReadsOnReturn", "toggle keepOneTimeMedia", "toggle agentBridge"])
    }

    func testAgentProgramsCanBeChangedAndSwitchedOff() throws {
        let h = Harness()
        let runtime = try runtime(h, "settings.timgram.agents")
        func item(_ id: String, _ allowed: Bool, signer: Value) -> Value {
            .record(["id": .string(id), "name": .string("Name " + id), "signer": signer, "remembered": .bool(true), "allowed": .bool(allowed),
                     "savedMessages": .string("ask"), "sending": .string("never"), "lastUsed": .int(1_700_000_000)])
        }
        h.pushAgents?(.record(["ready": .bool(true), "items": .list([])]))
        XCTAssertEqual(ids(runtime), [])
        h.pushAgents?(.record(["ready": .bool(true), "items": .list([item("a", true, signer: .string("Dev")), item("b", false, signer: .null)])]))
        let rows = ids(runtime).filter { $0.contains(":") }
        XCTAssertEqual(rows, ["allowed:a", "savedMessages:a", "sending:a", "remove:a", "allowed:b", "remove:b"])
        try tap(runtime, "allowed:a")
        try tap(runtime, "allowed:b")
        pump(runtime)
        XCTAssertEqual(h.calls, ["setAgent a allowed no", "setAgent b allowed yes"])
        h.calls = []
        try tap(runtime, "savedMessages:a")
        runtime.handle("picked", [.string("never")])
        try tap(runtime, "sending:a")
        runtime.handle("picked", [.string("ask")])
        try tap(runtime, "remove:b")
        XCTAssertEqual(h.calls, ["setAgent a savedMessages never", "setAgent a sending ask"], "removing waits for the confirmation")
        runtime.handle("removeConfirmed", [])
        pump(runtime)
        XCTAssertEqual(h.calls.last, "removeAgent b")
    }
}
