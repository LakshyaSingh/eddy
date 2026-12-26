import CoreServices
import Foundation

/// Hears from macOS when a file under the agents' folders changes, so nothing has to be looked at while nothing happens.
public final class LogWatcher: @unchecked Sendable {
    private var stream: FSEventStreamRef?
    private let changed: @Sendable () -> Void

    /// - Parameters:
    ///   - folders: inside the home folder. The ones Eddy reads sessions from, unless told otherwise.
    ///   - delay: changes within this many seconds come as one.
    ///   - changed: called on a background queue.
    public init(home: String = NSHomeDirectory(), folders: [String]? = nil, delay: Double = 1, changed: @escaping @Sendable () -> Void) {
        self.changed = changed
        // The folders may not exist yet, and the home folder itself would report every file on the Mac.
        let folders = (folders ?? [".claude/projects", ".config/claude/projects", ".codex/sessions", ".codex/archived_sessions",
                       ".grok/agent-host-daemon", ".grok/agent-host/sessions", ".grok/sessions", ".grok/logs"]).map { home + "/" + $0 }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<LogWatcher>.fromOpaque(info).takeUnretainedValue().changed()
        }, &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), delay, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue(label: "eddy.logs", qos: .utility))
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
