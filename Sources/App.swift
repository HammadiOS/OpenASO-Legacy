import SwiftUI
import AppKit

struct LegacyApp: App {
    var body: some Scene {
        WindowGroup("OpenASO Legacy") {
            RootView().frame(minWidth: 1050, minHeight: 660)
        }
        .defaultSize(width: 1220, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

@main enum EntryPoint {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--mcp-stdio") {
            let done = DispatchSemaphore(value: 0)
            Task.detached { await MCP.run(); done.signal() }
            done.wait()
        } else {
            LegacyApp.main()
        }
    }
}
