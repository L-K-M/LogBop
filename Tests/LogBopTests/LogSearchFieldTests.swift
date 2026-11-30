import AppKit
@testable import LogViewerUI
import SwiftUI
import XCTest

final class LogSearchFieldTests: XCTestCase {
    @MainActor
    func testEscapeClearsTheSearchBindingAndFieldEditor() {
        var text = "started"
        let search = LogSearchField(text: Binding(get: { text }, set: { text = $0 }), prompt: "Search")
        let delegate: any NSControlTextEditingDelegate = search.makeCoordinator()
        let field = NSSearchField(string: text)
        let editor = NSTextView()
        editor.string = text

        let handled = delegate.control?(field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:)))

        XCTAssertEqual(handled, true)
        XCTAssertTrue(text.isEmpty)
        XCTAssertTrue(field.stringValue.isEmpty)
        XCTAssertTrue(editor.string.isEmpty)
    }

    /// The search field constructs its dynamic menu from this template and
    /// manages the tagged items itself. Wiring the recents item to the field's
    /// action used to crash when the item was activated, because `searched`
    /// received an `NSMenuItem` and read `stringValue`.
    @MainActor
    func testRecentsMenuTaggedItemsAreNotWiredToTheSearchAction() throws {
        let menu = LogSearchField.recentsMenu()
        let recents = try XCTUnwrap(menu.item(withTag: NSSearchField.recentsMenuItemTag))
        XCTAssertNil(recents.action)
        XCTAssertNil(recents.target)

        let clear = try XCTUnwrap(menu.item(withTag: NSSearchField.clearRecentsMenuItemTag))
        XCTAssertNotNil(clear)
        XCTAssertNil(clear.action)
    }

    @MainActor
    func testSearchedUpdatesTheBindingForAFieldAndIgnoresOtherSenders() {
        var text = "kept"
        let search = LogSearchField(text: Binding(get: { text }, set: { text = $0 }), prompt: "Search")
        let coordinator = search.makeCoordinator()

        let field = NSSearchField(string: "query")
        coordinator.searched(field)
        XCTAssertEqual(text, "query")

        coordinator.searched(NSMenuItem(title: "Recents", action: nil, keyEquivalent: ""))
        XCTAssertEqual(text, "query")
    }
}
