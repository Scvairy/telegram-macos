import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomTelegram
@testable import LoomUI

final class TimgramSettingsSearchTests: XCTestCase {
    private static let packages: URL = {
        var directory = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { directory.deleteLastPathComponent() }
        return directory
    }()
    private static let loom = packages.appendingPathComponent("SettingsUI/Sources/SettingsUI/Loom")
    private static let strings = NSDictionary(contentsOf: packages.deletingLastPathComponent().appendingPathComponent("Telegram-Mac/en.lproj/Localizable.strings")) as? [String: String] ?? [:]

    private static func tokens(_ string: String) -> [Value] {
        let text = string.lowercased() as NSString
        let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, text, CFRangeMake(0, text.length), UInt(kCFStringTokenizerUnitWord), CFLocaleCopyCurrent())
        var tokens: [Value] = []
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let word = text.substring(with: NSRange(location: range.location, length: range.length))
            tokens.append(.list(word.utf16.map { .int(Int($0)) }))
        }
        return tokens
    }

    private func compile(_ name: String, _ libraries: LoomLibraries) throws -> Document {
        let source = try String(contentsOf: Self.loom.appendingPathComponent(name + ".loom"), encoding: .utf8)
        return try LoomCompiler.compile(source, prelude: LoomPrelude.telegram, libraries: libraries, trust: .app, modules: LoomScreenBuild.moduleFiles(root: Self.loom))
    }

    private func context(_ libraries: LoomLibraries) -> LoomUIContext {
        var context = LoomUIContext(theme: .light, localize: { Self.strings[$0] ?? $0 })
        context.libraries = libraries
        return context
    }

    private func entries(_ event: String, _ facts: Value, _ libraries: LoomLibraries) throws -> Value {
        let view = LoomView(document: try compile("settings.search.match", libraries), context: context(libraries), frame: .zero, trust: .app)
        view.runtime.handle(event, [facts])
        return try XCTUnwrap(view.runtime.value(of: "entries"))
    }

    func testSearchKeepsWorkingWhileTypingAndAfterClearing() throws {
        for asynchronous in [false, true] { try check(asynchronous: asynchronous) }
    }

    private func check(asynchronous: Bool) throws {
        let libraries = LoomTelegramLibraries.registry()
        libraries.implement("app.wordTokens") { .list(Self.tokens($0.first?.asString ?? "")) }
        libraries.implementSource("settingsRoot.state") { _, _, _ in return {} }
        libraries.implementAction("settingsRoot.search") { _, _ in }
        let languages: [Value] = (0..<40).map { ["code": .string("l\($0)"), "title": .string("Language \($0)"), "localized": .string("Localized \($0)")] }
        let items = try entries("catalog", ["timgram": true, "canAddAccount": true, "proxyKinds": ["socks5"], "languages": .list(languages)], libraries)
        let faq = try entries("questions", .list((0..<120).map { ["title": .string("How do I use feature number \($0) of the voice chat in Telegram?"), "section": "General Questions", "anchor": .null] }), libraries)
        XCTAssertGreaterThan(items.asList?.count ?? 0, 100)
        XCTAssertEqual(faq.asList?.count, 120)
        let queue = DispatchQueue(label: "settings-catalog")
        libraries.implementSource("account.settingsCatalog") { args, _, deliver in
            let emit: (Value) -> Void = { value in
                if asynchronous { queue.asyncAfter(deadline: .now() + 0.02) { deliver(value) } } else { deliver(value) }
            }
            let mode = args.first?.asString ?? ""
            switch mode {
            case "off": emit(.null)
            case "recent":
                emit(["items": .null, "faq": [], "recentIds": []])
                emit(["items": items, "faq": [], "recentIds": []])
            default:
                emit(["items": items, "faq": [], "recentIds": .null])
                emit(["items": items, "faq": faq, "recentIds": .null])
            }
            return {}
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = LoomView(document: try compile("settings.root", libraries), context: context(libraries), frame: NSRect(x: 0, y: 0, width: 400, height: 600), trust: .app)
        window.contentView = view
        view.updateNow()
        let field = try XCTUnwrap(view.element(id: "search").flatMap { (view.nativeControl(for: $0) as? LoomSearchFieldControl)?.search })
        field.change(state: .focus, animated: false)
        view.updateNow()

        func found() -> (Int, Int)? {
            guard case let .record(fields)? = view.runtime.value(of: "results"), fields["recentIds"]?.asList == nil else { return nil }
            return (fields["items"]?.asList?.count ?? -1, fields["faq"]?.asList?.count ?? -1)
        }
        for round in 0..<3 {
            for (query, settings, questions) in [("v", true, true), ("vo", true, true), ("voice", true, true), ("voicex", false, false), ("ghost", true, false), ("timgram", true, false), ("shortcuts", true, false), ("privacy", true, false)] {
                field.setString(query)
                view.updateNow()
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                view.updateNow()
                let result = found()
                XCTAssertEqual(result.map { $0.0 > 0 }, settings, "round \(round) \(query)")
                XCTAssertEqual(result.map { $0.1 > 0 }, questions, "round \(round) \(query)")
            }
            field.setString("")
            view.updateNow()
        }
    }

    func testEveryEntryHasTextsAndADestination() throws {
        let libraries = LoomTelegramLibraries.registry()
        libraries.implement("app.wordTokens") { .list(Self.tokens($0.first?.asString ?? "")) }
        let items = try entries("catalog", ["timgram": true, "canAddAccount": true, "proxyKinds": ["socks5"], "languages": []], libraries).asList ?? []
        XCTAssertGreaterThan(items.count, 130)
        var ids = Set<String>()
        for item in items {
            guard case let .record(fields) = item, case let .record(title)? = fields["title"], case let .record(route)? = fields["route"] else { XCTFail("\(item)"); continue }
            XCTAssertTrue(ids.insert(fields["id"]?.asString ?? "").inserted, "\(item)")
            for text in [title] + (fields["breadcrumbs"]?.asList ?? []).compactMap({ value -> LoomRecord? in if case let .record(text) = value { return text }; return nil }) {
                guard let key = text["key"]?.asString else { continue }
                XCTAssertNotNil(Self.strings[key], key)
            }
            guard route["kind"]?.asString == "screen", let screen = route["screen"]?.asString, let focus = route["focus"]?.asString, focus != "" else { continue }
            let file = Self.loom.appendingPathComponent(screen + ".loom")
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            let source = try String(contentsOf: file, encoding: .utf8)
            XCTAssertTrue(source.contains("state focus") && source.contains("ui.reveal("), "\(screen) can't open at a row")
            XCTAssertTrue(source.contains("\"\(focus)\""), "\(screen) has no row \(focus)")
        }
    }
}
