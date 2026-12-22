import AppKit
import DuckyCore
import SwiftUI

struct ConnectionsView: View {
    @Environment(AlertSources.self) private var sources
    @LocalState private var installed: Set<AssistantKind> = []
    @LocalState private var problems: [AssistantKind: String] = [:]

    private var hookPath: String? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/ducky-agent-hook")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url.path : nil
    }

    var body: some View {
        Form {
            Section {
                ForEach(AssistantKind.allCases) { kind in row(kind) }
            } header: {
                Text("Assistants IA")
            } footer: {
                Text("Connecter ajoute une ligne au fichier de réglages de l'assistant et garde une copie de l'original (.ducky-backup). "
                    + "L'app ne reçoit que « terminé », « attend » ou « erreur », jamais tes échanges.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Notifications macOS") {
                LabeledContent("Accès", value: statusText)
                if sources.notificationStatus != .running {
                    Text("Ajoute Ducky RGB dans Accès complet au disque, puis relance l'app. "
                        + "Elle lit seulement quelle app a envoyé une notification, pas son contenu.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Ouvrir les réglages") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) }
                        }
                        Button("Montrer l'app dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
    }

    @ViewBuilder private func row(_ kind: AssistantKind) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle().fill(Color(kind.defaultColor)).frame(width: 10, height: 10)
                Text(kind.name)
                Spacer()
                if kind == .deepseek {
                    Text(DeepSeekWatcher.isInstalled ? "Automatique" : "Non détecté").foregroundStyle(.secondary)
                } else if installed.contains(kind) {
                    Label("Connecté", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Button("Déconnecter") { change(kind, install: false) }
                } else {
                    Button("Connecter") { change(kind, install: true) }.disabled(hookPath == nil)
                }
            }
            if let hint = hint(kind) { Text(hint).font(.caption).foregroundStyle(.secondary) }
            if let problem = problems[kind] { Text(problem).font(.caption).foregroundStyle(.red) }
        }
    }

    private func hint(_ kind: AssistantKind) -> String? {
        switch kind {
        case .claude: return "Valable pour les nouvelles sessions Claude Code sur ce Mac."
        case .codex: return "Après connexion, approuve le hook dans ChatGPT : Settings > Hooks. Sans cela, il est ignoré."
        case .antigravity: return "Signale la fin d'une tâche ou une erreur. Relance Antigravity après connexion."
        case .vibe: return "Valable pour les nouvelles conversations de code."
        case .deepseek: return "Lit les fins de tâche dans ses fichiers de session, sans rien modifier."
        }
    }

    private var statusText: String {
        switch sources.notificationStatus {
        case .starting: return "Démarrage…"
        case .running: return "Actif"
        case .noAccess: return "Autorisation manquante"
        case .failed(let message): return message
        }
    }

    private func refresh() {
        guard let hookPath else { return }
        installed = Set(AssistantKind.allCases.filter { kind in
            AssistantHooks.fileURL(for: kind).map { AssistantHooks.isInstalled(kind, hookPath: hookPath, file: $0) } ?? false
        })
    }

    private func change(_ kind: AssistantKind, install: Bool) {
        guard let file = AssistantHooks.fileURL(for: kind) else { return }
        do {
            if install, let hookPath {
                try AssistantHooks.install(kind, hookPath: hookPath, file: file)
            } else {
                try AssistantHooks.uninstall(kind, file: file)
            }
            problems[kind] = nil
        } catch HookInstaller.Failure.invalidSettings {
            problems[kind] = "\(file.lastPathComponent) n'est pas lisible : rien n'a été modifié."
        } catch {
            problems[kind] = "Modification impossible : \(error.localizedDescription)"
        }
        refresh()
    }
}
