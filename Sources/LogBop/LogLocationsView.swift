import SwiftUI

struct LogLocationsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var locations: [LogLocation] = [.console]
    @State private var loading = true
    let open: (LogLocation.Destination) -> Void

    var body: some View {
        GeometryReader { geometry in
            if geometry.size.width >= 620 {
                HStack(spacing: 0) {
                    column(.system, accent: MemphisPalette.aqua)
                    Divider()
                    column(.apps, accent: MemphisPalette.pink)
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        section(.system, accent: MemphisPalette.aqua)
                        Divider()
                        section(.apps, accent: MemphisPalette.pink)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .background(MemphisPalette.logSurface(colorScheme))
        .task {
            let locations = await Task.detached(priority: .utility) { LogLocation.available() }.value
            guard !Task.isCancelled else { return }
            self.locations = locations
            loading = false
        }
    }

    private func column(_ group: LogLocation.Group, accent: Color) -> some View {
        VStack(spacing: 0) {
            header(group, accent: accent)
            ScrollView {
                rows(group, accent: accent)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func section(_ group: LogLocation.Group, accent: Color) -> some View {
        VStack(spacing: 0) {
            header(group, accent: accent)
            rows(group, accent: accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func header(_ group: LogLocation.Group, accent: Color) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(accent)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(group.rawValue)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MemphisPalette.panel(colorScheme))
    }

    private func rows(_ group: LogLocation.Group, accent: Color) -> some View {
        let rows = locations.filter { $0.group == group }
        let emptyMessage = group == .system
            ? "No readable macOS log locations were found."
            : "No known app log locations on this Mac."
        return LazyVStack(spacing: 4) {
            ForEach(rows) { location in
                LogLocationButton(location: location, accent: accent) { open(location.destination) }
            }
            if rows.isEmpty && !loading {
                Text(emptyMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(7)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 4)
    }
}

private struct LogLocationButton: View {
    let location: LogLocation
    let accent: Color
    let action: () -> Void

    @State private var hovering = false

    private var symbol: String {
        switch location.destination {
        case .file: return "doc.text"
        case .folder: return "folder"
        case .console: return "terminal"
        }
    }

    private var verb: String {
        switch location.destination {
        case .file: return "Open"
        case .folder: return "Browse"
        case .console: return "Open Console"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MemphisPalette.ink)
                    .frame(width: 27, height: 27)
                    .background(accent, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(location.title).font(.callout.weight(.semibold))
                    Text(location.detail)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .truncationMode(.middle)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(verb)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(7)
            .background(hovering ? accent.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(location.help)
        .accessibilityLabel(location.destination == .console ? "Open unified log in Console" : "\(verb) \(location.title)")
        .accessibilityHint(location.help)
    }
}
