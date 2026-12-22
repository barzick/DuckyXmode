import DuckyCore
import Foundation
import Observation

/// Feeds the alert centre: hook events, DeepSeek sessions and macOS notifications.
@MainActor
@Observable
final class AlertSources {
    private(set) var notificationStatus: NotificationWatcher.Status = .starting

    private let alerts: AlertCenter
    private let inbox = AlertInbox.standard()
    private var folderWatcher: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private var deepSeek: DeepSeekWatcher?
    private var notifications: NotificationWatcher?

    init(alerts: AlertCenter) { self.alerts = alerts }

    func start() {
        try? FileManager.default.createDirectory(at: inbox.directory, withIntermediateDirectories: true)
        let fd = open(inbox.directory.path, O_EVTONLY)
        if fd >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
            source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.readInbox() } }
            source.setCancelHandler { close(fd) }
            source.resume()
            folderWatcher = source
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readInbox() }
        }
        let deepSeek = DeepSeekWatcher { event in
            Task { @MainActor [weak self] in self?.alerts.assistant(.deepseek, event) }
        }
        deepSeek.start()
        self.deepSeek = deepSeek
        let notifications = NotificationWatcher(
            onStatus: { status in Task { @MainActor [weak self] in self?.notificationStatus = status } },
            onNotification: { id in Task { @MainActor [weak self] in self?.alerts.notification(bundleID: id, appName: AppNames.name(for:)) } })
        notifications.start()
        self.notifications = notifications
    }

    private func readInbox() {
        for event in inbox.take() {
            if let kind = event.assistant {
                alerts.assistant(kind, event.event ?? .done)
            } else if let style = event.style {
                alerts.custom(style)
            }
        }
    }
}
