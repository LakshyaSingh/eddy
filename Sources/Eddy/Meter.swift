import SwiftUI
import EddyCore
import UserNotifications
import WidgetKit

/// What is left of each plan. Kept in a file, so the widget and the helper that runs while Eddy is closed share it.
@MainActor @Observable
final class Meter {
    private(set) var board = LimitBoard.load()
    private(set) var checking = false
    private(set) var checked = Date.distantPast
    /// Why a switch did not stay on.
    private(set) var problem: String?
    @ObservationIgnored private var listener: DispatchSourceFileSystemObject?

    /// Agents left out of the menu bar. The widget, the Limits page and the notifications still cover every agent.
    private(set) var hidden = Set((UserDefaults.standard.stringArray(forKey: "menuHiddenAgents") ?? []).compactMap(Agent.init(rawValue:)))
    var shown: LimitBoard { board.without(hidden) }

    func show(_ agent: Agent, _ on: Bool) {
        var new = hidden
        if on { new.remove(agent) } else { new.insert(agent) }
        guard new.count < Agent.allCases.count else { return }
        withAnimation(Motion.settle) { hidden = new }
        UserDefaults.standard.set(new.map(\.rawValue).sorted(), forKey: "menuHiddenAgents")
    }

    func run() async {
        OldWidget.replace()
        // Eddy may have moved since the check was turned on.
        if watches, !Watch.isCurrent { setWatches(true) }
        listen()
        while !Task.isCancelled {
            let since = checked.distance(to: .now), inView = NSApp.isActive || NSApp.windows.contains { $0.canBecomeMain && $0.isVisible && $0.occlusionState.contains(.visible) }
            if since > (inView ? 290 : MenuBar.saved != .off && !watches ? 890 : .infinity) { await refresh() }
            try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
        }
    }

    /// Takes over what the helper found, as soon as it saves it.
    private func listen() {
        let folder = LimitBoard.file().deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = open(folder.path, O_EVTONLY)
        guard file >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.reload() } }
        s.setCancelHandler { close(file) }
        s.resume()
        listener = s
    }
    private func reload() {
        guard !checking, let saved = (try? FileManager.default.attributesOfItem(atPath: LimitBoard.file().path))?[.modificationDate] as? Date, saved > checked else { return }
        let new = LimitBoard.load()
        checked = saved
        if new != board { withAnimation(Motion.settle) { board = new } }
    }

    func refresh() async {
        guard !checking else { return }
        checking = true
        let new = await Self.check()
        withAnimation(Motion.settle) { board = new }
        checked = .now
        checking = false
    }

    /// Reads the limits, saves them, and brings the notifications and widgets in line. The helper does the same.
    static func check(_ who: Set<Agent> = Set(Agent.allCases)) async -> LimitBoard {
        let old = LimitBoard.load(), new = await LimitBoard.read(only: who, previous: old)
        try? new.save()
        await Alerts.schedule(new)
        // macOS allows a widget only so many updates a day, so none is spent on one nobody could see.
        if !new.looks(like: old) { WidgetCenter.shared.reloadAllTimelines() }
        return new
    }

    // MARK: While Eddy is closed

    private(set) var watches = Watch.on

    func setWatches(_ on: Bool) {
        problem = nil
        do { try Watch.set(on) } catch { problem = "macOS did not allow the background helper. Look for Eddy under System Settings > General > Login Items & Extensions." }
        watches = Watch.on
        // Without the helper a notification could be missing while Eddy is closed, so the two go together.
        if !on { setNotifies(false) }
    }

    // MARK: Notifications

    private(set) var notifies = Alerts.on

    func setNotifies(_ on: Bool) {
        problem = nil
        guard on else { Alerts.on = false; notifies = false; Task { await Alerts.schedule(board) }; return }
        Task {
            guard (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true else {
                problem = "Notifications are off for Eddy. Turn them on in System Settings > Notifications."
                return
            }
            Alerts.on = true
            notifies = true
            // Usage has to be known at the time, also when Eddy is closed.
            if !watches { setWatches(true) }
            await Alerts.schedule(board)
        }
    }
}

/// After an update macOS keeps the widget's old process running, and then refuses everything it draws because its version is not
/// the installed one. The widget would stand still until the next restart of the Mac, so Eddy ends that process.
enum OldWidget {
    static func replace() {
        guard let program = Bundle.main.builtInPlugInsURL?.appending(path: "EddyWidget.appex/Contents/MacOS/EddyWidget").path else { return }
        var file = stat()
        guard stat(program, &file) == 0 else { return }
        // When this copy was put in place, not when it was built.
        let placed = UInt64(file.st_ctimespec.tv_sec)
        var ids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size)))
        var ended = false
        for id in ids.prefix(max(0, count)) where id > 0 {
            var info = proc_bsdinfo(), path = [CChar](repeating: 0, count: 4096)
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(id, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == getuid(), info.pbi_start_tvsec < placed,
                  proc_pidpath(id, &path, UInt32(path.count)) > 0, String(cString: path) == program else { continue }
            if kill(id, SIGTERM) == 0 { ended = true }
        }
        // A moment later, so macOS starts the new one and does not ask the old one while it ends.
        if ended { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { WidgetCenter.shared.reloadAllTimelines() } }
    }
}

/// The helper that runs while Eddy is closed: a job file that has macOS start Eddy with --watch and keep it running.
/// The newer way, SMAppService, ties a job to one exact build unless the app has a paid signature, so it would stop at every update.
enum Watch {
    private static let label = (Bundle.main.bundleIdentifier ?? "local.eddy.usage") + ".watch"
    private static let file = URL.libraryDirectory.appending(path: "LaunchAgents/\(label).plist")

    static var on: Bool { FileManager.default.fileExists(atPath: file.path) }
    static var isCurrent: Bool {
        guard let program = Bundle.main.executablePath, let saved = try? PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) else { return false }
        return NSDictionary(dictionary: job(program)).isEqual(saved)
    }

    /// Runs as long as this Eddy exists, on the cores that save power.
    private static func job(_ program: String) -> [String: Any] {
        ["Label": label, "ProgramArguments": [program, "--watch"], "RunAtLoad": true, "KeepAlive": ["PathState": [program: true]], "ThrottleInterval": 30,
         "ProcessType": "Background", "AssociatedBundleIdentifiers": [Bundle.main.bundleIdentifier ?? ""]]
    }

    static func set(_ on: Bool) throws {
        let domain = "gui/\(getuid())"
        // Fails when there is no such job yet, which is fine.
        try? launchctl("bootout", "\(domain)/\(label)")
        guard on, let program = Bundle.main.executablePath else {
            if Self.on { try FileManager.default.removeItem(at: file) }
            return
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: job(program), format: .xml, options: 0).write(to: file, options: .atomic)
        do { try launchctl("bootstrap", domain, file.path) } catch { try? FileManager.default.removeItem(at: file); throw error }
    }

    private static func launchctl(_ arguments: String...) throws {
        let p = Process()
        p.executableURL = URL(filePath: "/bin/launchctl")
        p.arguments = arguments
        p.standardError = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw CocoaError(.executableLoad) }
    }
}

/// Tells you when a limit you had nearly used up starts over. macOS delivers it at the set time, whether Eddy is open or not.
enum Alerts {
    static var on: Bool {
        get { UserDefaults.standard.bool(forKey: "notifiesOnReset") }
        set { UserDefaults.standard.set(newValue, forKey: "notifiesOnReset") }
    }

    static func schedule(_ board: LimitBoard) async {
        let center = UNUserNotificationCenter.current()
        let planned = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("reset-") }
        let due = on ? board.waiting() : []
        center.removePendingNotificationRequests(withIdentifiers: planned.filter { id in !due.contains { self.id($0) == id } })
        for d in due {
            guard let reset = d.limit.resets else { continue }
            let content = UNMutableNotificationContent()
            content.title = "\(d.agent.name) is ready again"
            content.body = "Your \(d.limit.name.prefix(1).lowercased() + d.limit.name.dropFirst()) limit just reset. You had used \(Format.percent(d.limit.used)) of it."
            content.sound = .default
            // A few seconds late rather than early.
            try? await center.add(UNNotificationRequest(identifier: id(d), content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, Date.now.distance(to: reset) + 5), repeats: false)))
        }
    }

    private static func id(_ d: (agent: Agent, limit: Limit)) -> String { "reset-\(d.agent.rawValue)-\(d.limit.name)" }
}
