import AppKit
import SwiftUI

/// Sideload — a tiny free Mac app that installs apps on your iPhone with one button.
@main
struct SideloadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Sideload", id: "main") {
            ContentView()
                .frame(width: 440)
                .fixedSize(horizontal: false, vertical: true)
                .preferredColorScheme(.light)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
    }
}

/// Sideload is drawn in one light look (white cards on a light grey page). On a Mac in Dark Mode
/// the system's own fields and buttons would turn white-on-white, so the whole app, its sheets
/// and menus included, always uses the light appearance.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
    }
}
