import SwiftUI

/// Sideloaded apps never update themselves, so the iPhone app checks whether a newer build is
/// out and shows one quiet line that opens Sideload to install it.
@MainActor @Observable
final class PhoneUpdate {
    static let shared = PhoneUpdate()
    private(set) var newerBuild: Int?

    private var ownBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    func check() async {
        // Builds made by hand (build 1) don't compare with released ones.
        guard ownBuild > 1, let url = URL(string: "https://mailbox.omniiii.com/api/mac-update") else { return }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let build = obj["build"] as? Int else { return }
        newerBuild = build > ownBuild ? build : nil
    }
}

struct PhoneUpdateLine: View {
    @Environment(\.openURL) private var openURL
    let build: Int

    var body: some View {
        Button {
            // Sideload for iPhone installs it straight away; without it, the downloads page.
            openURL(URL(string: "sideload://update")!) { opened in
                if !opened { openURL(URL(string: "https://mailbox.omniiii.com/get")!) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle").font(.system(size: 12, weight: .semibold))
                Text("A newer Mailbox is ready · Update").font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(Palette.blue)
            .frame(height: 30)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("A newer Mailbox, build \(build), is ready. Update with Sideload")
        .frame(maxWidth: .infinity)
        .padding(.bottom, 2)
    }
}
