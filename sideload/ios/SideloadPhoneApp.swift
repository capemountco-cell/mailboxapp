import SwiftUI

/// Sideload for iPhone — installs Mailbox on this iPhone and renews it each week, no Mac needed
/// after the first setup.
@main
struct SideloadPhoneApp: App {
    var body: some Scene {
        WindowGroup {
            PhoneView()
        }
    }
}
