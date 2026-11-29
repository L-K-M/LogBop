import SwiftUI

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

/// A tiny live "bop meter" for the status bar, animating with the entry rate.
/// Static bars when the user prefers reduced motion.
struct BopMeter: View {
    var rate: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let level = min(1, rate / 200)
        Group {
            if reduceMotion {
                bars(level: level, phase: 0)
            } else {
                TimelineView(.animation(minimumInterval: 0.15)) { context in
                    bars(level: level, phase: context.date.timeIntervalSince1970)
                }
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    private func bars(level: Double, phase: TimeInterval) -> some View {
        let colors = [MemphisPalette.pink, MemphisPalette.aqua, MemphisPalette.yellow, MemphisPalette.violet]
        return HStack(spacing: 2) {
            ForEach(0..<4) { index in
                let wave = reduceMotion ? 1 : (0.55 + 0.45 * sin(phase * 5 + Double(index) * 1.7))
                RoundedRectangle(cornerRadius: 1)
                    .fill(colors[index])
                    .frame(width: 3, height: max(2, 10 * level * wave))
            }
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
    let openFiles: () -> Void
    let openLocation: (LogLocation.Destination) -> Void

    var body: some View {
        VStack(spacing: 0) {
            hero
                .frame(height: 220)
            MemphisStripe()
            LogLocationsView(open: openLocation)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var hero: some View {
        HStack(spacing: 0) {
            MemphisArtwork()
                .frame(width: 240)
                .accessibilityHidden(true)
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 12) {
                Text("LogBop")
                    .font(.system(size: 48, weight: .black, design: .rounded))
                    .tracking(-2.4)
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
            for row in 0..<4 {
                for column in 0..<5 where (row + column).isMultiple(of: 2) {
                    let tile = CGRect(x: CGFloat(column) * 12, y: CGFloat(row) * 12, width: 12, height: 12)
                    context.fill(Path(tile), with: .color(ink))
                }
            }

            let sun = Path(ellipseIn: CGRect(x: 157, y: 16, width: 47, height: 47))
            context.fill(sun, with: .color(yellow))
            context.stroke(sun, with: .color(ink), lineWidth: 3)
            let upperZigzag = Path { path in
                path.addLines([CGPoint(x: 26, y: 63), CGPoint(x: 38, y: 51), CGPoint(x: 52, y: 63),
                               CGPoint(x: 64, y: 51), CGPoint(x: 77, y: 63)])
            }
            context.stroke(upperZigzag, with: .color(pink), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))

            let panel = CGRect(x: 36, y: height / 2 - 45, width: 155, height: 102)
            context.fill(Path(roundedRect: panel.offsetBy(dx: 8, dy: 9), cornerRadius: 13), with: .color(pink))
            context.fill(Path(roundedRect: panel, cornerRadius: 13), with: .color(ink))
            for (index, line) in [(67.0, aqua), (91.0, yellow), (48.0, pink)].enumerated() {
                let stroke = CGRect(x: panel.minX + 22, y: panel.minY + 24 + CGFloat(index) * 22, width: line.0, height: 7)
                context.fill(Path(roundedRect: stroke, cornerRadius: 3.5), with: .color(line.1))
            }

            let wedge = Path { path in
                path.addLines([CGPoint(x: width - 81, y: height), CGPoint(x: width, y: height - 72),
                               CGPoint(x: width, y: height)])
                path.closeSubpath()
            }
            context.fill(wedge, with: .color(yellow))
            for index in 0..<3 {
                let dot = CGRect(x: 31 + CGFloat(index) * 18, y: height - 27, width: 7, height: 7)
                context.fill(Path(ellipseIn: dot), with: .color(ink))
            }
        }
    }
}
