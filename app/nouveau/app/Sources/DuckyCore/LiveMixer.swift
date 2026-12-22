import Foundation

/// Where a mode sends its live frames.
@MainActor
public protocol LiveOutput: AnyObject {
    func showLiveFrame(_ colors: [RGB])
    func endLiveFrames()
}

extension LightingController: LiveOutput {}

/// Shares the keyboard between the live modes: alerts win over music, music over the idle sequence. With no
/// layer left, the keyboard goes back to its saved lighting.
@MainActor
public final class LiveMixer {
    public enum Layer: Int, CaseIterable, Sendable {
        case idle, music, alert
    }

    private final class Output: LiveOutput {
        weak var mixer: LiveMixer?
        let layer: Layer

        init(mixer: LiveMixer, layer: Layer) {
            self.mixer = mixer
            self.layer = layer
        }

        func showLiveFrame(_ colors: [RGB]) { mixer?.set(colors, for: layer) }
        func endLiveFrames() { mixer?.set(nil, for: layer) }
    }

    private let target: LiveOutput
    private var frames: [Layer: [RGB]] = [:]

    public init(target: LiveOutput) {
        self.target = target
    }

    public func output(for layer: Layer) -> LiveOutput { Output(mixer: self, layer: layer) }

    /// What shows under the alerts, if a live mode is running.
    public var belowAlerts: [RGB]? { frames[.music] ?? frames[.idle] }

    private func set(_ colors: [RGB]?, for layer: Layer) {
        if colors == nil && frames[layer] == nil { return }
        let top = frames.keys.map(\.rawValue).max() ?? -1
        frames[layer] = colors
        if let colors, layer.rawValue >= top {
            target.showLiveFrame(colors)
        } else if colors == nil, layer.rawValue == top {
            if let next = Layer.allCases.reversed().compactMap({ frames[$0] }).first {
                target.showLiveFrame(next)
            } else {
                target.endLiveFrames()
            }
        }
    }
}
