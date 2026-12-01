import AppKit
import CoreGraphics
import CryptoKit
import Foundation
import Observation
import SwiftUI

/// Keeps the Mac app up to date by itself, like Camu: it checks mailbox.omniiii.com on launch and every
/// few hours, downloads a newer build in the background, checks the file matches what was published,
/// and swaps itself in. "Restart to update" applies it now; otherwise it's applied when you quit
/// (Settings › Install updates automatically, on by default).
@MainActor
@Observable
final class AppUpdater {
    static let shared = AppUpdater()
    static let autoKey = "autoInstallUpdates"
    static var autoInstall: Bool { UserDefaults.standard.object(forKey: autoKey) as? Bool ?? true }

    enum State: Equatable {
        case idle
        case downloading
        case ready(build: Int)
        /// Mailbox runs from somewhere it can't replace itself (still in Downloads, a disk image…).
        case needsMove
        case failed
    }

    private(set) var state: State = .idle
    /// Why the last try didn't work, in plain words (shown in Settings).
    private(set) var problem: String?
    private(set) var lastChecked: Date?
    private var staged: URL?
    private var timer: Timer?
    private var idleTimer: Timer?
    private var activeObserver: NSObjectProtocol?

    static let feed = URL(string: "https://mailbox.omniiii.com/api/mac-update")!

    var currentBuild: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }

    func start() {
        guard timer == nil else { return }
        Task { await check() }
        // Every hour, and whenever Mailbox comes to the front if it's been an hour since the last look.
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in await AppUpdater.shared.check() }
        }
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                                object: nil, queue: .main) { _ in
            Task { @MainActor in
                let u = AppUpdater.shared
                if Date().timeIntervalSince(u.lastChecked ?? .distantPast) > 3600 { await u.check() }
            }
        }
    }

    private struct Feed: Decodable {
        let build: Int
        let url: String
        let sha256: String?
    }

    func check() async {
        switch state {
        case .downloading, .ready: return
        default: break
        }
        guard currentBuild > 0 else { return } // a build made by hand, not by the release pipeline
        lastChecked = Date()
        problem = nil
        do {
            var request = URLRequest(url: Self.feed, timeoutInterval: 20)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { problem = "The update server didn’t answer."; return }
            let feed = try JSONDecoder().decode(Feed.self, from: data)
            guard feed.build > currentBuild, let url = URL(string: feed.url) else { return }
            guard canReplaceSelf else { state = .needsMove; return }
            state = .downloading
            let (temp, fileResponse) = try await URLSession.shared.download(from: url)
            guard (fileResponse as? HTTPURLResponse)?.statusCode == 200 else { state = .failed; problem = "The download didn’t finish."; return }
            // Keep our own copy: the download's temporary file can be cleaned up at any time.
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("Mailbox-update-\(feed.build).dmg")
            try? FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: temp, to: file)
            if let expected = feed.sha256?.lowercased(), !expected.isEmpty {
                let digest = try SHA256.hash(data: Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
                guard digest == expected else { state = .failed; problem = "The download didn’t match what was published."; return }
            }
            let app = try await Task.detached { try Self.unpack(dmg: file) }.value
            staged = app
            state = .ready(build: feed.build)
            watchForIdle()
        } catch {
            if state == .downloading { state = .failed }
            problem = (error as NSError).localizedDescription
        }
    }

    /// Restarts into the new version now.
    func restartNow() { install(relaunch: true) }

    /// Restarts into the new version by itself, but only when you're not using Mailbox: it's in the
    /// background and the Mac has been untouched for 2 minutes, or nothing has been typed or clicked
    /// for 10. Drafts save on every keystroke, so nothing is lost; it reopens where it was (in the
    /// background if it was there).
    private func watchForIdle() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in AppUpdater.shared.installIfIdle() }
        }
    }

    private func installIfIdle() {
        guard Self.autoInstall, case .ready = state else { return }
        let anyInput = CGEventType(rawValue: ~0) ?? .null
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        let inBackground = !NSApp.isActive
        guard (inBackground && idle >= 120) || idle >= 600 else { return }
        idleTimer?.invalidate()
        install(relaunch: true, quietly: inBackground)
    }

    /// Called as the app quits: puts a downloaded update in place for next time.
    func installOnQuit() {
        guard Self.autoInstall, case .ready = state, staged != nil else { return }
        install(relaunch: false)
    }

    // MARK: Installing

    private var canReplaceSelf: Bool {
        let bundle = Bundle.main.bundleURL
        if bundle.path.contains("/AppTranslocation/") || bundle.path.hasPrefix("/Volumes/") { return false }
        return FileManager.default.isWritableFile(atPath: bundle.deletingLastPathComponent().path)
    }

    private func install(relaunch: Bool, quietly: Bool = false) {
        guard let staged, canReplaceSelf else { state = .needsMove; return }
        // Only once: quitting calls installOnQuit too, which must not start a second swap.
        self.staged = nil
        idleTimer?.invalidate()
        let target = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier
        // Wait for this copy to quit, swap the bundles, and (if asked) open the new one.
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf "$1.old" && mv "$1" "$1.old" && /usr/bin/ditto "$2" "$1" && rm -rf "$1.old" || { rm -rf "$1"; mv "$1.old" "$1"; }
        /usr/bin/xattr -dr com.apple.quarantine "$1" 2>/dev/null
        \(relaunch ? (quietly ? "/usr/bin/open -g \"$1\"" : "/usr/bin/open \"$1\"") : "true")
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "mailbox-update", target, staged.path]
        do {
            try p.run()
            if relaunch { NSApp.terminate(nil) }
        } catch {
            state = .failed
        }
    }

    /// Opens the downloaded disk image, copies Mailbox.app out of it, and closes it again.
    nonisolated private static func unpack(dmg: URL) throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("mailbox-update-\(UUID().uuidString)", isDirectory: true)
        let mount = work.appendingPathComponent("mnt", isDirectory: true)
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        try run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noverify", "-mountpoint", mount.path, dmg.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }
        guard let name = try fm.contentsOfDirectory(atPath: mount.path).first(where: { $0.hasSuffix(".app") }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let out = work.appendingPathComponent(name)
        try run("/usr/bin/ditto", [mount.appendingPathComponent(name).path, out.path])
        // Only ever swap in Mailbox itself.
        guard Bundle(url: out)?.bundleIdentifier == Bundle.main.bundleIdentifier else { throw CocoaError(.fileReadCorruptFile) }
        return out
    }

    @discardableResult
    nonisolated private static func run(_ tool: String, _ args: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        return p.terminationStatus
    }
}


/// "Restart to update" in the top bar, shown only once a new version is downloaded and ready.
struct UpdatePill: View {
    private var updater: AppUpdater { AppUpdater.shared }

    var body: some View {
        if case .ready(let build) = updater.state {
            Button { updater.restartNow() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 13, weight: .semibold))
                    Text("Restart to update")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairlineStrong))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .help("A new version of Mailbox (build \(build)) is ready")
        }
    }
}

/// Settings › Updates (Mac).
struct UpdateSettings: View {
    @AppStorage(AppUpdater.autoKey) private var autoInstall = true
    private var updater: AppUpdater { AppUpdater.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $autoInstall) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Install updates automatically").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("New versions download in the background and install by themselves when you’re not using Mailbox, or when you quit it.")
                        .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Palette.blue)
            HStack(spacing: 10) {
                Text(status).font(.system(.footnote)).foregroundStyle(Palette.ink2)
                Spacer()
                if case .ready = updater.state {
                    Button("Restart to update") { updater.restartNow() }
                } else {
                    Button("Check now") { Task { await updater.check() } }
                        .disabled(updater.state == .downloading)
                }
            }
        }
    }

    private var status: String {
        let v = "Build \(updater.currentBuild)"
        switch updater.state {
        case .idle:
            if let problem = updater.problem { return "\(v) · couldn’t check for updates (\(problem))" }
            guard let checked = updater.lastChecked else { return "\(v) · checking for updates…" }
            return "\(v) · up to date, checked \(checked.formatted(date: .omitted, time: .shortened))"
        case .downloading: return "\(v) · downloading the new version…"
        case .ready(let b): return "Build \(b) is ready"
        case .needsMove: return "Move Mailbox to your Applications folder to get updates."
        case .failed: return "\(v) · couldn’t update just now (\(updater.problem ?? "unknown reason")). It will try again within the hour."
        }
    }
}
