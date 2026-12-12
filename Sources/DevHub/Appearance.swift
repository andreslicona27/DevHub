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
