import AppKit
import Carbon.HIToolbox
import XCTest
@testable import CatKit

final class ShortcutTests: XCTestCase {
    func testReadsLikeAMenu() {
        XCTAssertEqual(Shortcut.standard.text, "⌃⌥⌘C")
        XCTAssertEqual(Shortcut(code: UInt16(kVK_Space), flags: [.shift, .command], typed: " ")?.text, "⇧⌘Space")
    }

    func testRefusesOrdinaryTyping() {
        XCTAssertNil(Shortcut(code: UInt16(kVK_ANSI_A), flags: [], typed: "a"))
        XCTAssertNil(Shortcut(code: UInt16(kVK_ANSI_A), flags: .shift, typed: "A"))
        XCTAssertNil(Shortcut(code: UInt16(kVK_LeftArrow), flags: [.function, .numericPad], typed: ""))
        XCTAssertEqual(Shortcut(code: UInt16(kVK_F6), flags: .function, typed: "")?.text, "F6")
    }

    func testSurvivesBeingSaved() throws {
        let s = try XCTUnwrap(Shortcut(code: UInt16(kVK_ANSI_K), flags: [.option, .capsLock, .command], typed: "k"))
        XCTAssertEqual(try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(s)), s)
        XCTAssertEqual(s.carbon, UInt32(optionKey | cmdKey), "caps lock is not part of it")
    }
}
