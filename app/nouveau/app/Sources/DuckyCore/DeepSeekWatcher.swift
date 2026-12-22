import CZstd
import Foundation

/// Decodes complete zstd frames; an incomplete last frame is left for the next read.
enum ZstdFrames {
    static let magic: [UInt8] = [0x28, 0xB5, 0x2F, 0xFD]
    private static let largestFrame = 64 << 20

    static func decode(_ data: Data) -> (output: Data, consumed: Int) {
        let bytes = [UInt8](data)
        var offset = 0
        var output = Data()
        bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while offset + 4 <= bytes.count {
                guard Array(bytes[offset..<offset + 4]) == magic else {
                    offset += 1 // started inside a frame: look for the next one
                    continue
                }
                let size = ZSTD_findFrameCompressedSize(base + offset, bytes.count - offset)
                if ZSTD_isError(size) != 0 { return }
                let bound = ZSTD_decompressBound(base + offset, size)
                if bound <= UInt64(largestFrame) {
                    var buffer = [UInt8](repeating: 0, count: max(1, Int(bound)))
                    let written = ZSTD_decompress(&buffer, buffer.count, base + offset, size)
                    if ZSTD_isError(written) == 0 { output.append(contentsOf: buffer[..<written]) }
                }
                offset += size
            }
        }
        return (output, offset)
    }
}

public enum DeepSeekLog {
    /// True when the session belongs to a subagent.
    static func isSubagent(header line: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return false }
        return (object["delegationDepth"] as? Int ?? 0) > 0
    }

    /// The turn ends found in decoded log lines, not older than `since`.
    static func events(in text: Data, since: Date) -> [AssistantEvent] {
        let needle = Data(#""turn/end""#.utf8)
        return text.split(separator: 10).compactMap { line in
            guard line.range(of: needle) != nil,
                  let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  object["type"] as? String == "turn/end" else { return nil }
            if let time = object["time"] as? Double, time / 1000 < since.timeIntervalSince1970 { return nil }
            let reason = ((object["data"] as? [String: Any])?["reason"] as? [String: Any])?["kind"] as? String ?? ""
            if reason == "completed" { return .done }
            return reason.contains("error") || reason.contains("fail") ? .error : nil
        }
    }
}

/// Follows DeepSeek Harness session files and reports the end of each main turn. Nothing else is kept from them.
public final class DeepSeekWatcher: @unchecked Sendable {
    private let root: URL
    private let onEvent: @Sendable (AssistantEvent) -> Void
    private let queue = DispatchQueue(label: "ducky-rgb.deepseek", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var offsets: [String: UInt64] = [:]
    private var subagent: [String: Bool] = [:]
    private var started = false
    private static let largestRead = 16 << 20

    public init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".dsh/sessions"),
                onEvent: @escaping @Sendable (AssistantEvent) -> Void) {
        self.root = root
        self.onEvent = onEvent
    }

    public static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".dsh").path)
    }

    public func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.5, leeway: .milliseconds(300))
        timer.setEventHandler { [weak self] in self?.scan() }
        timer.resume()
        self.timer = timer
    }

    func scan(now: Date = Date()) {
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return }
        for case let file as URL in files where file.lastPathComponent.hasSuffix(".jsonl.zstd") {
            // Fresh attributes each time: the enumerator's URL is new, so nothing is cached.
            guard let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(UInt64.init) else { continue }
            let path = file.path
            guard let offset = offsets[path] ?? (started ? 0 : nil) else {
                offsets[path] = size // already there at launch: only what comes next matters
                continue
            }
            if size < offset { offsets[path] = 0; continue } // rewritten
            if size == offset { continue }
            read(file, from: offset, size: size, now: now)
        }
        started = true
    }

    private func read(_ file: URL, from offset: UInt64, size: UInt64, now: Date) {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? handle.close() }
        if subagent[file.path] == nil {
            guard let head = try? handle.read(upToCount: 1 << 16),
                  let line = ZstdFrames.decode(head).output.split(separator: 10).first else { return }
            subagent[file.path] = DeepSeekLog.isSubagent(header: Data(line))
        }
        let start = size - offset > UInt64(Self.largestRead) ? size - UInt64(Self.largestRead) : offset
        guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.read(upToCount: Int(size - start)) else { return }
        let decoded = ZstdFrames.decode(data)
        // A frame still unreadable after the largest read is given up.
        offsets[file.path] = decoded.consumed == 0 && data.count >= Self.largestRead ? size : start + UInt64(decoded.consumed)
        guard subagent[file.path] == false else { return }
        for event in DeepSeekLog.events(in: decoded.output, since: now.addingTimeInterval(-60)) { onEvent(event) }
    }
}
