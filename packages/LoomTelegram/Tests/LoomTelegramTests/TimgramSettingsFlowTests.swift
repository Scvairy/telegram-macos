import XCTest
@testable import LoomCompiler
@testable import LoomCore
import LoomTelegram

final class TimgramSettingsFlowTests: XCTestCase {
    private func source() throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appendingPathComponent("SettingsUI/Sources/SettingsUI/Loom/settings.timgram.loom"), encoding: .utf8)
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
        for key in ["hideReadReceipts", "hideStoryViews", "hideOnline", "hideTyping", "rememberLastFolder", "keepReadChats", "holdReadsOnReturn", "keepOwn", "keepSelfDestructing",
                    "secretChats", "keepMedia", "editHistory", "excludeGroups", "excludeChannels", "excludeBots"] {
            fields[key] = .bool(false)
        }
        return .record(fields)
    }

    private final class Harness {
        var calls: [String] = []
        var push: ((Value) -> Void)?
        let libraries = LoomTelegramLibraries.registry()

        init() {
            libraries.implementSource("timgramSettings.state") { [unowned self] _, _, update in
                self.push = update
                return { self.push = nil }
            }
            libraries.implementAction("timgramSettings.toggle") { [unowned self] args, _ in
                self.calls.append((["toggle"] + args.map { $0.text }).joined(separator: " "))
            }
        }
    }

    private func runtime(_ h: Harness) throws -> LoomRuntime {
        let doc = try Document(data: LoomCompiler.compile(try source(), prelude: LoomPrelude.telegram, libraries: h.libraries, trust: .app).encoded())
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
        XCTAssertEqual(ids(runtime), ["ghostMode"] + Self.antiDeleteBase + ["rememberLastFolder", "keepReadChats", "holdReadsOnReturn"])
        h.push?(Self.state(ghostMode: true))
        XCTAssertEqual(ids(runtime), ["ghostMode", "hideReadReceipts", "hideStoryViews", "hideOnline", "hideTyping"] + Self.antiDeleteBase + ["rememberLastFolder", "keepReadChats", "holdReadsOnReturn"])
    }

    func testDeletedMessageOptionsShowOnlyWhileSaving() throws {
        let h = Harness()
        let runtime = try runtime(h)
        h.push?(Self.state(ghostMode: false, antiDelete: true))
        XCTAssertEqual(ids(runtime), ["ghostMode"] + Self.antiDeleteBase + ["keepMedia", "secretChats", "excludeGroups", "excludeChannels", "excludeBots", "rememberLastFolder", "keepReadChats", "holdReadsOnReturn"])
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
        for id in ["ghostMode", "hideReadReceipts", "hideTyping", "rememberLastFolder", "keepReadChats", "holdReadsOnReturn"] {
            try tap(runtime, id)
        }
        pump(runtime)
        XCTAssertEqual(h.calls, ["toggle ghostMode", "toggle hideReadReceipts", "toggle hideTyping", "toggle rememberLastFolder", "toggle keepReadChats", "toggle holdReadsOnReturn"])
    }
}
