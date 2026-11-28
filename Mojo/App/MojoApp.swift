import SwiftUI

/// Mojo app entry point. Every file change goes through MojoCore's
/// FileEngine, and the app has no network access (AGENTS.md).
@main
struct MojoApp: App {
    var body: some Scene {
        WindowGroup("Mojo") {
            RootView()
                .frame(minWidth: 720, minHeight: 600)
        }
        .windowResizability(.contentMinSize)
        .commands {
            HelpCommands()
        }

        Window("Mojo Help", id: "help") {
            HelpView()
        }

        Settings {
            SettingsView()
        }
    }
}

private struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Mojo Help") { openWindow(id: "help") }
                .keyboardShortcut("?", modifiers: .command)
        }
    }
}
