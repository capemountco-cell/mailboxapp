import Foundation
import Network
import NetworkExtension
import Security
import UserNotifications

/// Runs the engine on the iPhone and turns its JSON events into state the screen shows.
@MainActor
final class PhoneInstaller: ObservableObject {
    enum Phase: Equatable { case idle, working, needsCode(String), done(String), failed(String) }

    @Published var phase: Phase = .idle
    @Published var status = ""
    @Published var progress: Double? = nil
    /// What this install puts on the phone, for the "done" message.
    private var what = "Mailbox"

    func install(ipa: URL, what: String, appleID: String, password: String) {
        guard let pairing = Setup.pairingURL else {
            phase = .failed("Sideload isn't set up for this iPhone yet. Set it up from Sideload on your Mac first.")
            return
        }
        self.what = what
        phase = .working
        status = "Starting…"
        progress = nil
        let request: [String: Any] = ["apple_id": appleID, "password": password,
                                      "ipa": ipa.path, "pairing": pairing.path]
        guard let data = try? JSONSerialization.data(withJSONObject: request),
              let json = String(data: data, encoding: .utf8) else { return }
        // The engine calls back on its own threads; the box keeps this object alive until it's done.
        let box = Unmanaged.passRetained(CallbackBox(self))
        json.withCString { cJSON in
            sideload_start(cJSON, { context, event in
                guard let context, let event else { return }
                let box = Unmanaged<CallbackBox>.fromOpaque(context)
                let line = String(cString: event)
                let finished = line.contains("\"event\":\"done\"") || line.contains("\"event\":\"error\"")
                let installer = box.takeUnretainedValue().installer
                Task { @MainActor in installer?.handle(line) }
                if finished { box.release() }
            }, box.toOpaque())
        }
    }

    func submit(code: String) {
        phase = .working
        status = "Checking the code…"
        reply(["code": code])
    }

    func resendCode() { reply(["resend": true]) }

    func reset() {
        phase = .idle
        status = ""
        progress = nil
    }

    private func reply(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let json = String(data: data, encoding: .utf8) else { return }
        json.withCString { sideload_reply($0) }
    }

    fileprivate func handle(_ line: String) {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let event = obj["event"] as? String else { return }
        switch event {
        case "status":
            status = obj["text"] as? String ?? status
        case "progress":
            if let v = obj["value"] as? Double { progress = min(1, max(0, v > 1 ? v / 100 : v)) }
        case "code":
            phase = .needsCode(obj["to"] as? String ?? "your Apple devices")
        case "done":
            progress = 1
            phase = .done(what)
            Renewal.installed(what)
        case "error":
            phase = .failed(obj["message"] as? String ?? "Something went wrong.")
        default:
            break
        }
    }
}

private final class CallbackBox {
    weak var installer: PhoneInstaller?
    init(_ installer: PhoneInstaller) { self.installer = installer }
}

/// The two things the iPhone needs before Sideload can install: the pairing file the Mac version
/// placed inside this app, and the connection on.
enum Setup {
    private static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    private static var saved: URL { documents.appendingPathComponent("pairing.plist") }

    /// The pairing file: the one imported by hand, else the one the Mac put inside the app.
    /// The one the Mac placed in the app is copied to Documents the first time, so it survives
    /// an update of Sideload from an app file (which has no pairing file inside).
    static var pairingURL: URL? {
        if let bundled = Bundle.main.url(forResource: "pairing", withExtension: "plist") {
            // A newer pairing from the Mac (Put Sideload on iPhone again) replaces the kept copy.
            if let new = try? Data(contentsOf: bundled), (try? Data(contentsOf: saved)) != new {
                try? new.write(to: saved, options: .atomic)
            }
        }
        return FileManager.default.fileExists(atPath: saved.path) ? saved : nil
    }

    /// A pairing file chosen in Files (for people who set up another way).
    static func importPairing(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              (try? PropertyListSerialization.propertyList(from: data, format: nil)) != nil else { return false }
        return (try? data.write(to: saved, options: .atomic)) != nil
    }

    /// Is the connection on? Its loopback address answers on the iPhone's lockdown port when it is.
    static func vpnConnected() async -> Bool {
        await withCheckedContinuation { continuation in
            let connection = NWConnection(host: "10.7.0.1", port: 62078, using: .tcp)
            let once = OnceFlag()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.take() { connection.cancel(); continuation.resume(returning: true) }
                case .failed, .cancelled:
                    if once.take() { continuation.resume(returning: false) }
                default:
                    break
                }
            }
            connection.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
                if once.take() { connection.cancel(); continuation.resume(returning: false) }
            }
        }
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

/// Free Apple IDs make apps last 7 days. Sideload remembers when each was installed and
/// reminds the person the day before it stops opening.
enum Renewal {
    static func installed(_ what: String) {
        UserDefaults.standard.set(Date(), forKey: "installed.\(what)")
        remind(what)
    }

    static func expiry(_ what: String) -> Date? {
        if what == "Sideload", let date = ownExpiry { return date }
        guard let date = UserDefaults.standard.object(forKey: "installed.\(what)") as? Date else { return nil }
        return date.addingTimeInterval(7 * 24 * 3600)
    }

    /// When this copy of Sideload stops opening, from its own signing profile.
    private static var ownExpiry: Date? { SigningProfile.own?["ExpirationDate"] as? Date }

    static func line(_ what: String) -> String? {
        guard let date = expiry(what) else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: date).day ?? 0
        if date < Date() { return "Expired. Renew to open it again." }
        if days < 1 { return "Expires today" }
        return "Expires in \(days) day\(days == 1 ? "" : "s")"
    }

    private static func remind(_ what: String) {
        guard let date = expiry(what) else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Renew \(what)"
            content.body = "\(what) stops opening tomorrow. Open Sideload and tap Renew."
            let fire = max(date.addingTimeInterval(-24 * 3600).timeIntervalSinceNow, 60)
            let request = UNNotificationRequest(identifier: "renew.\(what)", content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: fire, repeats: false))
            center.add(request)
        }
    }
}

/// App files installed with Sideload, kept in its Documents/Apps folder so each can be renewed
/// (signed and installed again) before its 7 days run out.
enum AppLibrary {
    private static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Apps", isDirectory: true)
    }

    /// Names of the kept apps, newest first.
    static var names: [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files
            .filter { $0.pathExtension.lowercased() == "ipa" }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return a > b
            }
            .map { $0.deletingPathExtension().lastPathComponent }
            .filter { $0 != "Mailbox" && $0 != "Sideload" }
    }

    static func url(_ name: String) -> URL? {
        let url = folder.appendingPathComponent("\(name).ipa")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Copies an app file into the folder (replacing an older one of the same name).
    static func keep(_ ipa: URL, as name: String) -> URL? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dest = folder.appendingPathComponent("\(name).ipa")
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.copyItem(at: ipa, to: dest) } catch { return nil }
        return dest
    }

    static func remove(_ name: String) {
        if let url = url(name) { try? FileManager.default.removeItem(at: url) }
    }
}

/// Sideload renews itself by signing and installing its own copy again.
enum SelfPack {
    static func ipa() -> URL? {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("Sideload.ipa")
        try? FileManager.default.removeItem(at: out)
        let error = Bundle.main.bundleURL.path.withCString { app in
            out.path.withCString { dest in sideload_pack_app(app, dest) }
        }
        if let error { sideload_free(error); return nil }
        return out
    }
}

/// The Apple ID password is kept in the iPhone's Keychain, so renewing is one tap.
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

/// Gets the newest Mailbox for iPhone from the buyer's Mailbox page. The website opens
/// `sideload://open?k=<download key>`; the key is kept so renewing fetches the latest again.
@MainActor
final class IPADownloader: ObservableObject {
    enum State: Equatable { case idle, downloading, ready, failed(String) }

    @Published var state: State = .idle
    /// The download key: from the Mailbox page (sideload://open), else the one the Mac placed
    /// inside this app when it put Sideload on the iPhone.
    private var key: String {
        get {
            if let saved = UserDefaults.standard.string(forKey: "mailboxKey"), !saved.isEmpty { return saved }
            guard let url = Bundle.main.url(forResource: "mailbox", withExtension: "key"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        set { UserDefaults.standard.set(newValue, forKey: "mailboxKey") }
    }

    /// The iPhone app is free now, so no download key is needed (an old one is still sent, harmlessly).
    var hasKey: Bool { true }

    func handle(_ url: URL) -> Bool {
        guard url.scheme == "sideload",
              let k = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "k" })?.value,
              !k.isEmpty else { return false }
        key = k
        return true
    }

    func fetch() async -> URL? {
        guard let url = URL(string: "https://mailbox.omniiii.com/api/ipa")
        else { return nil }
        state = .downloading
        do {
            let (tmp, response) = try await URLSession.shared.download(from: url)
            let http = response as? HTTPURLResponse
            let type = http?.value(forHTTPHeaderField: "content-type") ?? ""
            guard http?.statusCode == 200, !type.contains("text/html") else {
                state = .failed("Couldn't get Mailbox. Open your Mailbox downloads page and tap Open in Sideload.")
                return nil
            }
            let dest = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Mailbox.ipa")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            state = .ready
            return dest
        } catch {
            state = .failed("Couldn't get Mailbox. Check your internet connection and try again.")
            return nil
        }
    }
}

/// This copy of Sideload's signing profile (what Apple allows it to do, and until when).
enum SigningProfile {
    static var own: [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let raw = try? Data(contentsOf: url),
              let start = raw.range(of: Data("<?xml".utf8)),
              let end = raw.range(of: Data("</plist>".utf8), in: start.lowerBound..<raw.endIndex)
        else { return nil }
        return try? PropertyListSerialization.propertyList(from: raw[start.lowerBound..<end.upperBound], format: nil)
            as? [String: Any]
    }
}

/// Sideload's own connection to this iPhone, Apple only allows it
/// when Sideload was signed with a paid developer account; the engine then includes it.
@MainActor
final class BuiltInConnection: ObservableObject {
    @Published private(set) var isOn = false
    private var manager: NETunnelProviderManager?
    private var observer: NSObjectProtocol?

    /// True when this copy carries the connection and Apple's profile allows a VPN.
    nonisolated static let available: Bool = {
        guard let plugins = Bundle.main.builtInPlugInsURL,
              FileManager.default.fileExists(atPath: plugins.appendingPathComponent("SideloadTunnel.appex").path),
              let entitlements = SigningProfile.own?["Entitlements"] as? [String: Any],
              let kinds = entitlements["com.apple.developer.networking.networkextension"] as? [String]
        else { return false }
        return kinds.contains("packet-tunnel-provider")
    }()

    private var providerID: String { (Bundle.main.bundleIdentifier ?? "co.capemount.sideload.phone") + ".Tunnel" }

    func load() async {
        guard Self.available else { return }
        let managers = (try? await NETunnelProviderManager.loadAllFromPreferences()) ?? []
        manager = managers.first { ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == providerID }
        update()
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .NEVPNStatusDidChange, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.update() }
            }
        }
    }

    /// Turns the connection on. The first time, iPhone asks to add a VPN configuration.
    func turnOn() async throws {
        let m = manager ?? NETunnelProviderManager()
        let proto = (m.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
        proto.providerBundleIdentifier = providerID
        proto.serverAddress = "This iPhone"
        m.protocolConfiguration = proto
        m.localizedDescription = "Sideload"
        m.isEnabled = true
        try await m.saveToPreferences()
        try await m.loadFromPreferences()
        try m.connection.startVPNTunnel()
        manager = m
        update()
    }

    func turnOff() {
        manager?.connection.stopVPNTunnel()
    }

    private func update() {
        isOn = manager?.connection.status == .connected
    }
}
