import CoreGraphics
import Foundation
import Observation

public enum IdleAnimation: String, Codable, CaseIterable, Identifiable, Sendable {
    case aurora, rainbow, breathing, comet, stars, rain, fire, off

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .aurora: return "Aurore"
        case .rainbow: return "Arc-en-ciel"
        case .breathing: return "Respiration"
        case .comet: return "Comète"
        case .stars: return "Étoiles"
        case .rain: return "Pluie"
        case .fire: return "Feu"
        case .off: return "Éteint"
        }
    }

    public var usesColors: Bool { ![.rainbow, .fire, .off].contains(self) }
}

public struct IdleStep: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var animation: IdleAnimation
    public var color: RGB
    public var secondary: RGB
    public var seconds: Double
    public var speed: Double

    public init(id: UUID = UUID(), animation: IdleAnimation, color: RGB = RGB(0, 120, 255), secondary: RGB = RGB(160, 0, 255), seconds: Double = 30, speed: Double = 1) {
        self.id = id
        self.animation = animation
        self.color = color
        self.secondary = secondary
        self.seconds = seconds
        self.speed = speed
    }
}

public struct IdleSettings: Codable, Equatable, Sendable {
    public var enabled = false
    public var delayMinutes = 5.0
    public var brightness = 0.6
    public var steps: [IdleStep] = [
        IdleStep(animation: .aurora, color: RGB(0, 255, 120), secondary: RGB(120, 0, 255)),
        IdleStep(animation: .stars, color: RGB(255, 255, 255), secondary: RGB(0, 60, 255)),
        IdleStep(animation: .comet, color: RGB(0, 200, 255), secondary: RGB(0, 0, 40)),
        IdleStep(animation: .fire),
    ]

    public init() {}

    /// The step on screen `time` seconds into the sequence, which loops.
    public func step(at time: Double) -> (step: IdleStep, local: Double)? {
        guard !steps.isEmpty else { return nil }
        let lengths = steps.map { max(1, $0.seconds) }
        var t = max(0, time).truncatingRemainder(dividingBy: lengths.reduce(0, +))
        for (step, length) in zip(steps, lengths) {
            if t < length { return (step, t) }
            t -= length
        }
        return (steps[0], 0)
    }
}

public enum IdleRenderer {
    /// A stable pseudo-random number in 0..<1.
    static func noise(_ a: Int, _ b: Int) -> Double {
        var h = UInt64(bitPattern: Int64(a &* 73_856_093 ^ b &* 19_349_663)) &+ 0x9E37_79B9_7F4A_7C15
        h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((h ^ (h >> 31)) % 10_000) / 10_000
    }

    public static func frame(_ step: IdleStep, time: Double, brightness: Double = 1) -> [RGB] {
        let t = max(0, time) * max(0.2, min(3, step.speed))
        let fade = min(1, max(0, time) / 1.2) // each step comes in gently
        return KeyboardLayout.keys.map { key in
            let x = key.x + key.width / 2, y = key.y + key.height / 2
            let color: RGB
            switch step.animation {
            case .off: color = .black
            case .aurora:
                let mix = 0.5 + 0.5 * sin(x * 0.45 + t * 0.7 + sin(y * 0.9 + t * 0.4))
                let level = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(x * 0.3 - t * 0.5 + y * 0.6), 1.5)
                color = step.color.mixed(with: step.secondary, amount: mix).dimmed(level)
            case .rainbow:
                let hue = (x / KeyboardLayout.width + y * 0.04 - t * 0.12).truncatingRemainder(dividingBy: 1)
                color = RGB(hue: UInt8(min(255, (hue < 0 ? hue + 1 : hue) * 256)), saturation: 255, value: 255)
            case .breathing:
                let level = pow(sin(.pi * t / 4), 2)
                color = (Int(t / 4) % 2 == 0 ? step.color : step.secondary).dimmed(level)
            case .comet:
                let length = KeyboardLayout.width + 8
                let head = (t * 7).truncatingRemainder(dividingBy: length)
                let behind = head - x
                let row = Int(t * 7 / length) % 5
                let near = AlertRenderer.bell(y, Double(row) + 0.5, 1.1)
                let tail = behind >= -0.5 ? exp(-max(0, behind) * 0.45) : 0
                color = step.secondary.mixed(with: step.color, amount: tail * near)
            case .stars:
                let slot = t / 2.5 + noise(key.id, 1)
                let shine = noise(key.id, Int(slot)) > 0.72 ? pow(sin(.pi * (slot - floor(slot))), 2) : 0
                color = step.secondary.dimmed(0.12).mixed(with: step.color, amount: shine)
            case .rain:
                let column = Int(x), phase = t * 0.8 + noise(column, 7) * 5
                let drop = (phase - floor(phase)) * 9 - 1
                let level = drop >= y - 0.5 ? exp(-(drop - y + 0.5) * 0.9) : 0
                color = step.secondary.dimmed(0.1).mixed(with: step.color, amount: noise(column, Int(phase)) > 0.35 ? level : 0)
            case .fire:
                let frame = t * 6, i = Int(frame), f = frame - Double(i)
                let flicker = noise(key.id, i) * (1 - f) + noise(key.id, i + 1) * f
                let heat = max(0, min(1, y / KeyboardLayout.height * 0.85 + flicker * 0.55 - 0.15))
                color = heat < 0.5 ? RGB(255, 20, 0).dimmed(heat * 2) : RGB(255, 20, 0).mixed(with: RGB(255, 190, 20), amount: heat * 2 - 1)
            }
            return color.dimmed(fade * max(0, min(1, brightness)))
        }
    }
}

/// Plays the idle sequence when neither keyboard nor mouse has been used for a while.
@MainActor
@Observable
public final class IdleMode {
    public var settings: IdleSettings {
        didSet { if settings != oldValue { store.save(settings) } }
    }
    public private(set) var isPlaying = false
    /// Set by "Essayer maintenant": plays until the next key or mouse move after a short grace time.
    private var previewSince: Date?

    private let store: JSONStore<IdleSettings>
    private let output: LiveOutput
    private let idleSeconds: () -> Double
    private var startedAt: Date?
    private var loop: Task<Void, Never>?

    public nonisolated static func systemIdleSeconds() -> Double {
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }

    public init(output: LiveOutput, store: JSONStore<IdleSettings>, idleSeconds: @escaping () -> Double = IdleMode.systemIdleSeconds) {
        self.output = output
        self.store = store
        self.idleSeconds = idleSeconds
        settings = store.load() ?? IdleSettings()
    }

    public func start() {
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tick()
                try? await Task.sleep(nanoseconds: self.isPlaying ? 50_000_000 : 500_000_000)
            }
        }
    }

    public func preview() { previewSince = Date() }

    public func stop() {
        loop?.cancel()
        loop = nil
        end()
    }

    func tick(now: Date = Date()) {
        let idle = idleSeconds()
        if let since = previewSince {
            let elapsed = now.timeIntervalSince(since)
            if elapsed > 1.5 && idle < elapsed - 1.5 { previewSince = nil }
        }
        let wanted = previewSince != nil || (settings.enabled && idle >= max(0.5, settings.delayMinutes) * 60)
        guard wanted else {
            end()
            return
        }
        let start = startedAt ?? now
        startedAt = start
        guard let (step, local) = settings.step(at: now.timeIntervalSince(start)) else {
            end()
            return
        }
        isPlaying = true
        output.showLiveFrame(IdleRenderer.frame(step, time: local, brightness: settings.brightness))
    }

    private func end() {
        if startedAt != nil { output.endLiveFrames() }
        startedAt = nil
        if isPlaying { isPlaying = false }
    }
}
