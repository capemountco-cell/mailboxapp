import Foundation
import Security

/// Runs the bundled sideload-engine and turns its JSON lines into state the window shows.
@MainActor
final class Installer: ObservableObject {
    enum Phase: Equatable { case idle, working, needsCode(String), done, failed(String) }

    @Published var phase: Phase = .idle
    @Published var status = ""
    @Published var progress: Double? = nil

    private var process: Process?
    private var input: FileHandle?

    /// What the current install puts on the iPhone: Mailbox, or Sideload for iPhone.
    @Published var installingPhoneApp = false

    func install(ipa: URL, appleID: String, password: String, phoneApp: Bool = false) {
        guard let engine = Bundle.main.url(forResource: "sideload-engine", withExtension: nil) else {
            phase = .failed("Sideload is missing a part. Please download it again.")
            return
        }
        phase = .working
        status = "Starting…"
        progress = nil

        let p = Process()
        p.executableURL = engine
        installingPhoneApp = phoneApp
        // Sideload for iPhone gets this iPhone's pairing file placed inside it.
        p.arguments = phoneApp ? [ipa.path, "--with-pairing"] : [ipa.path]
        let stdin = Pipe(), stdout = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        input = stdin.fileHandleForWriting
        process = p

        var buffer = Data()
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            buffer.append(chunk)
            while let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer.subdata(in: buffer.startIndex..<nl)
                buffer.removeSubrange(buffer.startIndex...nl)
                Task { @MainActor in self?.handle(line) }
            }
        }
        p.terminationHandler = { [weak self] proc in
            Task { @MainActor in
                guard let self else { return }
                stdout.fileHandleForReading.readabilityHandler = nil
                if case .working = self.phase, proc.terminationStatus != 0 {
                    self.phase = .failed("Install stopped. Make sure your iPhone is connected and unlocked, then try again.")
                }
            }
        }
        do {
            try p.run()
            var login: [String: Any] = ["apple_id": appleID, "password": password]
            // An old Mailbox download key, if one was saved, is passed along to Sideload for
            // iPhone. It isn't needed any more: Mailbox downloads for everyone.
            if phoneApp, let key = UserDefaults.standard.string(forKey: "mailboxKey"), !key.isEmpty {
                login["mailbox_key"] = key
            }
            send(login)
        } catch {
            phase = .failed("Couldn't start the installer: \(error.localizedDescription)")
        }
    }

    func submit(code: String) {
        phase = .working
        status = "Checking the code…"
        send(["code": code])
    }

    func resendCode() {
        send(["resend": true])
    }

    func reset() {
        process?.terminate()
        phase = .idle
        status = ""
        progress = nil
    }

    private func send(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        input?.write(data + Data([0x0A]))
    }

    private func handle(_ line: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let event = obj["event"] as? String else { return }
        switch event {
        case "status":
            status = obj["text"] as? String ?? status
        case "progress":
            if let v = obj["value"] as? Double { progress = min(1, max(0, v > 1 ? v / 100 : v)) }
        case "code":
            phase = .needsCode(obj["to"] as? String ?? "your Apple devices")
        case "done":
            phase = .done
            progress = 1
        case "error":
            phase = .failed(obj["message"] as? String ?? "Something went wrong.")
        default:
            break
        }
    }
}

/// The Apple ID password is kept in the Mac's Keychain, so renewing every week is one click.
enum PasswordStore {
    private static let service = "Sideload Apple ID"

    static func load(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func delete(_ account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }

    static func save(_ password: String, for account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(password.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// Finds the newest Mailbox iPhone app in Downloads.
enum IPAFinder {
    static func newestInDownloads() -> URL? {
        guard let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        return files
            .filter { $0.pathExtension.lowercased() == "ipa" && $0.lastPathComponent.lowercased().hasPrefix("mailbox") }
            .max { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da < db
            }
    }
}

/// Gets the newest iPhone app from mailbox.omniiii.com. Mailbox is free, so no key or link is
/// needed; each visit (a weekly renew) fetches the latest version, with nothing to download by hand.
/// Older links still carry `?k=`; it's kept and passed along harmlessly.
@MainActor
final class IPADownloader: ObservableObject {
    enum State: Equatable { case idle, downloading, ready, failed(String) }

    @Published var state: State = .idle
    private var key: String {
        get { UserDefaults.standard.string(forKey: "mailboxKey") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "mailboxKey") }
    }

    /// The iPhone app is free now, so no download key is needed (an old one is still sent, harmlessly).
    var hasKey: Bool { true }

    /// Handles a link from the website (`sideload://open`) or from Mailbox (`sideload://update`),
    /// with or without an old `k`. Returns true when it was ours.
    func handle(_ url: URL) -> Bool {
        guard url.scheme == "sideload", url.host == "open" || url.host == "update" else { return false }
        if let k = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "k" })?.value, !k.isEmpty {
            key = k
        }
        return true
    }

    /// Downloads Mailbox.ipa into Sideload's own folder and returns where it is.
    func fetch() async -> URL? {
        guard let url = URL(string: "https://mailbox.omniiii.com/api/ipa")
        else { return nil }
        state = .downloading
        do {
            let (tmp, response) = try await URLSession.shared.download(from: url)
            let http = response as? HTTPURLResponse
            let type = http?.value(forHTTPHeaderField: "content-type") ?? ""
            guard http?.statusCode == 200, !type.contains("text/html") else {
                state = .failed("Couldn't get the iPhone app. Try again in a moment.")
                return nil
            }
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Sideload", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent("Mailbox.ipa")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            state = .ready
            return dest
        } catch {
            state = .failed("Couldn't get the iPhone app. Check your internet connection and try again.")
            return nil
        }
    }
}
