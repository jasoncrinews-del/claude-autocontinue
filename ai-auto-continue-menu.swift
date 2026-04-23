import AppKit
import Foundation

final class StatusMonitorApp: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var timer: Timer?
    private let statusFile = NSString(string: "~/Library/Application Support/Claude Auto Continue/status.json").expandingTildeInPath
    private let logsDir = NSString(string: "~/Library/Logs").expandingTildeInPath

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        if let button = statusItem.button {
            button.title = "CAC: Idle"
        }

        statusItem.menu = menu
        rebuildMenu(with: nil)

        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    private func refresh() {
        let data = try? Data(contentsOf: URL(fileURLWithPath: statusFile))
        let payload: [String: Any]?
        if let data,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            payload = json
        } else {
            payload = nil
        }

        updateTitle(with: payload)
        rebuildMenu(with: payload)
    }

    private func updateTitle(with payload: [String: Any]?) {
        guard let button = statusItem.button else { return }
        guard let payload else {
            button.title = "CAC: Idle"
            return
        }

        let state = (payload["state"] as? String) ?? "idle"
        let next = (payload["next_attempt_human"] as? String) ?? ""

        switch state {
        case "scheduled":
            if !next.isEmpty {
                button.title = "CAC: \(shortTime(next))"
            } else {
                button.title = "CAC: Waiting"
            }
        case "running":
            button.title = "CAC: Running"
        case "attempt_finished":
            button.title = "CAC: Sent"
        case "attempt_failed":
            button.title = "CAC: Failed"
        case "completed":
            button.title = "CAC: Done"
        default:
            button.title = "CAC: \(state.capitalized)"
        }
    }

    private func rebuildMenu(with payload: [String: Any]?) {
        menu.removeAllItems()

        if let payload {
            let appName = (payload["app_name"] as? String) ?? "Unknown"
            let state = (payload["state"] as? String) ?? "unknown"
            let detail = (payload["detail"] as? String) ?? ""
            let next = (payload["next_attempt_human"] as? String) ?? "N/A"
            let updated = (payload["updated_at"] as? String) ?? "N/A"

            let titleItem = NSMenuItem(title: "Target: \(appName)", action: nil, keyEquivalent: "")
            titleItem.isEnabled = false
            menu.addItem(titleItem)

            let stateItem = NSMenuItem(title: "State: \(state)", action: nil, keyEquivalent: "")
            stateItem.isEnabled = false
            menu.addItem(stateItem)

            let nextItem = NSMenuItem(title: "Next: \(next)", action: nil, keyEquivalent: "")
            nextItem.isEnabled = false
            menu.addItem(nextItem)

            let detailItem = NSMenuItem(title: "Detail: \(detail)", action: nil, keyEquivalent: "")
            detailItem.isEnabled = false
            menu.addItem(detailItem)

            let updatedItem = NSMenuItem(title: "Updated: \(updated)", action: nil, keyEquivalent: "")
            updatedItem.isEnabled = false
            menu.addItem(updatedItem)
        } else {
            let emptyItem = NSMenuItem(title: "No active AI auto-continue task", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        }

        menu.addItem(.separator())

        let openLogs = NSMenuItem(title: "Open Logs", action: #selector(openLogsFolder), keyEquivalent: "")
        openLogs.target = self
        menu.addItem(openLogs)

        let openStatus = NSMenuItem(title: "Open Status File", action: #selector(openStatusFile), keyEquivalent: "")
        openStatus.target = self
        menu.addItem(openStatus)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Menu Bar", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func shortTime(_ raw: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let date = formatter.date(from: raw) else { return raw }
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    @objc private func openLogsFolder() {
        NSWorkspace.shared.open(URL(fileURLWithPath: logsDir))
    }

    @objc private func openStatusFile() {
        NSWorkspace.shared.open(URL(fileURLWithPath: statusFile))
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = StatusMonitorApp()
app.delegate = delegate
app.run()
