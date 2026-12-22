import Foundation
import Observation

/// The assistants the app knows.
public enum AssistantKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case claude, codex, antigravity, vibe, deepseek

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "ChatGPT / Codex"
        case .antigravity: return "Antigravity"
        case .vibe: return "Mistral Vibe"
        case .deepseek: return "DeepSeek Harness"
        }
    }

    public var bundleID: String {
        switch self {
        case .claude: return "com.anthropic.claudefordesktop"
        case .codex: return "com.openai.codex"
        case .antigravity: return "com.google.antigravity"
        case .vibe: return "ai.mistral.lechat.desktop"
        case .deepseek: return "com.deepseek.dsh"
        }
    }

    public var defaultColor: RGB {
        switch self {
        case .claude: return RGB(255, 80, 10)
        case .codex: return RGB(0, 255, 110)
        case .antigravity: return RGB(0, 90, 255)
        case .vibe: return RGB(255, 210, 0)
        case .deepseek: return RGB(150, 0, 255)
        }
    }
}

public enum AssistantEvent: String, Codable, CaseIterable, Identifiable, Sendable {
    case done, attention, error

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .done: return "Tâche terminée"
        case .attention: return "Attend ta réponse"
        case .error: return "Erreur"
        }
    }
}

public struct AlertRule: Codable, Hashable, Sendable {
    public var enabled: Bool
    public var style: AlertStyle

    public init(enabled: Bool = true, style: AlertStyle) {
        self.enabled = enabled
        self.style = style
    }
}

public struct AppAlertRule: Codable, Hashable, Identifiable, Sendable {
    public var bundleID: String
    public var name: String
    public var rule: AlertRule
    public var id: String { bundleID }

    public init(bundleID: String, name: String, rule: AlertRule) {
        self.bundleID = bundleID
        self.name = name
        self.rule = rule
    }
}

public struct AlertSettings: Codable, Equatable, Sendable {
    public var enabled = true
    /// "claude.done" -> rule.
    public var assistants: [String: AlertRule] = [:]
    public var apps: [AppAlertRule] = []
    /// Notifications of apps without a rule of their own.
    public var otherApps = AlertRule(enabled: false, style: AlertStyle(pattern: .flash, color: RGB(255, 255, 255), repeats: 1))

    public static func key(_ kind: AssistantKind, _ event: AssistantEvent) -> String { "\(kind.rawValue).\(event.rawValue)" }

    public static func defaultRule(_ kind: AssistantKind, _ event: AssistantEvent) -> AlertRule {
        switch event {
        case .done: return AlertRule(style: AlertStyle(pattern: .ripple, color: kind.defaultColor, repeats: 2))
        case .attention: return AlertRule(style: AlertStyle(pattern: .doubleBlink, color: kind.defaultColor, repeats: 3))
        case .error: return AlertRule(style: AlertStyle(pattern: .alternate, color: RGB(255, 0, 0), secondary: kind.defaultColor, repeats: 3))
        }
    }

    public func rule(_ kind: AssistantKind, _ event: AssistantEvent) -> AlertRule {
        assistants[Self.key(kind, event)] ?? Self.defaultRule(kind, event)
    }

    public static let initial: AlertSettings = {
        var settings = AlertSettings()
        settings.apps = [
            AppAlertRule(bundleID: "net.whatsapp.WhatsApp", name: "WhatsApp",
                         rule: AlertRule(style: AlertStyle(pattern: .heartbeat, color: RGB(0, 255, 40), repeats: 2))),
            AppAlertRule(bundleID: "com.microsoft.teams2", name: "Microsoft Teams",
                         rule: AlertRule(style: AlertStyle(pattern: .wave, color: RGB(90, 60, 255), repeats: 2))),
            AppAlertRule(bundleID: "com.apple.mail", name: "Mail",
                         rule: AlertRule(style: AlertStyle(pattern: .flash, color: RGB(0, 180, 255), repeats: 2))),
        ]
        return settings
    }()
}

public struct AlertLogEntry: Identifiable, Sendable {
    public let id = UUID()
    public let date: Date
    public let text: String
}

/// Turns events (assistants, app notifications, command line) into light alerts, one after the other.
@MainActor
@Observable
public final class AlertCenter {
    public var settings: AlertSettings {
        didSet { if settings != oldValue { store.save(settings) } }
    }
    public private(set) var log: [AlertLogEntry] = []
    /// Apps that sent a notification and have no rule, most recent first.
    public private(set) var recentApps: [String] = []

    private let store: JSONStore<AlertSettings>
    private let mixer: LiveMixer
    private let output: LiveOutput
    private let autoTick: Bool
    private var queue: [AlertStyle] = []
    private var current: (style: AlertStyle, start: Date)?
    private var loop: Task<Void, Never>?
    private var lastDirect: [AssistantKind: Date] = [:]
    private var lastBanner: [AssistantKind: Date] = [:]
    /// An assistant's banner and its own event are the same news within this delay.
    static let sameNews: TimeInterval = 8
    static let queueLimit = 5

    public init(mixer: LiveMixer, store: JSONStore<AlertSettings>, autoTick: Bool = true) {
        self.mixer = mixer
        self.store = store
        self.autoTick = autoTick
        output = mixer.output(for: .alert)
        settings = store.load() ?? .initial
    }

    public func assistant(_ kind: AssistantKind, _ event: AssistantEvent, now: Date = Date()) {
        lastDirect[kind] = now
        note("\(kind.name) : \(event.name.lowercased())", now)
        if event == .done, let banner = lastBanner[kind], now.timeIntervalSince(banner) < Self.sameNews { return }
        show(settings.rule(kind, event), now)
    }

    public func notification(bundleID: String, appName: (String) -> String? = { _ in nil }, now: Date = Date()) {
        if let kind = AssistantKind.allCases.first(where: { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }) {
            if let direct = lastDirect[kind], now.timeIntervalSince(direct) < Self.sameNews { return }
            lastBanner[kind] = now
            note("\(kind.name) : notification", now)
            show(settings.rule(kind, .done), now)
            return
        }
        let name = appName(bundleID) ?? bundleID
        note("\(name) : notification", now)
        if let app = settings.apps.first(where: { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }) {
            show(app.rule, now)
        } else {
            recentApps.removeAll { $0 == bundleID }
            recentApps.insert(bundleID, at: 0)
            recentApps = Array(recentApps.prefix(8))
            show(settings.otherApps, now)
        }
    }

    public func custom(_ style: AlertStyle, now: Date = Date()) {
        note("Commande : \(style.pattern.name.lowercased())", now)
        if settings.enabled { play(style, now: now) }
    }

    private func show(_ rule: AlertRule, _ now: Date) {
        if settings.enabled && rule.enabled { play(rule.style, now: now) }
    }

    /// Queues a style; the same style already waiting is not added twice.
    public func play(_ style: AlertStyle, now: Date = Date()) {
        guard !queue.contains(style), queue.count < Self.queueLimit else { return }
        queue.append(style)
        tick(now: now)
        startLoop()
    }

    /// The "Tester" button: replaces whatever is playing.
    public func test(_ style: AlertStyle) {
        queue.removeAll()
        current = nil
        play(style)
    }

    public func stop() {
        queue.removeAll()
        current = nil
        loop?.cancel()
        loop = nil
        output.endLiveFrames()
    }

    private func startLoop() {
        guard autoTick, loop == nil else { return }
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 33_000_000)
                guard !Task.isCancelled, let self else { return }
                if !self.tick() {
                    self.loop = nil
                    return
                }
            }
        }
    }

    /// Shows the current frame; false when nothing is left to show.
    @discardableResult
    func tick(now: Date = Date()) -> Bool {
        if let playing = current, now.timeIntervalSince(playing.start) >= AlertRenderer.duration(playing.style) { current = nil }
        if current == nil {
            guard !queue.isEmpty else {
                output.endLiveFrames()
                return false
            }
            current = (queue.removeFirst(), now)
        }
        if let playing = current {
            output.showLiveFrame(AlertRenderer.frame(playing.style, time: now.timeIntervalSince(playing.start), below: mixer.belowAlerts))
        }
        return true
    }

    private func note(_ text: String, _ now: Date) {
        log.insert(AlertLogEntry(date: now, text: text), at: 0)
        if log.count > 20 { log.removeLast() }
    }
}

/// A Codable value in Application Support; an unreadable file is set aside.
public struct JSONStore<Value: Codable>: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    public static func standard(_ name: String) -> JSONStore {
        JSONStore(url: DuckyFolder.url.appendingPathComponent(name))
    }

    public func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(Value.self, from: data) { return value }
        let aside = url.appendingPathExtension("corrupt")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }

    public func save(_ value: Value) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? encoder.encode(value).write(to: url, options: .atomic)
    }
}

public enum DuckyFolder {
    public static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Ducky RGB")
    }
}
