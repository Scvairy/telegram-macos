@testable import ChatUI
import FeatureNavigation
import InputDataUI
import LoomAppKit
import XCTest

final class TimgramFolderMenuTests: XCTestCase {
    func testRowsCheckIncludedFoldersAndPickTheTappedOne() {
        var picked: [String] = []
        let choices: [PeerFolderChoice] = [
            ("Work", true, true, { picked.append("Work") }),
            ("Home", false, true, { picked.append("Home") }),
            ("Last", true, false, { picked.append("Last") })
        ]
        let rows = timgramFolderRows(choices, create: "Create", openFolders: {})
        XCTAssertEqual(rows.map(\.title), ["Work", "Home", "Last"])
        XCTAssertEqual(rows.map { $0.state == .on }, [true, false, true])
        XCTAssertEqual(rows.map(\.isEnabled), [true, true, false])
        rows[1].handler?()
        XCTAssertEqual(picked, ["Home"])
    }

    func testAnAccountWithoutFoldersGetsTheFolderSettings() {
        var opened = 0
        let rows = timgramFolderRows([], create: "Create", openFolders: { opened += 1 })
        XCTAssertEqual(rows.map(\.title), ["Create"])
        rows.first?.handler?()
        XCTAssertEqual(opened, 1)
    }
}
