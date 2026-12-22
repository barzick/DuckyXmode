import Foundation

/// Connects or disconnects each assistant's own hook file, keeping everything else in it and a copy of the original.
public enum AssistantHooks {
    static let group = "ducky-rgb"
    static let tomlStart = "# >>> ducky-rgb", tomlEnd = "# <<< ducky-rgb"

    public static func fileURL(for kind: AssistantKind, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        switch kind {
        case .claude: return home.appendingPathComponent(".claude/settings.json")
        case .codex: return home.appendingPathComponent(".codex/hooks.json")
        case .antigravity: return home.appendingPathComponent(".gemini/config/hooks.json")
        case .vibe: return home.appendingPathComponent(".vibe/hooks.toml")
        case .deepseek: return nil
        }
    }

    public static func isInstalled(_ kind: AssistantKind, hookPath: String, file: URL) -> Bool {
        let data = try? Data(contentsOf: file)
        switch kind {
        case .claude, .codex: return HookInstaller.isInstalled(data, hookPath: hookPath, kind: kind)
        case .antigravity, .vibe: return (try? updated(kind, data, hookPath: hookPath)) == data && data != nil
        case .deepseek: return true
        }
    }

    public static func install(_ kind: AssistantKind, hookPath: String, file: URL) throws {
        let current = try? Data(contentsOf: file)
        if current == nil, FileManager.default.fileExists(atPath: file.path) { throw CocoaError(.fileReadNoPermission) }
        try HookInstaller.write(updated(kind, current, hookPath: hookPath), to: file, backingUp: current)
    }

    public static func uninstall(_ kind: AssistantKind, file: URL) throws {
        let current = try Data(contentsOf: file)
        try HookInstaller.write(updated(kind, current, hookPath: nil), to: file, backingUp: current)
    }

    /// The file with our hook (or without it when `hookPath` is nil).
    static func updated(_ kind: AssistantKind, _ data: Data?, hookPath: String?) throws -> Data {
        switch kind {
        case .claude, .codex:
            if let hookPath { return try HookInstaller.installing(into: data, hookPath: hookPath, kind: kind) }
            return try HookInstaller.removing(from: data ?? Data())
        case .antigravity:
            var root: [String: Any] = [:]
            if let data, !data.isEmpty {
                guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw HookInstaller.Failure.invalidSettings }
                root = object
            }
            root[group] = hookPath.map { path in
                ["Stop": [["type": "command", "command": HookInstaller.command(for: path, kind: kind), "timeout": 5] as [String: Any]]]
            }
            return try HookInstaller.serialize(root)
        case .vibe:
            guard var text = String(data: data ?? Data(), encoding: .utf8) else { throw HookInstaller.Failure.invalidSettings }
            if let start = text.range(of: tomlStart) {
                guard let end = text.range(of: tomlEnd, range: start.upperBound..<text.endIndex) else { throw HookInstaller.Failure.invalidSettings }
                text.removeSubrange(start.lowerBound..<end.upperBound)
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let hookPath {
                let command = HookInstaller.command(for: hookPath, kind: kind)
                    .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                let block = "\(tomlStart)\n[[hooks]]\nname = \"ducky-rgb\"\ntype = \"notification\"\ncommand = \"\(command)\"\ntimeout = 5.0\n\(tomlEnd)"
                text = text.isEmpty ? block : text + "\n\n" + block
            }
            return Data((text.isEmpty ? "" : text + "\n").utf8)
        case .deepseek: return data ?? Data()
        }
    }
}
