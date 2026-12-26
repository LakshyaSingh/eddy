import SwiftUI
import EddyCore

/// Looks for new versions on GitHub and puts them in place, only after a press.
@MainActor @Observable
final class Updater {
    enum State: Equatable {
        case idle, checking, current, available(Release), installing(Release), failed(String)
    }
    private(set) var state = State.idle
    var checksDaily = UserDefaults.standard.object(forKey: "checksUpdatesDaily") as? Bool ?? true {
        didSet { UserDefaults.standard.set(checksDaily, forKey: "checksUpdatesDaily") }
    }
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    /// Only the downloaded app replaces itself. A copy someone built may hold changes of their own.
    static let isDownload = Bundle.main.object(forInfoDictionaryKey: "EddyDownload") as? Bool ?? false

    /// A newer version, once one was found.
    var release: Release? {
        switch state {
        case .available(let r), .installing(let r): r
        default: nil
        }
    }

    func run() async {
        while !Task.isCancelled {
            let last = UserDefaults.standard.object(forKey: "checkedUpdates") as? Date ?? .distantPast
            if checksDaily, last < .now.addingTimeInterval(-86400) { await check(quietly: true) }
            try? await Task.sleep(for: .seconds(3600), tolerance: .seconds(300))
        }
    }

    /// - Parameter quietly: not asked for, so a failure is not worth a word.
    func check(quietly: Bool = false) async {
        switch state {
        case .checking, .installing: return
        default: break
        }
        let before = state
        if !quietly { state = .checking }
        do {
            let r = try await Release.latest()
            UserDefaults.standard.set(Date.now, forKey: "checkedUpdates")
            withAnimation(Motion.settle) { state = r.isNewer(than: Self.version) ? .available(r) : .current }
        } catch {
            withAnimation(Motion.settle) { state = quietly ? before : .failed(error.localizedDescription) }
        }
    }

    func install(_ release: Release) async {
        if case .installing = state { return }
        withAnimation(Motion.settle) { state = .installing(release) }
        do {
            try await Installer.replace(Bundle.main.bundleURL, with: release)
            Installer.reopen(Bundle.main.bundleURL)
            NSApp.terminate(nil)
        } catch {
            withAnimation(Motion.settle) { state = .failed(error.localizedDescription) }
        }
    }
}

/// Swaps the app for the one on a downloaded disk image.
private enum Installer {
    enum Failure: LocalizedError {
        case place, image, app, swap(String)
        var errorDescription: String? {
            switch self {
            case .place: "Move Eddy to your Applications folder first, then open it from there and try again."
            case .image: "The disk image could not be opened."
            case .app: "The downloaded app did not pass its check, so nothing was installed."
            case .swap(let why): "macOS did not let Eddy replace itself. Download the new version from GitHub instead. (\(why))"
            }
        }
    }

    static func replace(_ app: URL, with release: Release) async throws {
        let fm = FileManager.default, home = app.deletingLastPathComponent()
        // A downloaded app that was never moved runs from a read-only copy macOS makes of it.
        guard !app.path.contains("/AppTranslocation/"), fm.isWritableFile(atPath: home.path) else { throw Failure.place }
        let scratch = fm.temporaryDirectory.appending(path: "eddy-update-" + UUID().uuidString), mount = scratch.appending(path: "image")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: scratch) }
        let image = try await release.download(to: scratch)
        guard await run("/usr/bin/hdiutil", "attach", image.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path) else { throw Failure.image }
        let copy = home.appending(path: ".Eddy-\(UUID().uuidString).app")
        var problem: Error?
        do {
            let new = mount.appending(path: "Eddy.app"), info = Bundle(url: new)?.infoDictionary
            guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, info?["CFBundleShortVersionString"] as? String == release.version,
                  await run("/usr/bin/codesign", "--verify", "--deep", "--strict", new.path) else { throw Failure.app }
            do {
                try fm.copyItem(at: new, to: copy)
                // The running copy keeps its own files until it quits.
                _ = try fm.replaceItemAt(app, withItemAt: copy)
            } catch { throw Failure.swap(error.localizedDescription) }
        } catch { problem = error }
        try? fm.removeItem(at: copy)
        _ = await run("/usr/bin/hdiutil", "detach", mount.path, "-force")
        if let problem { throw problem }
    }

    /// Waits for this copy to end, then opens the new one.
    static func reopen(_ app: URL) {
        let p = Process()
        p.executableURL = URL(filePath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$1\"", String(getpid()), app.path]
        try? p.run()
    }

    private static func run(_ tool: String, _ arguments: String...) async -> Bool {
        await withCheckedContinuation { done in
            let p = Process()
            p.executableURL = URL(filePath: tool)
            p.arguments = arguments
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            p.terminationHandler = { done.resume(returning: $0.terminationStatus == 0) }
            do { try p.run() } catch { p.terminationHandler = nil; done.resume(returning: false) }
        }
    }
}

struct UpdateView: View {
    static let window = "update"
    @Environment(Updater.self) private var updater
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var updater = updater
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
            Text(words.title).font(.system(size: 22, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink).padding(.top, 12)
            Text(words.detail).font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 5)
            if let notes = updater.release?.notes, !notes.isEmpty { Notes(text: notes).padding(.top, 18) }
            buttons.padding(.top, 22)
            Toggle("Check once a day", isOn: $updater.checksDaily).toggleStyle(.checkbox).font(.system(size: 13)).foregroundStyle(Theme.quiet).padding(.top, 18)
        }
        .padding(28)
        .frame(width: 400)
        .background(Theme.canvas)
        .task { if updater.release == nil { await updater.check() } }
    }

    private var words: (title: String, detail: String) {
        switch updater.state {
        case .idle, .checking: ("Looking for updates…", "You have Eddy \(Updater.version).")
        case .current: ("You’re up to date", "Eddy \(Updater.version) is the newest version.")
        case .available(let r): ("Eddy \(r.version) is here", Updater.isDownload ? "You have \(Updater.version). Eddy closes and opens again by itself." : "You have \(Updater.version), a copy built on this Mac. Build it again to keep your own changes, or download the new version from GitHub.")
        case .installing(let r): ("Installing Eddy \(r.version)…", "Eddy opens again in a moment.")
        case .failed(let why): ("That didn’t work", why)
        }
    }

    @ViewBuilder private var buttons: some View {
        switch updater.state {
        case .idle, .checking, .installing: ProgressView().controlSize(.small).frame(height: 44)
        case .current: Button("Done") { dismiss() }.buttonStyle(MainButton())
        case .available(let r):
            if Updater.isDownload { LiveButton("Update Now", "arrow.down.circle.fill", .drop) { Task { await updater.install(r) } }.buttonStyle(MainButton()) } else {
                Button("Open GitHub") { openURL(r.page) }.buttonStyle(MainButton())
            }
        case .failed: LiveButton("Try Again", "arrow.clockwise", .spin) { Task { await updater.check() } }.buttonStyle(MainButton())
        }
    }

    /// The release notes, with their list marks and headings made plain.
    private struct Notes: View {
        let text: String
        var body: some View {
            let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        if line.hasPrefix("#") {
                            Text(line.drop { $0 == "#" || $0 == " " }).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        } else {
                            let item = line.hasPrefix("- ") || line.hasPrefix("* "), plain = item ? String(line.dropFirst(2)) : line
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if item { Circle().fill(Theme.accent).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 } }
                                Text((try? AttributedString(markdown: plain)) ?? AttributedString(plain)).font(.system(size: 13)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .frame(height: 190)
            .background(Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
        }
    }
}

/// Shows in the sidebar only while there is something to install.
struct UpdateRow: View {
    @Environment(Updater.self) private var updater
    @Environment(\.openWindow) private var open
    var body: some View {
        if let r = updater.release {
            LiveButton("Update to \(r.version)", "arrow.down.circle.fill", .drop) { open(id: UpdateView.window) }
                .buttonStyle(MainButton(compact: true)).padding(.bottom, 4)
        }
    }
}
