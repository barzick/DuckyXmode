import Foundation
import SQLite3

/// Notices new macOS notifications in the Notification Centre database. Reads only which app sent each one, never its
/// title or text. Needs Full Disk Access.
public final class NotificationWatcher: @unchecked Sendable {
    public enum Status: Equatable, Sendable {
        case starting, running, noAccess
        case failed(String)
    }

    private let path: String
    private let onStatus: @Sendable (Status) -> Void
    private let onNotification: @Sendable (String) -> Void
    private let queue = DispatchQueue(label: "ducky-rgb.notifications", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var database: OpaquePointer?
    private var lastID: Int64?
    private var status: Status = .starting

    public init(path: String = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db").path,
                onStatus: @escaping @Sendable (Status) -> Void, onNotification: @escaping @Sendable (String) -> Void) {
        self.path = path
        self.onStatus = onStatus
        self.onNotification = onNotification
    }

    public func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.poll() }
        timer.resume()
        self.timer = timer
    }

    private func set(_ new: Status) {
        guard new != status else { return }
        status = new
        onStatus(new)
    }

    private func close() {
        sqlite3_close(database)
        database = nil
        lastID = nil
    }

    func poll() {
        if database == nil {
            let fd = open(path, O_RDONLY)
            guard fd >= 0 else {
                set(errno == ENOENT ? .failed("Base des notifications introuvable sur cette version de macOS.") : .noAccess)
                return
            }
            Darwin.close(fd)
            guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
                fail()
                return
            }
            sqlite3_busy_timeout(database, 200)
        }
        guard let newest = scalar("SELECT IFNULL(MAX(rec_id), 0) FROM record") else {
            fail()
            return
        }
        set(.running)
        guard let last = lastID, newest >= last else {
            lastID = newest // first read, or the database started over
            return
        }
        guard newest > last else { return }
        var statement: OpaquePointer?
        let sql = "SELECT record.rec_id, app.identifier FROM record JOIN app ON app.app_id = record.app_id WHERE record.rec_id > ? ORDER BY record.rec_id LIMIT 20"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            fail()
            return
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, last)
        while sqlite3_step(statement) == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, 1) { onNotification(String(cString: text)) }
        }
        lastID = newest
    }

    private func fail() {
        let code = sqlite3_errcode(database)
        if code == SQLITE_BUSY || code == SQLITE_LOCKED { return }
        let message = String(cString: sqlite3_errmsg(database))
        close()
        set(code == SQLITE_AUTH || code == SQLITE_CANTOPEN || code == SQLITE_PERM ? .noAccess : .failed("Lecture impossible : \(message)"))
    }

    private func scalar(_ sql: String) -> Int64? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? sqlite3_column_int64(statement, 0) : nil
    }
}
