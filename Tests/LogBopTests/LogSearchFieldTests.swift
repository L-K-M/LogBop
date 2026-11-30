import AppKit
import LogViewerUI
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
}
