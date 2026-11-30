import AppKit
import SwiftUI

/// SwiftUI's native macOS list can draw its separators through the underlying
/// table grid. Limit the override to the table matching this list.
@MainActor
struct LogListRowSeparators: NSViewRepresentable {
    let count: Int

    func makeNSView(context: Context) -> MarkerView { MarkerView() }

    func updateNSView(_ view: MarkerView, context: Context) {
        view.entryCount = count
        view.updateSeparators()
    }

    static func dismantleNSView(_ view: MarkerView, coordinator: Void) {
        view.stop()
    }

    final class MarkerView: NSView {
        var entryCount = 0
        private let style = GridStyle()
        private var isActive = true

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if window !== newWindow { style.restore() }
            super.viewWillMove(toWindow: newWindow)
        }

        override func layout() {
            super.layout()
            updateSeparators()
        }

        func stop() {
            isActive = false
            style.restore()
        }

        func updateSeparators() {
            guard isActive else { return }
            if let styled = style.table, styled.window !== window || styled.isHiddenOrHasHiddenAncestor {
                style.restore()
            }
            guard let table = LogListFollowBridge.matchingTable(marker: self, expectedCount: entryCount) else { return }
            style.hide(on: table)
        }
    }

    /// Save the table's prior style and restore it when the option is removed
    /// or the list replaces its backing table.
    @MainActor
    final class GridStyle {
        private(set) weak var table: NSTableView?
        private var original: NSTableView.GridLineStyle = []

        func hide(on table: NSTableView) {
            guard self.table !== table else { return }
            restore()
            original = table.gridStyleMask
            self.table = table
            if !original.isEmpty { table.gridStyleMask = [] }
        }

        func restore() {
            let previousTable = table
            table = nil
            if let previousTable, previousTable.gridStyleMask.isEmpty, !original.isEmpty {
                previousTable.gridStyleMask = original
            }
        }
    }
}
