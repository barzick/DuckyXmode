import DuckyCore
import SwiftUI

/// Same as @State; the Command Line Tools lack the macro plugin behind the macOS 27 SDK's @State.
typealias LocalState = SwiftUI.State

/// Pattern, colours, zone, repeats and speed of an alert, with a moving preview and a test on the keyboard.
struct StyleEditor: View {
    @Environment(AlertCenter.self) private var alerts
    @Environment(LightingController.self) private var controller
    @Binding var style: AlertStyle
    @LocalState private var previewStart = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Motif", selection: $style.pattern) {
                        ForEach(AlertPattern.allCases) { Text($0.name).tag($0) }
                    }
                    Picker("Zone", selection: $style.zone) {
                        ForEach(AlertZone.allCases) { Text($0.name).tag($0) }
                    }
                    ColorPicker("Couleur", selection: color(\.color), supportsOpacity: false)
                    if style.pattern == .alternate {
                        ColorPicker("Deuxième couleur", selection: color(\.secondary), supportsOpacity: false)
                    }
                    Stepper("Répétitions : \(style.repeats)", value: $style.repeats, in: AlertStyle.repeatRange)
                    LabeledContent("Vitesse") { Slider(value: $style.speed, in: AlertStyle.speedRange) }
                }
                .frame(maxWidth: 320)
                VStack(spacing: 8) {
                    TimelineView(.periodic(from: previewStart, by: 1.0 / 20)) { context in
                        KeyboardCanvas(colors: AlertRenderer.frame(style, time: context.date.timeIntervalSince(previewStart)))
                    }
                    .frame(minWidth: 260)
                    Button("Tester sur le clavier") { alerts.test(style) }.disabled(!controller.canControl)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func color(_ path: WritableKeyPath<AlertStyle, RGB>) -> Binding<Color> {
        Binding(get: { Color(style[keyPath: path]) }, set: { style[keyPath: path] = RGB($0) })
    }
}

/// One rule: colour dot, name, switch, and its editor when opened.
struct RuleRow: View {
    let title: String
    @Binding var rule: AlertRule
    var onDelete: (() -> Void)?
    @LocalState private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button { isOpen.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right").frame(width: 12)
                        Circle().fill(Color(rule.style.color)).frame(width: 12, height: 12)
                        Text(title)
                        Text(rule.style.pattern.name).font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                if let onDelete {
                    Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .help("Supprimer cette règle")
                }
                Toggle("Activer", isOn: $rule.enabled).labelsHidden().toggleStyle(.switch)
            }
            if isOpen { StyleEditor(style: $rule.style) }
        }
    }
}
