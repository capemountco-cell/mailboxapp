// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MailboxCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MailboxCore", targets: ["MailboxCore"]),
    ],
    targets: [
        .target(name: "MailboxCore"),
        .testTarget(name: "MailboxCoreTests", dependencies: ["MailboxCore"]),
    ]
)
