import SwiftUI

/// Shared colors and controls keep the dashboard, editor, and settings consistent.
enum HubTheme {
    static let background = Color(red: 0.044, green: 0.052, blue: 0.070)
    static let surface = Color(red: 0.078, green: 0.090, blue: 0.116)
    static let raised = Color(red: 0.105, green: 0.121, blue: 0.151)
    static let text = Color(red: 0.93, green: 0.94, blue: 0.96)
    static let secondary = Color(red: 0.62, green: 0.66, blue: 0.73)
    static let border = Color.white.opacity(0.08)
}

enum HubButtonKind { case primary, secondary, quiet }
struct HubButtonStyle: ButtonStyle {
    var kind: HubButtonKind = .secondary
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        HubButtonSurface(configuration: configuration, kind: kind, compact: compact)
    }
}
private struct HubButtonSurface: View {
    let configuration: ButtonStyleConfiguration
    let kind: HubButtonKind
    let compact: Bool
    @Environment(\.isEnabled) private var enabled
    @StoredState<Bool> private var hovered = false
    private var fill: Color {
        if !enabled { return Color.white.opacity(0.025) }
        if kind == .primary { return accent.opacity(configuration.isPressed ? 0.75 : (hovered ? 1 : 0.9)) }
        return Color.white.opacity(configuration.isPressed ? 0.09 : (hovered ? 0.075 : (kind == .quiet ? 0 : 0.04)))
    }
    var body: some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(enabled ? HubTheme.text : HubTheme.secondary.opacity(0.4))
            .padding(.horizontal, compact ? 9 : 13).padding(.vertical, compact ? 8 : 10)
            .background(fill, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(kind == .primary || kind == .quiet ? .clear : (hovered && enabled ? accent.opacity(0.5) : Color.white.opacity(0.07))))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .onHover { hovered = $0 }
    }
}
struct HubTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 11).padding(.vertical, 10)
            .background(Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(HubTheme.border))
    }
}
struct HubSectionTitle: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(HubTheme.text)
            if !subtitle.isEmpty { Text(subtitle).font(.system(size: 12)).foregroundStyle(HubTheme.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

struct CountsPanelDecoration: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [accent.opacity(0.20), accent.opacity(0.025), HubTheme.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { context, size in
                var grid = Path()
                for x in stride(from: CGFloat(0), through: size.width, by: 24) {
                    grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: CGFloat(0), through: size.height, by: 24) {
                    grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(grid, with: .color(accent.opacity(0.065)), lineWidth: 0.5)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 12)).allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ProjectCardMotion: ViewModifier {
    let busy: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StoredState<Bool> private var hovered = false
    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .fill(LinearGradient(colors: [accent.opacity(0.055), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .padding(1).opacity(hovered ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: hovered)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .overlay {
                GeometryReader { geometry in
                    let radius: CGFloat = 13
                    let perimeter = 2 * (geometry.size.width + geometry.size.height - 4) - 8 * radius + 2 * .pi * radius
                    CardAccentPath()
                        .trim(from: 0, to: hovered ? 1 : min(1, 28 / max(1, perimeter)))
                        .stroke(LinearGradient(colors: [accent.opacity(0.8), accent.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .animation(reduceMotion ? nil : .easeInOut(duration: hovered ? 0.65 : 0.35), value: hovered)
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
            .overlay {
                if busy {
                    if reduceMotion {
                        RoundedRectangle(cornerRadius: 14).inset(by: 1).strokeBorder(accent.opacity(0.7), lineWidth: 1.5)
                            .allowsHitTesting(false).accessibilityLabel("Workspace operation in progress")
                    } else {
                        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                            let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                            RoundedRectangle(cornerRadius: 14).inset(by: 1)
                                .strokeBorder(AngularGradient(colors: [accent.opacity(0.08), accent.opacity(0.15), accent, accent.opacity(0.08)], center: .center, angle: .degrees(phase * 360)), lineWidth: 1.8)
                        }.allowsHitTesting(false).accessibilityLabel("Workspace operation in progress")
                    }
                }
            }
            .onHover { hovered = $0 }
    }
}

/// Begins at the existing top accent, allowing that same segment to grow and retract.
private struct CardAccentPath: Shape {
    func path(in rect: CGRect) -> Path {
        let frame = rect.insetBy(dx: 1, dy: 1)
        let r: CGFloat = min(13, frame.width / 2, frame.height / 2)
        let start = CGPoint(x: frame.minX + 18, y: frame.minY)
        var path = Path()
        path.move(to: start)
        path.addLine(to: CGPoint(x: frame.maxX - r, y: frame.minY))
        path.addArc(center: CGPoint(x: frame.maxX - r, y: frame.minY + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY - r))
        path.addArc(center: CGPoint(x: frame.maxX - r, y: frame.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: frame.minX + r, y: frame.maxY))
        path.addArc(center: CGPoint(x: frame.minX + r, y: frame.maxY - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: frame.minX, y: frame.minY + r))
        path.addArc(center: CGPoint(x: frame.minX + r, y: frame.minY + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.addLine(to: start)
        return path
    }
}
