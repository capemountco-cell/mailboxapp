import AppKit
import SwiftUI

/// The same look as Sideload for iPhone: one accent, white rounded cards on a light grey page.
enum MacTheme {
    static let ink = Color(red: 0.063, green: 0.078, blue: 0.094)        // #101418
    static let ink2 = Color(red: 0.353, green: 0.392, blue: 0.439)       // #5A6470
    static let ink3 = Color(red: 0.420, green: 0.455, blue: 0.502)       // #6B7480
    static let page = Color(red: 0.957, green: 0.961, blue: 0.969)       // #F4F5F7
    static let slate = Color(red: 0.184, green: 0.290, blue: 0.427)      // #2F4A6D
    static let tint = Color(red: 0.933, green: 0.949, blue: 0.969)       // #EEF2F7
    static let hairline = Color(red: 0.863, green: 0.878, blue: 0.890)
    static let good = Color(red: 0.165, green: 0.478, blue: 0.282)       // #2A7A48
    static let bad = Color(red: 0.549, green: 0.165, blue: 0.122)
}

struct MacCard<Content: View>: View {
    var centered = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 16) { content }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: MacTheme.ink.opacity(0.06), radius: 3, y: 1)
    }
}

struct MacBigButton: View {
    let title: String
    var working = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if working { ProgressView().controlSize(.small).tint(.white) }
                Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(MacTheme.slate.opacity(enabled || working ? 1 : 0.4),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// An app's icon in a rounded tile: its real icon, else its first letter, else a symbol.
struct MacIconTile: View {
    let image: NSImage?
    let letter: String?
    let size: CGFloat
    var systemImage: String? = nil
    var filled = false

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else if let letter {
                Text(letter.uppercased())
                    .font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(MacTheme.slate)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(MacTheme.tint)
            } else {
                Image(systemName: systemImage ?? "arrow.down.to.line")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(filled ? .white : MacTheme.slate)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(filled ? MacTheme.slate : MacTheme.tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// What an app file says about itself (name, version, size, icon), read by the engine.
struct MacAppInfo {
    let name: String
    let version: String
    let size: Int64
    let icon: NSImage?

    var subtitle: String {
        var parts: [String] = []
        if !version.isEmpty { parts.append("Version \(version)") }
        if size > 0 { parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
        return parts.isEmpty ? "App file" : parts.joined(separator: " · ")
    }

    static func read(_ ipa: URL) -> MacAppInfo? {
        guard let engine = Bundle.main.url(forResource: "sideload-engine", withExtension: nil) else { return nil }
        let icon = FileManager.default.temporaryDirectory.appendingPathComponent("sideload-icon-\(UUID().uuidString).png")
        let p = Process()
        p.executableURL = engine
        p.arguments = ["--info", ipa.path, icon.path]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], obj["event"] == nil else { return nil }
        defer { try? FileManager.default.removeItem(at: icon) }
        return MacAppInfo(name: obj["name"] as? String ?? "",
                          version: obj["version"] as? String ?? "",
                          size: (obj["size"] as? NSNumber)?.int64Value ?? 0,
                          icon: (obj["icon"] as? Bool ?? false) ? (try? Data(contentsOf: icon)).flatMap(NSImage.init(data:)) : nil)
    }
}

/// An iPhone this Mac can see, listed by the engine.
struct MacDevice: Identifiable, Equatable {
    let udid: String
    let name: String
    let wifi: Bool
    var id: String { udid }

    /// The connected iPhones (each once), or none if the engine can't say.
    static func list() async -> [MacDevice] {
        await Task.detached {
            guard let engine = Bundle.main.url(forResource: "sideload-engine", withExtension: nil) else { return [] }
            let p = Process()
            p.executableURL = engine
            p.arguments = ["--devices"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return [] }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = obj["devices"] as? [[String: Any]] else { return [] }
            return list.compactMap { d in
                guard let udid = d["udid"] as? String else { return nil }
                return MacDevice(udid: udid, name: d["name"] as? String ?? "iPhone", wifi: d["wifi"] as? Bool ?? false)
            }
        }.value
    }
}
