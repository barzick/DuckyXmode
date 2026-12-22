import AppKit
import DuckyCore
import SwiftUI
import UniformTypeIdentifiers

struct AlertsView: View {
    @Environment(AlertCenter.self) private var alerts
    @Environment(AlertSources.self) private var sources

    var body: some View {
        @Bindable var alerts = alerts
        Form {
            Section {
                Toggle("Alertes lumineuses", isOn: $alerts.settings.enabled)
                Button("Arrêter l'alerte en cours") { alerts.stop() }
            }
            ForEach(AssistantKind.allCases) { kind in
                Section(kind.name) {
                    ForEach(events(of: kind)) { event in
                        RuleRow(title: event.name, rule: rule(kind, event))
                    }
                }
            }
            Section {
                ForEach($alerts.settings.apps) { $app in
                    RuleRow(title: app.name, rule: $app.rule) {
                        alerts.settings.apps.removeAll { $0.bundleID == app.bundleID }
                    }
                }
                RuleRow(title: "Toutes les autres apps", rule: $alerts.settings.otherApps)
                HStack {
                    Button("Ajouter une app…", action: chooseApp)
                    if !alerts.recentApps.isEmpty {
                        Menu("Apps récentes") {
                            ForEach(alerts.recentApps, id: \.self) { id in
                                Button(AppNames.name(for: id) ?? id) { add(bundleID: id, name: AppNames.name(for: id) ?? id) }
                            }
                        }
                        .fixedSize()
                    }
                }
            } header: {
                Text("Notifications des apps")
            } footer: {
                if sources.notificationStatus != .running {
                    Text("Inactif pour l'instant : l'accès aux notifications se règle dans Connexions.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Section("Derniers événements") {
                if alerts.log.isEmpty { Text("Rien reçu pour l'instant.").foregroundStyle(.secondary) }
                ForEach(alerts.log) { entry in
                    LabeledContent(entry.text) { Text(entry.date, style: .time) }
                }
            }
        }
        .formStyle(.grouped)
    }

    /// DeepSeek's files are only read for the end of a turn.
    private func events(of kind: AssistantKind) -> [AssistantEvent] { kind == .deepseek ? [.done, .error] : AssistantEvent.allCases }

    private func rule(_ kind: AssistantKind, _ event: AssistantEvent) -> Binding<AlertRule> {
        Binding(get: { alerts.settings.rule(kind, event) },
                set: { alerts.settings.assistants[AlertSettings.key(kind, event)] = $0 })
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        add(bundleID: id, name: url.deletingPathExtension().lastPathComponent)
    }

    private func add(bundleID: String, name: String) {
        guard !alerts.settings.apps.contains(where: { $0.bundleID == bundleID }) else { return }
        alerts.settings.apps.append(AppAlertRule(bundleID: bundleID, name: name,
                                                 rule: AlertRule(style: AlertStyle(pattern: .doubleBlink, color: RGB(0, 200, 255)))))
    }
}

enum AppNames {
    static func name(for bundleID: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.deletingPathExtension().lastPathComponent
    }
}
