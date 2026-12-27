import AppKit
import EddyCore

/// Eddy started with --watch: no window, nothing in the menu bar. It sleeps until an agent is used, a limit resets or the Mac
/// wakes up, asks that agent for its limits, and sleeps again.
@MainActor
final class Helper {
    private var pace = Pace(LimitBoard.load())
    private var watchers: [LogWatcher] = []
    private var timer: DispatchSourceTimer?
    private var busy = false, retried: Set<Agent> = []
    private let program = Helper.version()

    static func run() async {
        let helper = Helper()
        helper.start()
        while true { try? await Task.sleep(for: .seconds(86_400)) }
    }

    private func start() {
        OldWidget.replace()
        // Asking an agent can write to its logs, so only the folders with conversations are watched, or it would wake itself.
        let folders: [Agent: [String]] = [.claude: [".claude/projects", ".config/claude/projects"], .codex: [".codex/sessions"], .grok: [".grok/sessions", ".grok/agent-host/sessions"]]
        watchers = folders.map { agent, paths in
            LogWatcher(folders: paths, delay: 5) { [weak self] in Task { @MainActor in self?.used(agent) } }
        }
        schedule()
    }

    private func used(_ agent: Agent) { pace.used(agent); schedule() }

    private func schedule() {
        guard !busy else { return }
        pace.round = ProcessInfo.processInfo.isLowPowerModeEnabled ? 1800 : 900
        let wait = pace.next().timeIntervalSinceNow
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: .main)
        // By the clock on the wall, so a check that came due while the Mac slept happens as it wakes. The leeway lets macOS do it
        // together with other work.
        t.schedule(wallDeadline: .now() + max(0.1, wait), leeway: .seconds(wait > 120 ? 30 : 2))
        t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.wake() } }
        t.resume()
        timer = t
    }

    private func wake() {
        // Updated or removed: macOS starts the new one, if there is one.
        guard Self.version() == program else { exit(0) }
        let who = pace.take()
        guard !who.isEmpty else { return schedule() }
        busy = true
        Task {
            let board = await Meter.check(who)
            pace.learn(board, asked: who.subtracting(retried))
            // Once more is enough; after that it is the next round's turn.
            retried = Set(board.readings.filter { who.contains($0.agent) && $0.state == .ok && $0.asOf.timeIntervalSinceNow < -120 }.map(\.agent)).subtracting(retried)
            busy = false
            schedule()
        }
    }

    private static func version() -> String {
        guard let path = Bundle.main.executablePath, let a = try? FileManager.default.attributesOfItem(atPath: path) else { return "" }
        return "\(a[.systemFileNumber] ?? "") \(a[.modificationDate] ?? "")"
    }
}
