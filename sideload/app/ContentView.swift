import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One window: your Apple ID, the Mailbox file, and one button.
struct ContentView: View {
    @StateObject private var installer = Installer()
    @StateObject private var downloader = IPADownloader()
    @AppStorage("appleID") private var appleID = ""
    @State private var password = ""
    @State private var ipa: URL? = IPAFinder.newestInDownloads()
    @State private var code = ""
    @State private var dropping = false

    private let ink = Color(red: 0.067, green: 0.086, blue: 0.09)
    private let muted = Color(red: 0.36, green: 0.40, blue: 0.41)

    private var canInstall: Bool {
        appleID.contains("@") && !password.isEmpty && ipa != nil && installer.phase != .working
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            steps
            fileRow
            installButton
            result
            phoneAppRow
            Text("Your Apple ID is only sent to Apple. A free Apple ID works; apps last 7 days, so open Sideload again each week to renew.")
                .font(.system(size: 11.5))
                .foregroundStyle(muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 28)
        .padding(.top, 34)
        .padding(.bottom, 24)
        .background(Color(red: 0.965, green: 0.96, blue: 0.95))
        .onAppear {
            if !appleID.isEmpty, let saved = PasswordStore.load(appleID) { password = saved }
            // Opened before from the Mailbox page: fetch the newest iPhone app again.
            if downloader.hasKey { Task { await getLatest() } }
        }
        .onOpenURL { url in
            if downloader.handle(url) { Task { await getLatest() } }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.pathExtension.lowercased() == "ipa" {
                    DispatchQueue.main.async { ipa = url }
                }
            }
            return true
        }
        .sheet(isPresented: Binding(get: { if case .needsCode = installer.phase { return true } else { return false } },
                                    set: { _ in })) {
            codeSheet
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text("Sideload").font(.system(size: 24, weight: .bold)).foregroundStyle(ink)
                Text("Put Mailbox on your iPhone").font(.system(size: 14)).foregroundStyle(muted)
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Plug in your iPhone with a cable and unlock it.", systemImage: "cable.connector")
                .font(.system(size: 13.5))
                .foregroundStyle(ink)
            VStack(spacing: 8) {
                TextField("Apple ID email", text: $appleID)
                    .textContentType(.username)
                SecureField("Apple ID password", text: $password)
                    .textContentType(.password)
            }
            .textFieldStyle(.roundedBorder)
            .controlSize(.large)
            .disabled(installer.phase == .working)
            Text("Note: any Apple ID works. It doesn't have to be the one you use on your Mac or iPhone.")
                .font(.system(size: 11.5))
                .foregroundStyle(muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var fileRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.fill").foregroundStyle(muted)
            if downloader.state == .downloading {
                ProgressView().controlSize(.small)
                Text("Getting the newest iPhone app…").font(.system(size: 12.5)).foregroundStyle(muted)
                Spacer()
            } else if case .failed(let message) = downloader.state, ipa == nil {
                Text(message).font(.system(size: 12.5)).foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Try again") { Task { await getLatest() } }.font(.system(size: 13))
            } else if let ipa, downloader.state == .ready {
                Text("Mailbox for iPhone · newest version").font(.system(size: 13, weight: .medium)).foregroundStyle(ink).lineLimit(1)
                Spacer()
                Button("Change…") { chooseFile() }.buttonStyle(.link).font(.system(size: 13))
                    .help(ipa.path)
            } else if let ipa {
                Text(ipa.lastPathComponent).font(.system(size: 13, weight: .medium)).foregroundStyle(ink).lineLimit(1)
                Spacer()
                Button("Change…") { chooseFile() }.buttonStyle(.link).font(.system(size: 13))
            } else {
                Text("Press Open in Sideload on your Mailbox page, or drop Mailbox.ipa here.")
                    .font(.system(size: 12.5)).foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Choose…") { chooseFile() }.font(.system(size: 13))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 9).fill(dropping ? Color.black.opacity(0.06) : Color.white))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.black.opacity(0.1)))
    }

    private var installButton: some View {
        Button {
            guard let ipa else { return }
            PasswordStore.save(password, for: appleID)
            installer.install(ipa: ipa, appleID: appleID, password: password)
        } label: {
            HStack(spacing: 10) {
                if installer.phase == .working { ProgressView().controlSize(.small).tint(.white) }
                Text(installer.phase == .working ? "Installing…" : "Install Mailbox")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 10).fill(ink.opacity(canInstall || installer.phase == .working ? 1 : 0.35)))
        }
        .buttonStyle(.plain)
        .disabled(!canInstall)
        .keyboardShortcut(.defaultAction)
    }

    /// Sideload for iPhone, bundled inside this app: installs and renews Mailbox from the iPhone.
    private var phoneApp: URL? { Bundle.main.url(forResource: "Sideload-iPhone", withExtension: "ipa") }

    @ViewBuilder private var phoneAppRow: some View {
        if let phoneApp {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("No Mac next time").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(ink)
                    Text("Put Sideload on your iPhone to install and renew Mailbox from the phone itself.")
                        .font(.system(size: 12)).foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("Put Sideload on iPhone") {
                    PasswordStore.save(password, for: appleID)
                    installer.install(ipa: phoneApp, appleID: appleID, password: password, phoneApp: true)
                }
                .font(.system(size: 13, weight: .semibold))
                .disabled(!appleID.contains("@") || password.isEmpty || installer.phase == .working)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.black.opacity(0.1)))
        }
    }

    @ViewBuilder private var result: some View {
        switch installer.phase {
        case .working:
            VStack(alignment: .leading, spacing: 6) {
                if let p = installer.progress { ProgressView(value: p) } else { ProgressView().progressViewStyle(.linear) }
                Text(installer.status).font(.system(size: 12.5)).foregroundStyle(muted)
            }
        case .done where installer.installingPhoneApp:
            notice(good: true,
                   title: "Sideload is on your iPhone",
                   detail: "On the iPhone: trust your Apple ID in Settings → General → VPN & Device Management, then open Sideload. It walks you through the rest. With a free Apple ID you’ll also need the free LocalDevVPN app; with a paid developer account Sideload has its own connection.")
        case .done:
            notice(good: true,
                   title: "Mailbox is on your iPhone",
                   detail: "On the iPhone, open Settings → General → VPN & Device Management, tap your Apple ID and Trust. If it asks, turn on Developer Mode in Settings → Privacy & Security. Next week, renew over Wi-Fi: no cable needed.")
        case .failed(let message):
            notice(good: false, title: "Not installed", detail: message)
        default:
            EmptyView()
        }
    }

    /// The whole block takes the colour, as in Mailbox: green when it worked, red when it didn't.
    private func notice(good: Bool, title: String, detail: String) -> some View {
        let fill = good ? Color(red: 0.882, green: 0.937, blue: 0.890) : Color(red: 0.976, green: 0.894, blue: 0.882)
        let edge = good ? Color(red: 0.78, green: 0.871, blue: 0.80) : Color(red: 0.941, green: 0.788, blue: 0.765)
        let tone = good ? Color(red: 0.18, green: 0.353, blue: 0.204) : Color(red: 0.549, green: 0.165, blue: 0.122)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: good ? "checkmark.circle" : "exclamationmark.circle").font(.system(size: 17, weight: .medium))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { installer.reset() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
        }
        .foregroundStyle(tone)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 9).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(edge))
    }

    private var codeSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Enter the code from Apple").font(.system(size: 18, weight: .bold))
            if case .needsCode(let to) = installer.phase {
                Text("Apple sent a 6-digit code to \(to).").font(.system(size: 13)).foregroundStyle(muted)
            }
            TextField("123456", text: $code)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .font(.system(size: 20, weight: .semibold, design: .monospaced))
                .onSubmit(submitCode)
            HStack {
                Button("Send again") { installer.resendCode() }.buttonStyle(.link)
                Spacer()
                Button("Cancel") { installer.reset() }
                Button("Continue", action: submitCode)
                    .keyboardShortcut(.defaultAction)
                    .disabled(code.filter(\.isNumber).count != 6)
            }
        }
        .padding(24)
        .frame(width: 360)
    }

    private func submitCode() {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else { return }
        installer.submit(code: digits)
        code = ""
    }

    private func getLatest() async {
        if let url = await downloader.fetch() { ipa = url }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ipa") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK { ipa = panel.url }
    }
}
