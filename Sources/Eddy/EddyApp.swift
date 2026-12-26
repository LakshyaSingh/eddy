import SwiftUI
import EddyCore

/// Closing the window quits Eddy, rather than leaving it running unseen. With a number in the menu bar it is still in sight,
/// so then it stays, without an icon in the Dock.
private final class Delegate: NSObject, NSApplicationDelegate {
    // Before the first window, so it never opens in the wrong one.
    func applicationWillFinishLaunching(_ notification: Notification) { Appearance.saved.apply() }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let closing = (note.object as? NSWindow).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                let left = NSApp.windows.contains { ObjectIdentifier($0) != closing && $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }
                if !left, MenuBar.saved != .off { NSApp.setActivationPolicy(.accessory) }
            }
        }
    }
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { NSApp.setActivationPolicy(.regular); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { MenuBar.saved == .off }
    // An AI's tool that is still at work is stopped and cleaned up after, so none of the prompts stay behind.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard Studio.busy else { return .terminateNow }
        Task { await Studio.finish(); app.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

/// Eddy is also its own background check: started with --watch it reads the limits once, without any window, and ends.
@main
enum Start {
    static func main() async {
        if CommandLine.arguments.contains("--watch") { _ = await Meter.check() } else { EddyApp.main() }
    }
}

struct EddyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    @State private var model: AppModel
    @State private var studio = Studio()
    @State private var meter: Meter
    @State private var icons = ProjectIcons()
    @State private var updater: Updater
    @Environment(\.scenePhase) private var phase
    @Environment(\.openWindow) private var open
    @AppStorage(MenuBar.key) private var menuBar = MenuBar.spend
    @AppStorage(Touch.key) private var haptics = true

    /// The menu bar needs both with the window closed, so neither belongs to the window.
    init() {
        let model = AppModel(), meter = Meter(), updater = Updater()
        _model = State(initialValue: model)
        _meter = State(initialValue: meter)
        _updater = State(initialValue: updater)
        Task { await model.run() }
        Task { await meter.run() }
        Task { await updater.run() }
    }

    var body: some Scene {
        Window("Eddy", id: "main") {
            Home()
                .environment(model)
                .environment(studio)
                .environment(meter)
                .environment(icons)
                .environment(updater)
                .frame(minWidth: 940, minHeight: 640)
                // Several pages show them. Looks again only when there is a new project.
                .task(id: model.library.folders.count) {
                    while !Task.isCancelled { await icons.load(model.library); try? await Task.sleep(for: .seconds(86401)) }
                }
        }
        .defaultSize(width: 1240, height: 860)
        .onChange(of: phase) { Task { if phase == .active { await model.wake() } else { await model.rest() } } }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) { Button("Check for Updates…") { open(id: UpdateView.window); Task { await updater.check() } } }
            CommandGroup(replacing: .appSettings) { Button("Appearance…") { open(id: AppearanceView.window) }.keyboardShortcut(",") }
            CommandGroup(replacing: .help) { Button("Welcome to Eddy") { open(id: "main"); model.welcoming = true } }
            CommandGroup(after: .toolbar) {
                Button("Refresh") { Task { await model.refresh() } }.keyboardShortcut("r")
                Divider()
                ForEach(model.pages) { page in
                    let button = Button(page.title) { model.go(to: page) }
                    if let key = page.shortcut { button.keyboardShortcut(key) } else { button }
                }
                Divider()
                Toggle("Trackpad Taps", isOn: $haptics)
                Divider()
            }
        }
        // Closed last time, with the number still in the menu bar, does not mean closed for good.
        .defaultLaunchBehavior(.presented)
        MenuBarExtra(isInserted: Binding(get: { menuBar != .off }, set: { if !$0 { menuBar = .off } })) {
            MenuPanel().environment(model).environment(meter).environment(icons).environment(updater)
        } label: {
            MenuNumber(shows: menuBar).environment(model).environment(meter)
        }
        .menuBarExtraStyle(.window)
        // Not a Settings scene: macOS would add a second menu item, called Settings, for the same window.
        Window("Appearance", id: AppearanceView.window) { AppearanceView() }
            .windowResizability(.contentSize).defaultPosition(.center).commandsRemoved()
            .defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
        Window("Software Update", id: UpdateView.window) { UpdateView().environment(updater) }
            .windowResizability(.contentSize).defaultPosition(.center).commandsRemoved()
            .defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
    }
}
