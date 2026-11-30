import SwiftUI
import UniformTypeIdentifiers
import os

enum MemphisPalette {
    static let ink = Color(red: 0.14, green: 0.09, blue: 0.24)
    static let pink = Color(red: 1, green: 0.28, blue: 0.65)
    static let aqua = Color(red: 0.27, green: 0.89, blue: 0.87)
    static let yellow = Color(red: 1, green: 0.87, blue: 0.35)
    static let violet = Color(red: 0.55, green: 0.37, blue: 0.98)

    static func panel(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.16, green: 0.11, blue: 0.25) : Color(red: 0.95, green: 0.92, blue: 1)
    }

    static func logSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.105, green: 0.085, blue: 0.15) : Color(red: 0.99, green: 0.98, blue: 1)
    }
}

struct MemphisToggleStyle: ToggleStyle {
    var accent: Color

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
                .fontWeight(.semibold)
                .foregroundStyle(configuration.isOn ? MemphisPalette.ink : Color.primary)
                .frame(minWidth: 26, minHeight: 22)
                .padding(.horizontal, 5)
                .background(configuration.isOn ? accent : Color.primary.opacity(0.09), in: shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.16)) }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.checkbox)
        }
    }
}

struct MemphisStripe: View {
    var body: some View {
        Canvas { context, size in
            guard size.height > 0 else { return }
            let colors = [MemphisPalette.pink, MemphisPalette.aqua, MemphisPalette.yellow, MemphisPalette.violet]
            let stripeWidth = size.height * 4
            for index in 0..<Int(ceil(size.width / stripeWidth)) {
                let rect = CGRect(x: CGFloat(index) * stripeWidth, y: 0, width: stripeWidth, height: size.height)
                context.fill(Path(rect), with: .color(colors[index % colors.count]))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct MemphisWelcome: View {
    static let size = CGSize(width: 720, height: 580)
    static let minimumSize = CGSize(width: 580, height: 440)
    @State private var dropTargeted = false
    let openFiles: () -> Void
    let openLocation: (LogLocation.Destination) -> Void
    let openDroppedFiles: ([URL]) -> Void

    var body: some View {
        VStack(spacing: 0) {
            hero
                .frame(height: 176)
            MemphisStripe()
            LogLocationsView(open: openLocation)
        }
        .frame(minWidth: Self.minimumSize.width, idealWidth: Self.size.width, maxWidth: .infinity,
               minHeight: Self.minimumSize.height, idealHeight: Self.size.height, maxHeight: .infinity)
        .overlay {
            if dropTargeted {
                ZStack {
                    MemphisPalette.ink.opacity(0.28)
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(MemphisPalette.yellow, style: StrokeStyle(lineWidth: 3, dash: [9, 6]))
                        .padding(9)
                    Label("Drop files to open or a folder to browse", systemImage: "arrow.down.doc")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(MemphisPalette.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(MemphisPalette.yellow, in: Capsule())
                }
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: loadDroppedFiles)
    }

    private func loadDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        let loaded = OSAllocatedUnfairLock(initialState: [Int: URL]())
        let group = DispatchGroup()
        for (index, provider) in fileProviders.enumerated() {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { loaded.withLock { $0[index] = url } }
                group.leave()
            }
        }
        let providerCount = fileProviders.count
        group.notify(queue: .main) {
            let urls = loaded.withLock { files in (0..<providerCount).compactMap { files[$0] } }
            openDroppedFiles(urls)
        }
        return true
    }

    private var hero: some View {
        HStack(spacing: 0) {
            MemphisArtwork()
                .frame(width: 210)
                .accessibilityHidden(true)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 12) {
                Text("LogBop")
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .tracking(-2.2)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(MemphisPalette.pink)
                    .accessibilityAddTraits(.isHeader)

                Text("Search logs, inspect stack traces, and follow new entries live.")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: openFiles) {
                    Label("Open Log Files…", systemImage: "folder")
                        .fontWeight(.semibold)
                        .foregroundStyle(MemphisPalette.ink)
                }
                .buttonStyle(.borderedProminent)
                .tint(MemphisPalette.yellow)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 4)
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .background(MemphisPalette.ink)
    }
}

/// Bold graphics for the welcome window, drawn in the same palette as the controls.
private struct MemphisArtwork: View {
    var body: some View {
        Canvas { context, size in
            let width = size.width
            let height = size.height
            let ink = MemphisPalette.ink
            let aqua = MemphisPalette.aqua
            let pink = MemphisPalette.pink
            let yellow = MemphisPalette.yellow

            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(aqua))
            let tile = max(9, width * 0.05)
            for row in 0..<4 {
                for column in 0..<5 where (row + column).isMultiple(of: 2) {
                    let tileRect = CGRect(x: CGFloat(column) * tile, y: CGFloat(row) * tile, width: tile, height: tile)
                    context.fill(Path(tileRect), with: .color(ink))
                }
            }

            let sunDiameter = width * 0.2
            let sunRect = CGRect(x: width * 0.66, y: height * 0.08, width: sunDiameter, height: sunDiameter)
            let sun = Path(ellipseIn: sunRect)
            context.fill(sun, with: .color(yellow))
            context.stroke(sun, with: .color(ink), lineWidth: max(2, width * 0.012))
            let zigzagWidth = max(3, width * 0.02)
            let zigzagY = max(height * 0.27, tile * 4 + height * 0.055 + zigzagWidth / 2)
            let zigzag = Path { path in
                path.addLines([CGPoint(x: width * 0.11, y: zigzagY),
                               CGPoint(x: width * 0.16, y: zigzagY - height * 0.055),
                               CGPoint(x: width * 0.22, y: zigzagY),
                               CGPoint(x: width * 0.27, y: zigzagY - height * 0.055),
                               CGPoint(x: width * 0.33, y: zigzagY)])
            }
            context.stroke(zigzag, with: .color(pink), style: StrokeStyle(lineWidth: zigzagWidth, lineCap: .round, lineJoin: .round))

            let panel = CGRect(x: width * 0.15, y: height * 0.30, width: width * 0.65, height: height * 0.46)
            context.fill(Path(roundedRect: panel.offsetBy(dx: width * 0.033, dy: height * 0.04), cornerRadius: 12), with: .color(pink))
            context.fill(Path(roundedRect: panel, cornerRadius: 12), with: .color(ink))
            for (index, line) in [(0.43, aqua), (0.58, yellow), (0.31, pink)].enumerated() {
                let stroke = CGRect(x: panel.minX + panel.width * 0.14,
                                    y: panel.minY + panel.height * (0.22 + CGFloat(index) * 0.22),
                                    width: panel.width * line.0, height: max(5, panel.height * 0.07))
                context.fill(Path(roundedRect: stroke, cornerRadius: stroke.height / 2), with: .color(line.1))
            }

            let wedge = Path { path in
                path.addLines([CGPoint(x: width * 0.66, y: height), CGPoint(x: width, y: height * 0.67),
                               CGPoint(x: width, y: height)])
                path.closeSubpath()
            }
            context.fill(wedge, with: .color(yellow))
            for index in 0..<3 {
                let dotDiameter = max(5, width * 0.03)
                let dot = CGRect(x: width * (0.13 + CGFloat(index) * 0.075), y: height * 0.88, width: dotDiameter, height: dotDiameter)
                context.fill(Path(ellipseIn: dot), with: .color(ink))
            }
        }
    }
}
