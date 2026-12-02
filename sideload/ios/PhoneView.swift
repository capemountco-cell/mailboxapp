import SwiftUI
import UniformTypeIdentifiers

/// Sideload for iPhone: one screen. Setup checks, your Apple ID, then Install Mailbox and the
/// weekly Renew buttons.
struct PhoneView: View {
    @StateObject private var installer = PhoneInstaller()
    @StateObject private var downloader = IPADownloader()
    @AppStorage("appleID") private var appleID = ""
    @State private var password = ""
    @State private var code = ""
    @State private var vpnOn: Bool? = nil
    @State private var paired = Setup.pairingURL != nil
    @State private var choosingIPA = false
    @State private var choosingPairing = false
    @State private var checkingVPN = false
    /// What's still needed, shown under the Install button when a button is tapped too early.
    @State private var hint: String? = nil
    @State private var passwordSaved = false
    @FocusState private var focus: Field?
    private enum Field { case email, password }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    private let ink = Color(red: 0.067, green: 0.086, blue: 0.09)
    private let ink2 = Color(red: 0.29, green: 0.333, blue: 0.341)
    private let page = Color(red: 0.969, green: 0.973, blue: 0.973)
    private let hairline = Color(red: 0.863, green: 0.878, blue: 0.882)
    private let slate = Color(red: 0.29, green: 0.333, blue: 0.376)

    private var signedIn: Bool { appleID.contains("@") && !password.isEmpty }
    /// Buttons stay tappable unless something is running. If something is missing, tapping says what.
    private var busy: Bool { installer.phase == .working || downloader.state == .downloading }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                setup
                account
                actions
                result
                Text("Your Apple ID is only sent to Apple. With a free Apple ID, apps last 7 days and you can have 3 at once, Sideload included. Sideload reminds you the day before.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .background(page.ignoresSafeArea())
        .tint(slate)
        .onAppear {
            if !appleID.isEmpty, let saved = PasswordStore.load(appleID) { password = saved; passwordSaved = true }
            refreshChecks()
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refreshChecks() } }
        .onOpenURL { url in
            if downloader.handle(url) || (url.scheme == "sideload" && url.host == "update") {
                // From the Mailbox page, or Mailbox's "A newer Mailbox is ready" line.
                Task { await installMailbox() }
            } else if url.pathExtension.lowercased() == "ipa" {
                install(url, what: url.deletingPathExtension().lastPathComponent)
            }
        }
        .fileImporter(isPresented: $choosingIPA, allowedContentTypes: [UTType(filenameExtension: "ipa") ?? .data]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: url, to: copy)
            if scoped { url.stopAccessingSecurityScopedResource() }
            install(copy, what: url.deletingPathExtension().lastPathComponent)
        }
        .sheet(isPresented: Binding(get: { if case .needsCode = installer.phase { return true } else { return false } },
                                    set: { _ in })) {
            codeSheet.presentationDetents([.medium])
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Sideload").font(.system(size: 30, weight: .bold)).foregroundStyle(ink)
            Text("Put Mailbox on this iPhone, and keep it working.").font(.system(size: 15)).foregroundStyle(ink2)
        }
        .padding(.top, 8)
    }

    // MARK: Setup

    private var setup: some View {
        card {
            check(done: paired, title: "Set up from your Mac",
                  detail: paired ? "This iPhone is paired." : "Open Sideload on your Mac, connect this iPhone and tap Put Sideload on iPhone.") {
                if !paired {
                    pill("I have a pairing file") { choosingPairing = true }.padding(.top, 4)
                }
            }
            Divider().overlay(hairline)
            check(done: vpnOn == true, title: "LocalDevVPN connected",
                  detail: checkingVPN ? "Checking…"
                      : vpnOn == true ? "Ready to install."
                      : vpnOn == false ? "Not connected yet. Open LocalDevVPN, tap Connect, then come back here. Sideload uses it to talk to this iPhone; nothing leaves your phone."
                      : "Sideload uses it to talk to this iPhone. Nothing leaves your phone.") {
                if vpnOn != true {
                    HStack(spacing: 10) {
                        pill("Get LocalDevVPN") {
                            openURL(URL(string: "https://apps.apple.com/search?term=LocalDevVPN")!)
                        }
                        pill(checkingVPN ? "Checking…" : "Check again") { refreshChecks() }
                            .disabled(checkingVPN)
                    }
                    .padding(.top, 4)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if vpnOn != true { refreshChecks() } }
        }
        .fileImporter(isPresented: $choosingPairing, allowedContentTypes: [.propertyList, .data]) { result in
            if case .success(let url) = result, Setup.importPairing(from: url) { paired = true }
        }
    }

    private func check<Extra: View>(done: Bool, title: String, detail: String,
                                    @ViewBuilder extra: () -> Extra) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 20))
                .foregroundStyle(done ? Color(red: 0.122, green: 0.42, blue: 0.231) : hairline)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(ink)
                Text(detail).font(.system(size: 13.5)).foregroundStyle(ink2).fixedSize(horizontal: false, vertical: true)
                extra()
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Account

    private var account: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Apple ID").font(.system(size: 13, weight: .semibold)).foregroundStyle(ink2)
            VStack(spacing: 0) {
                TextField("Email", text: $appleID, prompt: Text("Email").foregroundStyle(ink2.opacity(0.6)))
                    .textContentType(.username).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focus, equals: .email)
                    .onSubmit { focus = .password }
                    .padding(.horizontal, 14).frame(height: 48)
                    .contentShape(Rectangle())
                    .onTapGesture { focus = .email }
                Divider().overlay(hairline)
                SecureField("Password", text: $password, prompt: Text("Apple ID password").foregroundStyle(ink2.opacity(0.6)))
                    .textContentType(.password)
                    .submitLabel(.done)
                    .focused($focus, equals: .password)
                    .onSubmit(saveAppleID)
                    .padding(.horizontal, 14).frame(height: 48)
                    .contentShape(Rectangle())
                    .onTapGesture { focus = .password }
            }
            .foregroundStyle(ink)
            .font(.system(size: 16))
            .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hairline))
            .disabled(installer.phase == .working)
            .onChange(of: password) { _, _ in passwordSaved = false }
            .onChange(of: appleID) { _, _ in passwordSaved = false }
            HStack(alignment: .center) {
                Text("Any Apple ID works. It doesn't have to be the one on this iPhone.")
                    .font(.system(size: 12.5)).foregroundStyle(ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if passwordSaved && signedIn {
                    Label("Saved", systemImage: "checkmark")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.122, green: 0.42, blue: 0.231))
                } else {
                    pill("Save") { saveAppleID() }
                }
            }
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 10) {
            Button { Task { await installMailbox() } } label: {
                HStack(spacing: 10) {
                    if installer.phase == .working || downloader.state == .downloading {
                        ProgressView().tint(.white)
                    }
                    Text(downloader.state == .downloading ? "Getting Mailbox…"
                         : installer.phase == .working ? "Installing…" : "Install Mailbox")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(slate.opacity(busy ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(busy)

            if let hint {
                notice(good: false, title: "One more step", detail: hint) { self.hint = nil }
            }

            if !downloader.hasKey {
                Text("First time? Open your Mailbox downloads page on this iPhone and tap Open in Sideload.")
                    .font(.system(size: 12.5)).foregroundStyle(ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if case .failed(let message) = downloader.state {
                Text(message).font(.system(size: 12.5)).foregroundStyle(Color(red: 0.549, green: 0.165, blue: 0.122))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            card {
                renewRow("Mailbox", button: "Renew") { Task { await installMailbox() } }
                Divider().overlay(hairline)
                renewRow("Sideload", button: "Renew") {
                    guard stillNeeded() == nil else { return }
                    if let ipa = SelfPack.ipa() {
                        install(ipa, what: "Sideload")
                    } else {
                        installer.phase = .failed("Couldn't prepare Sideload to renew itself. Renew it from your Mac this time.")
                    }
                }
                Divider().overlay(hairline)
                Button { if stillNeeded() == nil { choosingIPA = true } } label: {
                    HStack {
                        Text("Install another app file…").font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(ink2)
                    }
                    .foregroundStyle(ink)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
    }

    private func renewRow(_ what: String, button: String, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(what).font(.system(size: 16, weight: .semibold)).foregroundStyle(ink)
                Text(Renewal.line(what) ?? "Not installed with Sideload yet").font(.system(size: 13)).foregroundStyle(ink2)
            }
            Spacer()
            Button(button, action: action)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ink)
                .padding(.horizontal, 14).frame(height: 34)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(red: 0.804, green: 0.827, blue: 0.831)))
                .buttonStyle(.plain)
                .disabled(busy)
                .opacity(busy ? 0.45 : 1)
        }
    }

    // MARK: Result

    @ViewBuilder private var result: some View {
        switch installer.phase {
        case .working:
            VStack(alignment: .leading, spacing: 6) {
                if let p = installer.progress { ProgressView(value: p) } else { ProgressView().progressViewStyle(.linear) }
                Text(installer.status).font(.system(size: 13)).foregroundStyle(ink2)
            }
        case .done(let what):
            notice(good: true, title: "\(what) is installed",
                   detail: what == "Sideload"
                       ? "Sideload is renewed for another week."
                       : "The first time, open Settings › General › VPN & Device Management, tap your Apple ID and Trust. If it asks, turn on Developer Mode in Settings › Privacy & Security.")
        case .failed(let message):
            notice(good: false, title: "Not installed", detail: message)
        default:
            EmptyView()
        }
    }

    private func notice(good: Bool, title: String, detail: String, dismiss: (() -> Void)? = nil) -> some View {
        let tone = good ? Color(red: 0.122, green: 0.42, blue: 0.231) : Color(red: 0.549, green: 0.165, blue: 0.122)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: good ? "checkmark.circle" : "exclamationmark.circle").font(.system(size: 18, weight: .medium))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { if let dismiss { dismiss() } else { installer.reset() } } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)) }
                .buttonStyle(.plain)
                .frame(width: 44, height: 44, alignment: .topTrailing)
                .accessibilityLabel("Dismiss")
        }
        .foregroundStyle(tone)
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tone.opacity(0.35)))
    }

    private var codeSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Enter the code from Apple").font(.system(size: 22, weight: .bold)).foregroundStyle(ink)
            if case .needsCode(let to) = installer.phase {
                Text("Apple sent a 6-digit code to \(to).").font(.system(size: 15)).foregroundStyle(ink2)
            }
            TextField("123456", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .font(.system(size: 26, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 14).frame(height: 56)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hairline))
            Button { submitCode() } label: {
                Text("Continue").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(slate.opacity(code.filter(\.isNumber).count == 6 ? 1 : 0.35),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(code.filter(\.isNumber).count != 6)
            HStack {
                Button("Send again") { installer.resendCode() }
                Spacer()
                Button("Cancel") { installer.reset() }
            }
            .font(.system(size: 15, weight: .semibold))
        }
        .padding(24)
        .background(page.ignoresSafeArea())
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(hairline))
    }

    /// A small outlined button, so it's clear it can be tapped.
    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(ink)
                .padding(.horizontal, 12).frame(height: 32)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(red: 0.804, green: 0.827, blue: 0.831)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Doing things

    private func refreshChecks() {
        paired = Setup.pairingURL != nil
        checkingVPN = true
        Task {
            vpnOn = await Setup.vpnConnected()
            checkingVPN = false
            if vpnOn == true, hint?.contains("LocalDevVPN") == true { hint = nil }
        }
    }

    private func saveAppleID() {
        guard appleID.contains("@") else { hint = "Enter your Apple ID email first."; focus = .email; return }
        guard !password.isEmpty else { hint = "Enter your Apple ID password first."; focus = .password; return }
        PasswordStore.save(password, for: appleID)
        passwordSaved = true
        focus = nil
        hint = nil
    }

    /// What's still missing before an install can start, shown to the person. Nil when ready.
    /// LocalDevVPN isn't checked here: the install checks it itself and says so if it's off.
    @discardableResult
    private func stillNeeded() -> String? {
        let message: String?
        if !paired {
            message = "Set Sideload up from your Mac first: open Sideload on the Mac, connect this iPhone and tap Put Sideload on iPhone."
        } else if !appleID.contains("@") {
            message = "Enter your Apple ID email above."
            focus = .email
        } else if password.isEmpty {
            message = "Enter your Apple ID password above."
            focus = .password
        } else {
            message = nil
        }
        hint = message
        return message
    }

    private func submitCode() {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else { return }
        installer.submit(code: digits)
        code = ""
    }

    private func installMailbox() async {
        guard stillNeeded() == nil else { return }
        guard downloader.hasKey else {
            hint = "Sideload needs your Mailbox link once: open your Mailbox downloads page on this iPhone and tap Open in Sideload."
            return
        }
        guard let ipa = await downloader.fetch() else { return }
        install(ipa, what: "Mailbox")
    }

    private func install(_ ipa: URL, what: String) {
        guard stillNeeded() == nil else { return }
        focus = nil
        PasswordStore.save(password, for: appleID)
        passwordSaved = true
        installer.install(ipa: ipa, what: what, appleID: appleID, password: password)
    }
}
