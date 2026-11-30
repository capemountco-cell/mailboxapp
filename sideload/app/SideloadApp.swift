import SwiftUI

/// Sideload — a tiny free Mac app that puts Mailbox on your iPhone with one button.
@main
struct SideloadApp: App {
    var body: some Scene {
        Window("Sideload", id: "main") {
            ContentView()
                .frame(width: 440)
                .fixedSize(horizontal: false, vertical: true)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
    }
}
