import AppKit
import SwiftUI

@MainActor
struct LogListRowSeparatorHider: NSViewRepresentable {
    var count: Int

    func makeNSView(context: Context) -> MarkerView { MarkerView() }

    func updateNSView(_ view: MarkerView, context: Context) { view.count = count }

    final class MarkerView: NSView {
        var count = 0 {
            didSet { hideSeparatorsIfNeeded() }
        }
        private weak var styled: NSTableView?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            hideSeparatorsIfNeeded()
        }

        private func hideSeparatorsIfNeeded() {
            guard let table = LogListFollowBridge.matchingTable(marker: self, expectedCount: count), table !== styled else { return }
            table.gridStyleMask = []
            styled = table
        }
    }
}
