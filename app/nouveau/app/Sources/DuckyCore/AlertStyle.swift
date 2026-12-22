import Foundation

public enum AlertPattern: String, Codable, CaseIterable, Identifiable, Sendable {
    case flash, blink, doubleBlink, tripleBlink, sos, heartbeat, breathe, wave, ripple, sweep, alternate

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .flash: return "Flash"
        case .blink: return "Clignotement"
        case .doubleBlink: return "Double clignotement"
        case .tripleBlink: return "Triple clignotement"
        case .sos: return "Code SOS (morse)"
        case .heartbeat: return "Battement de cœur"
        case .breathe: return "Respiration"
        case .wave: return "Vague"
        case .ripple: return "Onde depuis le centre"
        case .sweep: return "Balayage aller-retour"
        case .alternate: return "Deux couleurs alternées"
        }
    }
}

public enum AlertZone: String, Codable, CaseIterable, Identifiable, Sendable {
    case all, top, bottom, left, right, arrows

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .all: return "Tout le clavier"
        case .top: return "Rangée des chiffres"
        case .bottom: return "Rangée du bas"
        case .left: return "Moitié gauche"
        case .right: return "Moitié droite"
        case .arrows: return "Flèches"
        }
    }

    public func contains(_ key: KeyInfo) -> Bool {
        let x = key.x + key.width / 2
        switch self {
        case .all: return true
        case .top: return key.y < 1
        case .bottom: return key.y >= 4
        case .left: return x < KeyboardLayout.width / 2
        case .right: return x >= KeyboardLayout.width / 2
        case .arrows: return ["up", "left", "down", "right"].contains(key.name)
        }
    }
}

public struct AlertStyle: Codable, Hashable, Sendable {
    public static let speedRange = 0.5...1.5
    public static let repeatRange = 1...10

    public var pattern: AlertPattern
    public var color: RGB
    /// Used by `alternate`.
    public var secondary: RGB
    public var repeats: Int
    public var speed: Double
    public var zone: AlertZone

    public init(pattern: AlertPattern, color: RGB, secondary: RGB = RGB(255, 255, 255), repeats: Int = 2, speed: Double = 1, zone: AlertZone = .all) {
        self.pattern = pattern
        self.color = color
        self.secondary = secondary
        self.repeats = repeats
        self.speed = speed
        self.zone = zone
    }
}

/// Alert frames. Blink units never go below 0.17 s: at most about 3 flashes a second, whatever the speed.
public enum AlertRenderer {
    private static let minimumUnit = 0.17

    private static func speed(_ style: AlertStyle) -> Double {
        let value = style.speed.isFinite ? style.speed : 1
        return min(AlertStyle.speedRange.upperBound, max(AlertStyle.speedRange.lowerBound, value))
    }

    /// On/off steps of the blinking patterns, starting lit.
    static func steps(_ style: AlertStyle) -> [Double]? {
        let speed = speed(style)
        func unit(_ base: Double) -> Double { max(minimumUnit, base / speed) }
        switch style.pattern {
        case .blink: return [unit(0.35), unit(0.35)]
        case .doubleBlink: return [unit(0.17), unit(0.17), unit(0.17), unit(0.55)]
        case .tripleBlink: return [unit(0.17), unit(0.17), unit(0.17), unit(0.17), unit(0.17), unit(0.6)]
        case .sos:
            let u = unit(0.2)
            let dot = [u, u], dash = [3 * u, u]
            var all = dot + dot + [u, 3 * u] + dash + dash + [3 * u, 3 * u] + dot + dot
            all += [u, 7 * u]
            return all
        default: return nil
        }
    }

    public static func period(_ style: AlertStyle) -> Double {
        if let steps = steps(style) { return steps.reduce(0, +) }
        let base: Double
        switch style.pattern {
        case .flash: base = 0.9
        case .heartbeat: base = 1.2
        case .breathe: base = 2.2
        case .wave, .ripple: base = 1.2
        case .sweep: base = 1.8
        case .alternate: base = 1.0
        default: base = 1
        }
        return base / speed(style)
    }

    public static func duration(_ style: AlertStyle) -> Double {
        period(style) * Double(min(AlertStyle.repeatRange.upperBound, max(AlertStyle.repeatRange.lowerBound, style.repeats)))
    }

    /// The frame `time` seconds after the start, over `below` (black without it).
    public static func frame(_ style: AlertStyle, time: Double, below: [RGB]? = nil) -> [RGB] {
        let period = period(style)
        let t = max(0, time).truncatingRemainder(dividingBy: period)
        let p = t / period
        var lit = false
        if let steps = steps(style) {
            var elapsed = 0.0
            for (index, step) in steps.enumerated() {
                elapsed += step
                if t < elapsed {
                    lit = index % 2 == 0
                    break
                }
            }
        }
        return KeyboardLayout.keys.map { key in
            let under = below.flatMap { $0.indices.contains(key.id) ? $0[key.id] : nil } ?? .black
            guard style.zone.contains(key) else { return under }
            let x = (key.x + key.width / 2) / KeyboardLayout.width
            let y = (key.y + key.height / 2) / KeyboardLayout.height
            var color = style.color
            var level: Double
            switch style.pattern {
            case .blink, .doubleBlink, .tripleBlink, .sos: level = lit ? 1 : 0
            case .flash: level = pow(1 - p, 1.6)
            case .heartbeat: level = min(1, bell(p, 0.15, 0.06) + 0.75 * bell(p, 0.42, 0.07))
            case .breathe: level = pow(sin(.pi * p), 2)
            case .wave: level = bell(x, p * 1.6 - 0.3, 0.14)
            case .ripple:
                let distance = hypot((x - 0.5) * 2, (y - 0.5) * 0.7)
                level = bell(distance, p * 1.5 - 0.2, 0.16)
            case .sweep: level = bell(x, 0.5 - 0.5 * cos(2 * .pi * p), 0.09)
            case .alternate:
                level = 1
                if (x < 0.5) != (p < 0.5) { color = style.secondary }
            }
            level = max(0, min(1, level))
            return under.mixed(with: color, amount: level)
        }
    }

    static func bell(_ x: Double, _ center: Double, _ width: Double) -> Double {
        let d = (x - center) / width
        return exp(-d * d)
    }
}

extension RGB {
    public func mixed(with other: RGB, amount: Double) -> RGB {
        let a = max(0, min(1, amount))
        func mix(_ from: UInt8, _ to: UInt8) -> UInt8 { UInt8((Double(from) * (1 - a) + Double(to) * a).rounded()) }
        return RGB(mix(r, other.r), mix(g, other.g), mix(b, other.b))
    }

    public func dimmed(_ level: Double) -> RGB { RGB.black.mixed(with: self, amount: level) }

    /// "#rrggbb" or "rrggbb".
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else { return nil }
        self.init(UInt8(value >> 16 & 255), UInt8(value >> 8 & 255), UInt8(value & 255))
    }
}
