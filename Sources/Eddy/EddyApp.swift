import SwiftUI
import EddyCore

/// Eddy has one window and nothing to do without it, so closing it quits rather than leaving the app running unseen.
private final class Delegate: NSObject, NSApplicationDelegate {
    // Before the first window, so it never opens in the wrong one.
    func applicationWillFinishLaunching(_ notification: Notification) { Appearance.saved.apply() }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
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
    @State private var model = AppModel()
    @State private var studio = Studio()
    @State private var meter = Meter()
    @State private var icons = ProjectIcons()
    @Environment(\.scenePhase) private var phase
    @Environment(\.openWindow) private var open

    var body: some Scene {
        Window("Eddy", id: "main") {
            RootView()
                .environment(model)
                .environment(studio)
                .environment(meter)
                .environment(icons)
                .frame(minWidth: 940, minHeight: 640)
                .task { await model.run() }
                .task { await meter.run() }
                // Several pages show them. Looks again only when there is a new project.
                .task(id: model.library.folders.count) { await icons.load(model.library) }
        }
        .defaultSize(width: 1240, height: 860)
        .onChange(of: phase) { Task { if phase == .active { await model.wake() } else { await model.rest() } } }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) { Button("Appearance…") { open(id: AppearanceView.window) }.keyboardShortcut(",") }
            CommandGroup(after: .toolbar) {
                Button("Refresh") { Task { await model.refresh() } }.keyboardShortcut("r")
                Divider()
                // Numbers stay with their page while the year is away.
                ForEach(Array(Page.allCases.enumerated()).filter { model.pages.contains($0.element) }, id: \.element) { i, page in
                    let button = Button(page.title) { model.go(to: page) }
                    if i < 9 { button.keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) } else { button }
                }
                Divider()
            }
        }
        // Not a Settings scene: macOS would add a second menu item, called Settings, for the same window.
        Window("Appearance", id: AppearanceView.window) { AppearanceView() }
            .windowResizability(.contentSize).defaultPosition(.center).commandsRemoved()
            .defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
    }
}
