import SwiftUI

#if os(macOS)
import AppKit

@MainActor
final class OPALAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        EngineRuntime.shared.stop()
    }
}

@main
struct OPALApp: App {
    @NSApplicationDelegateAdaptor(OPALAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView().frame(minWidth: 900, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 760)
    }
}
#elseif os(iOS)
@main
struct OPALApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
#endif
