import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Sideload for iPhone. The first time, it walks through setup one step at a time and explains
/// each one. After that it opens on a home screen with the apps and their Renew buttons.
struct PhoneView: View {
    enum Step: Int, CaseIterable {
        case pair, getVPN, connectVPN, appleID, mailbox, install
    }

    @StateObject private var installer = PhoneInstaller()
    @StateObject private var downloader = IPADownloader()
    @StateObject private var connection = BuiltInConnection()
    /// Signed with a paid developer account: Sideload has its own connection, no LocalDevVPN.
    private let builtIn = BuiltInConnection.available
    @State private var connectionError: String? = nil
    @State private var turningOn = false
    @AppStorage("appleID") private var appleID = ""
    @AppStorage("setupDone") private var setupDone = false
    @State private var password = ""
    @State private var code = ""
    @State private var step: Step = .pair
    @State private var vpnOn: Bool? = nil
    @State private var paired = Setup.pairingURL != nil
    @State private var choosingIPA = false
    @State private var choosingPairing = false
    @State private var editingAccount = false
    @State private var accountError: String? = nil
    @State private var linkText = ""
    @State private var linkError: String? = nil
    /// Something the person needs to do first, shown on the home screen.
    @State private var hint: String? = nil
    /// The action to run if they choose "Try anyway" while LocalDevVPN looks off.
    @State private var pending: (() -> Void)? = nil
    @FocusState private var focus: Field?
    @Environment(\.openURL) private var openURL

    private enum Field { case email, password, link }

    private var signedIn: Bool { appleID.contains("@") && !password.isEmpty }
    private var busy: Bool { installer.phase == .working || downloader.state == .downloading }
    private let appStore = URL(string: "https://apps.apple.com/search?term=LocalDevVPN")!

    var body: some View {
        Group {
            if setupDone { home } else { setupScreen }
        }
        .background(Theme.page.ignoresSafeArea())
        .tint(Theme.slate)
        .onAppear {
            if !appleID.isEmpty, let saved = PasswordStore.load(appleID) { password = saved }
            paired = Setup.pairingURL != nil
            if !setupDone { step = paired ? afterPairing : .pair }
            Task { await connection.load() }
        }
        // Keeps the LocalDevVPN status current, so the screen updates by itself when it connects.
        .task {
            while !Task.isCancelled {
                paired = Setup.pairingURL != nil
                if installer.phase != .working { vpnOn = await Setup.vpnConnected() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onOpenURL(perform: handle)
        .fileImporter(isPresented: $choosingIPA, allowedContentTypes: [UTType(filenameExtension: "ipa") ?? .data]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: url, to: copy)
            if scoped { url.stopAccessingSecurityScopedResource() }
            run { install(copy, what: url.deletingPathExtension().lastPathComponent) }
        }
        .fileImporter(isPresented: $choosingPairing, allowedContentTypes: [.propertyList, .data]) { result in
            if case .success(let url) = result, Setup.importPairing(from: url) { paired = true }
        }
        .sheet(isPresented: Binding(get: { if case .needsCode = installer.phase { return true } else { return false } },
                                    set: { _ in })) {
            codeSheet.presentationDetents([.medium])
        }
        .sheet(isPresented: $editingAccount) { accountSheet }
    }

    // MARK: - Setup, one step at a time

    private var setupScreen: some View {
        VStack(spacing: 0) {
            setupTopBar
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    stepContent
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var setupTopBar: some View {
        VStack(spacing: 10) {
            HStack {
                if step != .pair && !(step == .install && installer.phase == .working) {
                    Button { go(step == .connectVPN && builtIn ? .pair : Step(rawValue: step.rawValue - 1) ?? .pair) } label: {
                        Label("Back", systemImage: "chevron.left").font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.slate)
                    .frame(minHeight: 44)
                }
                Spacer()
                Text("Step \(step.rawValue + 1) of \(Step.allCases.count)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink2)
            }
            .frame(minHeight: 44)
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.rawValue) { s in
                    Capsule()
                        .fill(s.rawValue <= step.rawValue ? Theme.slate : Theme.hairline)
                        .frame(height: 5)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var stepContent: some View {
        switch step {
        case .pair: pairStep
        case .getVPN: getVPNStep
        case .connectVPN: connectVPNStep
        case .appleID: appleIDStep
        case .mailbox: mailboxStep
        case .install: installStep
        }
    }

    private var pairStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(icon: "laptopcomputer.and.iphone", title: "Connect to your Mac once",
                       why: "Sideload installs apps by talking to this iPhone directly. To be allowed to, it needs a pairing file from your Mac. Sideload on the Mac puts it inside this app for you.")
            if paired {
                StatusLine(kind: .good, text: "This iPhone is paired. Nothing to do here.")
                PrimaryButton(title: "Continue") { go(afterPairing) }
            } else {
                Card {
                    NumberedSteps(items: [
                        "On your Mac, open Sideload.",
                        "Connect this iPhone to the Mac with a cable and unlock it.",
                        "Click Put Sideload on iPhone. It replaces this copy with one that's already paired.",
                    ])
                }
                StatusLine(kind: .bad, text: "Not paired yet")
                SecondaryButton(title: "I have a pairing file") { choosingPairing = true }
            }
        }
    }

    private var getVPNStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(icon: "network", title: "Get LocalDevVPN",
                       why: "iPhone only lets an app install other apps through a connection to the iPhone itself. The free LocalDevVPN app makes that connection. It stays on this iPhone: nothing goes out to the internet.")
            if vpnOn == true {
                StatusLine(kind: .good, text: "LocalDevVPN is installed and connected.")
                PrimaryButton(title: "Continue") { go(.appleID) }
            } else {
                PrimaryButton(title: "Get LocalDevVPN (free)") { openURL(appStore) }
                SecondaryButton(title: "I have it, next") { go(.connectVPN) }
            }
        }
    }

    @ViewBuilder private var connectVPNStep: some View {
        if builtIn { builtInConnectionStep } else { localDevVPNStep }
    }

    /// With a paid developer account: one button, no other app.
    private var builtInConnectionStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(icon: "power", title: "Turn on Sideload's connection",
                       why: "iPhone only lets an app install other apps through a connection to the iPhone itself. Your Apple ID is a paid developer account, so Sideload has its own connection: no other app needed. It stays on this iPhone: nothing goes out to the internet.")
            Card {
                NumberedSteps(items: [
                    "Tap Turn on connection below.",
                    "The first time, iPhone asks to add a VPN configuration. Tap Allow, then enter your passcode.",
                ])
            }
            if vpnOn == true {
                StatusLine(kind: .good, text: "Connected. You're ready.")
                PrimaryButton(title: "Continue") { go(.appleID) }
            } else {
                if let connectionError {
                    StatusLine(kind: .bad, text: connectionError)
                } else if turningOn {
                    StatusLine(kind: .waiting, text: "Turning on…")
                }
                PrimaryButton(title: "Turn on connection", working: turningOn, enabled: !turningOn) {
                    Task { await turnOnConnection() }
                }
                TextLink(title: "Skip for now") { go(.appleID) }
            }
        }
    }

    private var localDevVPNStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(icon: "power", title: "Turn on LocalDevVPN",
                       why: "Sideload can only install while LocalDevVPN is connected. You'll turn it on like this whenever you install or renew an app.")
            Card {
                NumberedSteps(items: [
                    "Open the LocalDevVPN app.",
                    "Tap Connect. The first time, tap Allow when iPhone asks to add a VPN configuration.",
                    "Come back to Sideload. This page notices by itself.",
                ])
            }
            if vpnOn == true {
                StatusLine(kind: .good, text: "Connected. You're ready.")
                PrimaryButton(title: "Continue") { go(.appleID) }
            } else {
                StatusLine(kind: .waiting, text: "Waiting for LocalDevVPN to connect…")
                SecondaryButton(title: "Get LocalDevVPN") { openURL(appStore) }
                TextLink(title: "Skip for now") { go(.appleID) }
            }
        }
    }

    private var appleIDStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(icon: "person.crop.circle", title: "Sign in with an Apple ID",
                       why: "iPhone only opens apps that are signed. Sideload signs Mailbox with your Apple ID, for free.")
            accountFields
            if let accountError {
                Text(accountError).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.bad)
            }
            PrimaryButton(title: "Save and continue") { if saveAppleID() { go(.mailbox) } }
            Text("Your password is kept in this iPhone's Keychain and only sent to Apple. Any Apple ID works, even one that isn't signed in on this iPhone. With a free Apple ID, apps last 7 days and Sideload reminds you to renew them.")
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var mailboxStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(icon: "envelope", title: "Link your Mailbox purchase",
                       why: "Sideload downloads Mailbox for you from your personal downloads page, and gets the newest version each time you renew.")
            if downloader.hasKey {
                StatusLine(kind: .good, text: "Mailbox is linked.")
                PrimaryButton(title: "Continue") { go(.install) }
            } else {
                Card {
                    NumberedSteps(items: [
                        "On this iPhone, open your personal Mailbox downloads link. It's on your thank-you page and in your purchase email.",
                        "Tap Open in Sideload.",
                        "You'll come straight back here.",
                    ])
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Or paste the link here").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink2)
                    HStack(spacing: 10) {
                        TextField("Downloads link", text: $linkText,
                                  prompt: Text("https://mailbox.omniiii.com/get?k=…").foregroundStyle(Theme.ink2.opacity(0.6)))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .keyboardType(.URL)
                            .focused($focus, equals: .link)
                            .onSubmit(useLink)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 12).frame(height: 46)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline))
                        SmallButton(title: linkText.isEmpty ? "Paste" : "Use") {
                            if linkText.isEmpty { linkText = UIPasteboard.general.string ?? "" }
                            useLink()
                        }
                    }
                    if let linkError {
                        Text(linkError).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.bad)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                StatusLine(kind: .waiting, text: "Waiting for your Mailbox link…")
                TextLink(title: "Skip, I'll install another app file") { finishSetup() }
            }
        }
    }

    @ViewBuilder private var installStep: some View {
        if case .done = installer.phase {
            VStack(alignment: .leading, spacing: 22) {
                StepHeader(icon: "checkmark.seal", title: "Mailbox is installed",
                           why: "One more thing, only this first time: tell iPhone you trust apps signed with your Apple ID.")
                Card {
                    NumberedSteps(items: [
                        "Open Settings › General › VPN & Device Management.",
                        "Under Developer App, tap your Apple ID, then Trust.",
                        "If Mailbox asks, turn on Developer Mode in Settings › Privacy & Security and restart when asked.",
                    ])
                }
                PrimaryButton(title: "Done") { finishSetup() }
            }
        } else {
            VStack(alignment: .leading, spacing: 22) {
                StepHeader(icon: "arrow.down.app", title: "Install Mailbox",
                           why: "Sideload downloads Mailbox, signs it with your Apple ID and installs it. It takes about a minute. Apple may send a 6-digit code to your devices.")
                if vpnOn == true {
                    StatusLine(kind: .good, text: "\(connectionName) is connected.")
                } else if builtIn {
                    StatusLine(kind: .good, text: "Sideload turns its connection on by itself when you tap Install.")
                } else {
                    StatusLine(kind: .bad, text: "LocalDevVPN is off. Open it and tap Connect, then come back.")
                }
                activity
                PrimaryButton(title: installer.phase == .working ? "Installing…"
                                  : downloader.state == .downloading ? "Getting Mailbox…" : "Install Mailbox",
                              working: busy, enabled: !busy) {
                    Task { await installMailbox() }
                }
                if !busy { TextLink(title: "Skip, I'll do this later") { finishSetup() } }
            }
        }
    }

    // MARK: - Home

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sideload").font(.system(size: 32, weight: .bold)).foregroundStyle(Theme.ink)
                    Text("Install Mailbox on this iPhone, and renew it each week.")
                        .font(.system(size: 15.5)).foregroundStyle(Theme.ink2)
                }
                .padding(.top, 8)

                vpnCard
                activity
                if let hint {
                    VStack(alignment: .leading, spacing: 10) {
                        Notice(good: false, title: "One more step", detail: hint) { self.hint = nil; pending = nil }
                        if let pending {
                            SmallButton(title: "Try anyway") { self.hint = nil; self.pending = nil; pending() }
                        }
                    }
                }

                section("Your apps") {
                    Card {
                        appRow("Mailbox", button: Renewal.expiry("Mailbox") == nil ? "Install" : "Renew") {
                            Task { await installMailbox() }
                        }
                        Divider().overlay(Theme.hairline)
                        appRow("Sideload", button: "Renew") {
                            run {
                                if let ipa = SelfPack.ipa() {
                                    install(ipa, what: "Sideload")
                                } else {
                                    installer.phase = .failed("Couldn't prepare Sideload to renew itself. Renew it from Sideload on your Mac this time.")
                                }
                            }
                        }
                        Divider().overlay(Theme.hairline)
                        Button { if checkAccount() { choosingIPA = true } } label: {
                            HStack {
                                Image(systemName: "doc.badge.plus").font(.system(size: 17))
                                Text("Install another app file…").font(.system(size: 16, weight: .semibold))
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink2)
                            }
                            .foregroundStyle(Theme.ink)
                            .frame(minHeight: 40)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                    }
                }

                section("Apple ID") {
                    Card {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(appleID.isEmpty ? "Not signed in" : appleID)
                                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                                    .lineLimit(1).truncationMode(.middle)
                                Text(signedIn ? "Password saved on this iPhone" : "Add your password to install")
                                    .font(.system(size: 13)).foregroundStyle(signedIn ? Theme.ink2 : Theme.bad)
                            }
                            Spacer()
                            SmallButton(title: "Change") { editingAccount = true }
                        }
                    }
                }

                Text("With a free Apple ID, apps last 7 days and you can have 3 at once, Sideload included. Sideload reminds you the day before one stops opening.")
                    .font(.system(size: 13)).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                TextLink(title: "Show the setup steps again") {
                    installer.reset()
                    step = paired ? afterPairing : .pair
                    setupDone = false
                }
            }
            .padding(20)
        }
    }

    @ViewBuilder private var vpnCard: some View {
        if vpnOn == true {
            StatusLine(kind: .good, text: "Ready. \(connectionName) is connected.")
        } else if vpnOn == nil {
            StatusLine(kind: .waiting, text: "Checking \(connectionName)…")
        } else if builtIn {
            Card {
                StatusLine(kind: turningOn ? .waiting : .good,
                           text: turningOn ? "Turning on Sideload's connection…" : "Ready. Sideload's connection turns on by itself when you install.")
                if let connectionError {
                    Text(connectionError).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.bad)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SmallButton(title: "Turn on now") { Task { await turnOnConnection() } }
                    .disabled(turningOn)
            }
        } else {
            Card {
                StatusLine(kind: .bad, text: "LocalDevVPN is off")
                Text("Sideload needs it to install and renew. Open LocalDevVPN and tap Connect, then come back. This updates by itself.")
                    .font(.system(size: 14.5)).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                SmallButton(title: "Get LocalDevVPN") { openURL(appStore) }
            }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink2)
            content()
        }
    }

    private func appRow(_ what: String, button: String, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(what).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(Renewal.line(what) ?? "Not installed with Sideload yet")
                    .font(.system(size: 13.5)).foregroundStyle(Theme.ink2)
            }
            Spacer()
            SmallButton(title: button, action: action)
                .disabled(busy)
                .opacity(busy ? 0.45 : 1)
        }
    }

    // MARK: - Shared pieces

    /// Progress while installing, or how the last install ended.
    @ViewBuilder private var activity: some View {
        switch installer.phase {
        case .working:
            Card {
                Text(installer.status).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                if let p = installer.progress { ProgressView(value: p) } else { ProgressView().progressViewStyle(.linear) }
                Text("Keep Sideload open until it's done.").font(.system(size: 13)).foregroundStyle(Theme.ink2)
            }
        case .done(let what) where setupDone:
            Notice(good: true, title: "\(what) is installed",
                   detail: what == "Sideload"
                       ? "Sideload is renewed."
                       : "If it's the first time, open Settings › General › VPN & Device Management, tap your Apple ID and Trust.") {
                installer.reset()
            }
        case .failed(let message):
            Notice(good: false, title: "Not installed", detail: message) { installer.reset() }
        default:
            if case .failed(let message) = downloader.state {
                Notice(good: false, title: "Couldn't get Mailbox", detail: message)
            }
        }
    }

    private var accountFields: some View {
        VStack(spacing: 0) {
            TextField("Email", text: $appleID, prompt: Text("Apple ID email").foregroundStyle(Theme.ink2.opacity(0.6)))
                .textContentType(.username).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
                .padding(.horizontal, 14).frame(height: 52)
            Divider().overlay(Theme.hairline)
            SecureField("Password", text: $password, prompt: Text("Apple ID password").foregroundStyle(Theme.ink2.opacity(0.6)))
                .textContentType(.password)
                .submitLabel(.done)
                .focused($focus, equals: .password)
                .padding(.horizontal, 14).frame(height: 52)
        }
        .font(.system(size: 17))
        .foregroundStyle(Theme.ink)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline))
        .disabled(installer.phase == .working)
    }

    private var accountSheet: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Apple ID").font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
            Text("Sideload signs apps with this Apple ID. The password stays in this iPhone's Keychain and is only sent to Apple.")
                .font(.system(size: 15)).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            accountFields
            if let accountError {
                Text(accountError).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.bad)
            }
            PrimaryButton(title: "Save") { if saveAppleID() { editingAccount = false } }
            TextLink(title: "Cancel") { editingAccount = false }
            Spacer(minLength: 0)
        }
        .padding(24)
        .background(Theme.page.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }

    private var codeSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Enter the code from Apple").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
            if case .needsCode(let to) = installer.phase {
                Text("Apple sent a 6-digit code to \(to).").font(.system(size: 15)).foregroundStyle(Theme.ink2)
            }
            TextField("123456", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .font(.system(size: 26, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).frame(height: 56)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline))
            PrimaryButton(title: "Continue", enabled: code.filter(\.isNumber).count == 6) { submitCode() }
            HStack {
                Button("Send again") { installer.resendCode() }
                Spacer()
                Button("Cancel") { installer.reset() }
            }
            .font(.system(size: 15, weight: .semibold))
        }
        .padding(24)
        .background(Theme.page.ignoresSafeArea())
    }

    // MARK: - Doing things

    /// The step after pairing: getting LocalDevVPN, or straight to the built-in connection.
    private var afterPairing: Step { builtIn ? .connectVPN : .getVPN }
    private var connectionName: String { builtIn ? "Sideload's connection" : "LocalDevVPN" }

    @discardableResult
    private func turnOnConnection() async -> Bool {
        turningOn = true
        connectionError = nil
        defer { turningOn = false }
        do {
            try await connection.turnOn()
        } catch {
            connectionError = "Couldn't turn on the connection. If iPhone asked to add a VPN configuration, tap Allow. (\(error.localizedDescription))"
            return false
        }
        // Give it a moment to come up, then check that the iPhone answers through it.
        for _ in 0..<8 {
            if await Setup.vpnConnected() { vpnOn = true; return true }
            try? await Task.sleep(for: .milliseconds(500))
        }
        vpnOn = false
        connectionError = "The connection is on, but this iPhone isn't answering through it yet. Try again in a moment."
        return false
    }

    private func go(_ next: Step) {
        focus = nil
        withAnimation(.easeInOut(duration: 0.2)) { step = next }
    }

    private func finishSetup() {
        focus = nil
        if case .done = installer.phase { installer.reset() }
        setupDone = true
    }

    private func handle(_ url: URL) {
        if downloader.handle(url) {
            // The link from the Mailbox downloads page.
            if setupDone {
                Task { await installMailbox() }
            } else if step.rawValue <= Step.mailbox.rawValue {
                linkError = nil
                if step == .mailbox { go(.install) }
            }
        } else if url.scheme == "sideload" && url.host == "update" {
            // Mailbox's "A newer Mailbox is ready" line.
            if setupDone { Task { await installMailbox() } }
        } else if url.pathExtension.lowercased() == "ipa" {
            run { install(url, what: url.deletingPathExtension().lastPathComponent) }
        }
    }

    /// Reads the key from a pasted downloads link (…/get?k=…).
    private func useLink() {
        let text = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: text),
              let k = comps.queryItems?.first(where: { $0.name == "k" })?.value, !k.isEmpty,
              let url = URL(string: "sideload://open?k=\(k.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? k)"),
              downloader.handle(url)
        else {
            linkError = "That doesn't look like your downloads link. It starts with https://mailbox.omniiii.com/get?k="
            return
        }
        linkError = nil
        focus = nil
        go(.install)
    }

    @discardableResult
    private func saveAppleID() -> Bool {
        appleID = appleID.trimmingCharacters(in: .whitespaces)
        guard appleID.contains("@") else { accountError = "Enter your Apple ID email."; focus = .email; return false }
        guard !password.isEmpty else { accountError = "Enter your Apple ID password."; focus = .password; return false }
        PasswordStore.save(password, for: appleID)
        accountError = nil
        focus = nil
        return true
    }

    /// On the home screen: is everything there to install? If not, says what and returns false.
    private func checkAccount() -> Bool {
        if !paired {
            hint = "This iPhone isn't paired. Tap Show the setup steps again below."
            return false
        }
        if !signedIn {
            hint = nil
            accountError = "Add your Apple ID password to install."
            editingAccount = true
            return false
        }
        return true
    }

    /// Runs an install action, first making sure the account is there and LocalDevVPN is on.
    /// If LocalDevVPN looks off, it explains, and offers "Try anyway" in case the check is wrong.
    private func run(_ action: @escaping () -> Void) {
        guard checkAccount() else { return }
        if vpnOn == true || !setupDone && !builtIn {
            hint = nil
            action()
        } else if builtIn {
            // Turn Sideload's own connection on first, then go ahead.
            hint = nil
            Task {
                if await turnOnConnection() {
                    action()
                } else {
                    hint = "Sideload's connection didn't come on. Tap Try anyway, or Turn on now above."
                    pending = action
                }
            }
        } else {
            hint = "LocalDevVPN looks off. Open LocalDevVPN, tap Connect, then come back and tap the button again."
            pending = action
        }
    }

    private func submitCode() {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else { return }
        installer.submit(code: digits)
        code = ""
    }

    private func installMailbox() async {
        guard downloader.hasKey else {
            if setupDone {
                hint = "Sideload needs your Mailbox link once. Tap Show the setup steps again below and follow the Link your Mailbox purchase step."
            } else {
                go(.mailbox)
            }
            return
        }
        run {
            Task {
                guard let ipa = await downloader.fetch() else { return }
                install(ipa, what: "Mailbox")
            }
        }
    }

    private func install(_ ipa: URL, what: String) {
        guard signedIn else { editingAccount = true; return }
        focus = nil
        PasswordStore.save(password, for: appleID)
        installer.install(ipa: ipa, what: what, appleID: appleID, password: password)
    }
}
