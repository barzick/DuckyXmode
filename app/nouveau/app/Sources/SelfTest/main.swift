// Checks of the added features, without the keyboard (XCTest is not in the Command Line Tools).
@testable import DuckyCore
import Foundation

@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ name: String) {
    if !ok { failures += 1 }
    print(ok ? "ok    \(name)" : "ECHEC \(name)")
}

@MainActor final class Recorder: LiveOutput {
    var frame: [RGB]?
    var ends = 0
    func showLiveFrame(_ colors: [RGB]) { frame = colors }
    func endLiveFrames() { frame = nil; ends += 1 }
}

@MainActor func runAll() throws {
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ducky-selftest-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }

// Frames: right size, and never more than 3 flashes in any second.
for pattern in AlertPattern.allCases {
    for speed in [0.5, 1, 1.5] {
        let style = AlertStyle(pattern: pattern, color: RGB(255, 0, 0), repeats: 10, speed: speed)
        var rises: [Double] = [], wasLit = false, t = 0.0
        while t < min(20, AlertRenderer.duration(style)) {
            let frame = AlertRenderer.frame(style, time: t)
            if frame.count != 68 { check(false, "taille \(pattern)") }
            let level = frame.reduce(0) { $0 + Int($1.r) } / 68
            if level > 128 && !wasLit { rises.append(t); wasLit = true } else if level < 60 { wasLit = false }
            t += 0.01
        }
        let worst = rises.map { start in rises.filter { $0 >= start && $0 < start + 1 }.count }.max() ?? 0
        if worst > 3 { check(false, "\(pattern) x\(speed) : \(worst) flashs par seconde") }
    }
}
check(true, "motifs parcourus")
for animation in IdleAnimation.allCases {
    for t in stride(from: 0.0, to: 40, by: 0.37) where IdleRenderer.frame(IdleStep(animation: animation), time: t).count != 68 { check(false, "\(animation)") }
}
check(IdleSettings().step(at: 35)?.step.animation == .stars, "séquence de repos : deuxième étape")
for style in MusicStyle.allCases {
    let loud = MusicRenderer.frame(levels: [Float](repeating: 1, count: 15), palette: .ocean, style: style)
    let quiet = MusicRenderer.frame(levels: [Float](repeating: 0, count: 15), palette: .ocean, style: style)
    func sum(_ f: [RGB]) -> Int { f.reduce(0) { $0 + Int($1.r) + Int($1.g) + Int($1.b) } }
    check(loud.count == 68 && sum(loud) > 3 * sum(quiet), "musique \(style)")
}

// Mixer priorities.
let screen = Recorder(), mixer = LiveMixer(target: screen)
let red = [RGB](repeating: RGB(255, 0, 0), count: 68), blue = [RGB](repeating: RGB(0, 0, 255), count: 68)
let idleOut = mixer.output(for: .idle), alertOut = mixer.output(for: .alert)
idleOut.showLiveFrame(blue); alertOut.showLiveFrame(red); idleOut.showLiveFrame(blue)
check(screen.frame == red, "l'alerte passe devant le repos")
alertOut.endLiveFrames()
check(screen.frame == blue, "le repos revient après l'alerte")
idleOut.endLiveFrames(); idleOut.endLiveFrames()
check(screen.frame == nil && screen.ends == 1, "l'éclairage normal revient une fois")

// Alert centre.
let store = JSONStore<AlertSettings>(url: folder.appendingPathComponent("alerts.json"))
let center = AlertCenter(mixer: mixer, store: store, autoTick: false)
let t0 = Date()
center.assistant(.claude, .done, now: t0)
check(screen.frame != nil, "Claude terminé allume le clavier")
let length = AlertRenderer.duration(center.settings.rule(.claude, .done).style)
check(!center.tick(now: t0.addingTimeInterval(length + 0.1)) && screen.frame == nil, "l'alerte se termine")
center.notification(bundleID: AssistantKind.claude.bundleID, now: t0.addingTimeInterval(length + 1))
check(screen.frame == nil, "la notification de la même tâche ne double pas l'alerte")
center.notification(bundleID: "net.whatsapp.WhatsApp", now: t0.addingTimeInterval(20))
check(screen.frame != nil, "WhatsApp allume le clavier")
center.stop()
center.notification(bundleID: "com.inconnue", now: t0.addingTimeInterval(30))
check(screen.frame == nil && center.recentApps == ["com.inconnue"], "app sans règle : ignorée mais proposée")
center.settings.enabled = false
check(store.load()?.enabled == false, "réglages enregistrés")

// Inbox.
let inbox = AlertInbox(directory: folder.appendingPathComponent("events"))
try inbox.post(ExternalEvent(assistant: .vibe, event: .attention))
try inbox.post(ExternalEvent(assistant: .codex, event: .done, date: Date().addingTimeInterval(-100)))
let taken = inbox.take()
check(taken.count == 1 && taken.first?.assistant == .vibe && inbox.take().isEmpty, "boîte d'événements")

// Hooks.
check(HookMapper.event(for: .claude, payload: ["hook_event_name": "Stop"]) == .done, "Claude Stop")
check(HookMapper.event(for: .claude, payload: ["hook_event_name": "PermissionRequest", "agent_id": "x"]) == nil, "sous-agent Claude ignoré")
check(HookMapper.event(for: .antigravity, payload: ["fullyIdle": false]) == nil, "Antigravity encore occupé")
check(HookMapper.event(for: .antigravity, payload: ["fullyIdle": true, "terminationReason": "NO_TOOL_CALL"]) == .done, "Antigravity terminé")
check(HookMapper.event(for: .vibe, payload: ["notification_type": "turn_failed"]) == .error, "Vibe erreur")
let hook = "/Users/x/Applications/Ducky RGB.app/Contents/MacOS/ducky-agent-hook"
let samples: [AssistantKind: String] = [
    .claude: #"{"agentPushNotifEnabled":true}"#, .codex: "", .antigravity: #"{"autre":{"Stop":[]}}"#,
    .vibe: "[[hooks]]\nname = \"lint\"\ntype = \"post_agent\"\ncommand = \"make\"\n",
]
for (kind, original) in samples {
    let file = folder.appendingPathComponent("\(kind.rawValue).conf")
    if !original.isEmpty { try Data(original.utf8).write(to: file) }
    try AssistantHooks.install(kind, hookPath: hook, file: file)
    try AssistantHooks.install(kind, hookPath: hook, file: file)
    let text = try String(contentsOf: file, encoding: .utf8)
    check(AssistantHooks.isInstalled(kind, hookPath: hook, file: file), "\(kind.name) connecté")
    if kind == .vibe || kind == .antigravity { check(text.components(separatedBy: "ducky-agent-hook").count == 2, "\(kind.name) une seule fois") }
    if kind == .vibe { print(text) }
    try AssistantHooks.uninstall(kind, file: file)
    let after = try String(contentsOf: file, encoding: .utf8)
    check(!after.contains("ducky") && (kind != .vibe || after == original) && (kind != .antigravity || after.contains("autre"))
        && (kind != .claude || after.contains("agentPushNotifEnabled")), "\(kind.name) déconnecté proprement")
}

// DeepSeek: the kinds found in the real session files, never their text.
let line = #"{"type":"turn/end","seq":1,"time":\#(Date().timeIntervalSince1970 * 1000),"data":{"turn":1,"reason":{"kind":"completed"}}}"#
check(DeepSeekLog.events(in: Data((line + "\n").utf8), since: Date().addingTimeInterval(-60)) == [.done], "DeepSeek fin de tâche")
check(DeepSeekLog.events(in: Data((line + "\n").utf8), since: Date().addingTimeInterval(60)).isEmpty, "DeepSeek ancien événement ignoré")
let sessions = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".dsh/sessions")
if let files = FileManager.default.enumerator(at: sessions, includingPropertiesForKeys: nil),
   let real = files.compactMap({ $0 as? URL }).filter({ $0.lastPathComponent.hasSuffix(".jsonl.zstd") })
    .max(by: { ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) < ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }) {
    let data = try Data(contentsOf: real)
    let whole = ZstdFrames.decode(data)
    let ends = DeepSeekLog.events(in: whole.output, since: .distantPast)
    check(whole.consumed == data.count && !ends.isEmpty, "DeepSeek : vraie session lue, \(ends.count) fins de tâche")
    // Replays the file into a watched folder, cut anywhere, as if DeepSeek were writing it.
    final class Box: @unchecked Sendable { var count = 0 }
    let box = Box(), root = folder.appendingPathComponent("dsh")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let watcher = DeepSeekWatcher(root: root) { _ in box.count += 1 }
    watcher.scan()
    let copy = root.appendingPathComponent("s.jsonl.zstd")
    try data.prefix(data.count / 3).write(to: copy)
    watcher.scan(now: .distantPast.addingTimeInterval(120))
    try data.prefix(data.count * 2 / 3 + 7).write(to: copy)
    watcher.scan(now: .distantPast.addingTimeInterval(120))
    try data.write(to: copy)
    watcher.scan(now: .distantPast.addingTimeInterval(120))
    check(box.count == ends.count, "DeepSeek : suivi en direct \(box.count)/\(ends.count)")
}

}

try MainActor.assumeIsolated { try runAll() }
let failed = MainActor.assumeIsolated { failures }
print(failed == 0 ? "TOUT EST BON" : "\(failed) ECHEC(S)")
exit(failed == 0 ? 0 : 1)
