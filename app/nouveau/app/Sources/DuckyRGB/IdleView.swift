import DuckyCore
import SwiftUI

struct IdleView: View {
    @Environment(IdleMode.self) private var idle
    @Environment(LightingController.self) private var controller

    var body: some View {
        @Bindable var idle = idle
        Form {
            Section {
                Toggle("Séquence au repos", isOn: $idle.settings.enabled)
                Stepper("Démarre après \(Int(idle.settings.delayMinutes)) min sans clavier ni souris",
                        value: $idle.settings.delayMinutes, in: 1...60)
                LabeledContent("Luminosité") { Slider(value: $idle.settings.brightness, in: 0.05...1) }
                Button("Essayer maintenant") { idle.preview() }
                    .disabled(!controller.canControl || idle.settings.steps.isEmpty)
            } footer: {
                Text("S'arrête dès que tu touches au clavier ou à la souris. Les alertes et la musique passent par-dessus.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Étapes, jouées en boucle") {
                ForEach($idle.settings.steps) { $step in
                    IdleStepRow(step: $step, isFirst: step.id == idle.settings.steps.first?.id,
                                moveUp: { move(step.id) },
                                delete: { idle.settings.steps.removeAll { $0.id == step.id } })
                }
                Button("Ajouter une étape") { idle.settings.steps.append(IdleStep(animation: .breathing)) }
            }
        }
        .formStyle(.grouped)
    }

    private func move(_ id: UUID) {
        guard let i = idle.settings.steps.firstIndex(where: { $0.id == id }), i > 0 else { return }
        idle.settings.steps.swapAt(i, i - 1)
    }
}

private struct IdleStepRow: View {
    @Binding var step: IdleStep
    let isFirst: Bool
    let moveUp: () -> Void
    let delete: () -> Void
    @LocalState private var isOpen = false
    @LocalState private var start = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { isOpen.toggle() } label: {
                    HStack {
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right").frame(width: 12)
                        Text(step.animation.name)
                        Text("\(Int(step.seconds)) s").font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                Button(action: moveUp) { Image(systemName: "arrow.up") }.buttonStyle(.borderless).disabled(isFirst).help("Monter")
                Button(role: .destructive, action: delete) { Image(systemName: "trash") }.buttonStyle(.borderless).help("Supprimer")
            }
            if isOpen {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Animation", selection: Binding(get: { step.animation }, set: { step.animation = $0 })) {
                            ForEach(IdleAnimation.allCases) { Text($0.name).tag($0) }
                        }
                        if step.animation.usesColors {
                            ColorPicker("Couleur", selection: color(\.color), supportsOpacity: false)
                            ColorPicker("Deuxième couleur", selection: color(\.secondary), supportsOpacity: false)
                        }
                        Stepper("Durée : \(Int(step.seconds)) s", value: $step.seconds, in: 5...600, step: 5)
                        LabeledContent("Vitesse") { Slider(value: $step.speed, in: 0.3...2.5) }
                    }
                    .frame(maxWidth: 320)
                    TimelineView(.periodic(from: start, by: 1.0 / 15)) { context in
                        KeyboardCanvas(colors: IdleRenderer.frame(step, time: context.date.timeIntervalSince(start)))
                    }
                    .frame(minWidth: 260)
                }
            }
        }
    }

    private func color(_ path: WritableKeyPath<IdleStep, RGB>) -> Binding<Color> {
        Binding(get: { Color(step[keyPath: path]) }, set: { step[keyPath: path] = RGB($0) })
    }
}

struct MusicView: View {
    var body: some View {
        Form {
            Section {
                AudioModeSection()
            } footer: {
                Text("Suit tout ce que joue le Mac (Spotify, navigateur…), casque compris. macOS demande l'autorisation la première fois. "
                    + "Après 3 secondes de silence, l'éclairage normal revient.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
