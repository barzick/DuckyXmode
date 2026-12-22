import Foundation

/// One event dropped by the hook or the command line for the app.
public struct ExternalEvent: Codable, Sendable {
    public var assistant: AssistantKind?
    public var event: AssistantEvent?
    public var style: AlertStyle?
    public var date: Date

    public init(assistant: AssistantKind? = nil, event: AssistantEvent? = nil, style: AlertStyle? = nil, date: Date = Date()) {
        self.assistant = assistant
        self.event = event
        self.style = style
        self.date = date
    }
}

/// A folder of small JSON files, read and deleted by the app. Only the event kind is written: no prompt, no answer.
public struct AlertInbox: Sendable {
    public let directory: URL
    static let lifetime: TimeInterval = 30

    public init(directory: URL) { self.directory = directory }

    public static func standard() -> AlertInbox { AlertInbox(directory: DuckyFolder.url.appendingPathComponent("events")) }

    public func post(_ event: ExternalEvent) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = String(format: "%.6f", event.date.timeIntervalSince1970) + "-\(UUID().uuidString).json"
        try JSONEncoder().encode(event).write(to: directory.appendingPathComponent(name), options: .atomic)
    }

    /// Takes the waiting events, oldest first; those too old to matter are dropped.
    public func take(now: Date = Date()) -> [ExternalEvent] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { file in
            defer { try? FileManager.default.removeItem(at: file) }
            guard let data = try? Data(contentsOf: file), let event = try? JSONDecoder().decode(ExternalEvent.self, from: data),
                  abs(now.timeIntervalSince(event.date)) < Self.lifetime else { return nil }
            return event
        }
    }
}

/// Hook payload -> event, for each assistant.
public enum HookMapper {
    public static func event(for kind: AssistantKind, payload: [String: Any]) -> AssistantEvent? {
        let name = payload["hook_event_name"] as? String
        switch kind {
        case .claude:
            if let agent = payload["agent_id"] as? String, !agent.isEmpty { return nil } // subagent
            switch name {
            case "Stop": return .done
            case "StopFailure": return .error
            case "PermissionRequest": return .attention
            case "PreToolUse": return payload["tool_name"] as? String == "AskUserQuestion" ? .attention : nil
            case "Notification": return payload["notification_type"] as? String == "elicitation_dialog" ? .attention : nil
            default: return nil
            }
        case .codex:
            switch name {
            case "Stop": return .done
            case "PermissionRequest": return .attention
            default: return nil
            }
        case .antigravity: // only registered for Stop
            if payload["fullyIdle"] as? Bool == false { return nil }
            let reason = (payload["terminationReason"] as? String ?? "").uppercased()
            if reason.contains("CANCEL") { return nil }
            return reason.contains("ERROR") ? .error : .done
        case .vibe:
            switch payload["notification_type"] as? String {
            case "turn_completed": return .done
            case "turn_failed": return .error
            case "approval_requested", "question_asked": return .attention
            default: return nil
            }
        case .deepseek: return nil // read from its session files
        }
    }

    /// What the assistant expects on stdout; none of these changes what it does.
    public static func reply(for kind: AssistantKind, payload: [String: Any]) -> String? {
        switch kind {
        case .codex: return payload["hook_event_name"] as? String == "Stop" ? "{}" : nil
        case .antigravity: return #"{"decision":"stop"}"#
        default: return nil
        }
    }
}
