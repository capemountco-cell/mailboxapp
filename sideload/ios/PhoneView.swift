import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Sideload for iPhone. The first time, it walks through setup one step at a time and explains
/// each one. After that it opens on a home screen with the apps and their Renew buttons.
struct PhoneView: View {
    enum Step: Int, CaseIterable {
        case pair, getVPN, connectVPN, appleID, mailbox, install
        /// First-time setup. Linking Mailbox and installing it are optional, reached from the home screen.
        static let setup: [Step] = [.pair, .connectVPN, .appleID]
    }

    @StateObject private var installer = PhoneInstaller()
    @StateObject private var downloader = IPADownloader()
    @StateObject private var connection = BuiltInConnection()
    /// Signed with a paid developer account: Sideload has its own connection, no other app needed.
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
    /// Apps installed from a file, kept so they can be renewed.
    @State private var library: [String] = AppLibrary.names
    @State private var accountMenuOpen = false
    @State private var confirmingRemove = false
    /// An app file chosen (or shared to Sideload), shown with its icon before installing.
    @State private var picked: PickedApp? = nil
    /// The app being installed, for the progress card.
    @State private var installing: PickedApp? = nil
    /// Which way the account sheet opened: changing the Apple ID, or only its password.
    @State private var passwordOnly = false
    /// What's typed in the account sheet. Nothing saved changes until Save.
    @State private var draftEmail = ""
    @State private var draftPassword = ""
    /// Every Apple ID signed in on this iPhone (passwords in the Keychain), one per line.
    @AppStorage("accounts") private var accountsList = ""
    /// The last install, so it can carry on after a rejected password is replaced.
    @State private var lastInstall: (ipa: URL, what: String)? = nil
    @State private var accountError: String? = nil
    @State private var linkText = ""
    @State private var linkError: String? = nil
    /// Something the person needs to do first, shown on the home screen.
    @State private var hint: String? = nil
    /// The action to run if they choose "Try anyway" while the connection looks off.
    @State private var pending: (() -> Void)? = nil
    @FocusState private var focus: Field?
    @Environment(\.openURL) private var openURL

    private enum Field { case email, password, link }

    private var signedIn: Bool { appleID.contains("@") && !password.isEmpty }
    private var busy: Bool { installer.phase == .working || downloader.state == .downloading }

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
        // Keeps the connection status current, so the screen updates by itself when it connects.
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
            pick(copy, fallbackName: url.deletingPathExtension().lastPathComponent)
        }
        .fileImporter(isPresented: $choosingPairing, allowedContentTypes: [.propertyList, .data]) { result in
            if case .success(let url) = result, Setup.importPairing(from: url) { paired = true }
        }
        .sheet(isPresented: Binding(get: { if case .needsCode = installer.phase { return true } else { return false } },
                                    set: { _ in })) {
            codeSheet.presentationDetents([.medium])
        }
        .sheet(isPresented: $editingAccount) { accountSheet }
        // Apple refused the saved password: ask for the new one, for this Apple ID only.
        .onChange(of: installer.phase) { _, phase in
            if case .done = phase { picked = nil; refreshLibrary() }
            if case .failed(let message) = phase, message.hasPrefix("Apple ID sign-in failed"), appleID.contains("@") {
                openAccount(passwordOnly: true)
            }
        }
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
                    Button {
                        if !Step.setup.contains(step) { finishSetup() }  // Mailbox steps: back home
                        else { go(step == .connectVPN ? .pair : Step(rawValue: step.rawValue - 1) ?? .pair) }
                    } label: {
                        Label("Back", systemImage: "chevron.left").font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.slate)
                    .frame(minHeight: 44)
                }
                Spacer()
                if let index = Step.setup.firstIndex(of: step) {
                    Text("Step \(index + 1) of \(Step.setup.count)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink2)
                }
            }
            .frame(minHeight: 44)
            HStack(spacing: 6) {
                ForEach(Step.setup, id: \.rawValue) { s in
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

    private var getVPNStep: some View { connectVPNStep }

    @ViewBuilder private var connectVPNStep: some View {
        if builtIn { builtInConnectionStep } else { connectionNotAllowedStep }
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

    /// This copy wasn't signed with a paid developer account, so it has no connection of its own.
    private var connectionNotAllowedStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(icon: "exclamationmark.triangle", title: "Sideload's connection isn't available",
                       why: "This copy of Sideload can't use its own connection: Apple only allows it with a paid developer account. On your Mac, put Sideload on this iPhone again, signed in with that Apple ID.")
            if vpnOn == true {
                StatusLine(kind: .good, text: "Connected. You're ready.")
                PrimaryButton(title: "Continue") { go(.appleID) }
            } else {
                TextLink(title: "Skip for now") { go(.appleID) }
            }
        }
    }

    private var appleIDStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(icon: "person.crop.circle", title: "Sign in with an Apple ID",
                       why: "iPhone only opens apps that are signed. Sideload signs the apps you install with your Apple ID, for free.")
            accountFields
            if let accountError {
                Text(accountError).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.bad)
            }
            PrimaryButton(title: "Save and finish") { if saveAppleID() { finishSetup() } }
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
                    StatusLine(kind: .bad, text: "Sideload's connection isn't available on this copy. Put Sideload on this iPhone again from your Mac.")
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

    /// Nothing installed from a file yet, and no Mailbox: the first-time screen.
    private var firstTime: Bool {
        library.isEmpty && !downloader.hasKey && Renewal.expiry("Mailbox") == nil
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center) {
                    Text("Sideload").font(.system(size: 34, weight: .bold)).tracking(-0.8).foregroundStyle(Theme.ink)
                    Spacer()
                    accountButton
                }
                .padding(.top, 12)

                messages

                if installer.phase == .working {
                    installingCard
                } else if let picked {
                    pickedCard(picked)
                } else if firstTime {
                    firstTimeCard
                } else {
                    installCard
                }

                if !firstTime || installer.phase == .working {
                    appsSection
                }

                Text("Sideload reminds you the day before an app stops opening.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.ink3)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 28)
            .confirmationDialog("Remove \(appleID) from this iPhone?", isPresented: $confirmingRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { signOut() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its saved password is deleted. Apps already installed keep working until they expire.")
            }
        }
        .background(Theme.page.ignoresSafeArea())
    }

    // MARK: Home cards

    /// The connection line: a coloured dot and a few words.
    private var readiness: (color: Color, text: String) {
        if vpnOn == true { return (Theme.good, "Ready to install") }
        if turningOn { return (Theme.wait, "Connecting…") }
        if builtIn { return (Theme.good, "Ready to install") }
        return (Theme.bad, "Sideload's connection isn't available")
    }

    private var readinessLine: some View {
        HStack(spacing: 8) {
            Circle().fill(readiness.color).frame(width: 8, height: 8)
            Text(readiness.text).font(.system(size: 14, weight: .semibold)).foregroundStyle(readiness.color)
        }
        .accessibilityElement(children: .combine)
    }

    private var installCard: some View {
        HomeCard {
            readinessLine
            BigButton(title: "Install an app", icon: "arrow.down.to.line") { chooseFile() }
            Text("Pick an .ipa from Files, or share one to Sideload.")
                .font(.system(size: 13)).foregroundStyle(Theme.ink2)
                .frame(maxWidth: .infinity)
        }
    }

    private var firstTimeCard: some View {
        VStack(spacing: 18) {
            IconTile(image: nil, letter: nil, size: 88, systemImage: "arrow.down.to.line")
            Text("Install your first app").font(.system(size: 24, weight: .bold)).tracking(-0.4).foregroundStyle(Theme.ink)
            Text("Choose an .ipa file from Files. Sideload signs it with your Apple ID and puts it on this iPhone.")
                .font(.system(size: 15.5)).foregroundStyle(Theme.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            BigButton(title: "Choose an app file", icon: nil) { chooseFile() }
                .padding(.top, 8)
            readinessLine
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
    }

    /// The chosen app, with its own icon, so it's clear the file was taken.
    private func pickedCard(_ app: PickedApp) -> some View {
        VStack(spacing: 18) {
            IconTile(image: app.icon, letter: app.name.first.map(String.init), size: 88, systemImage: nil)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Theme.good, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.page, lineWidth: 3))
                        .offset(x: 6, y: 6)
                        .accessibilityHidden(true)
                }
            Text(app.name).font(.system(size: 24, weight: .bold)).tracking(-0.4).foregroundStyle(Theme.ink)
            Text(app.subtitle + ". Ready to sign with your Apple ID and install.")
                .font(.system(size: 15.5)).foregroundStyle(Theme.ink2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            BigButton(title: "Install \(app.name)", icon: nil) {
                run {
                    installing = app
                    install(app.url, what: app.key)
                }
            }
            .padding(.top, 8)
            Button("Choose a different file") { chooseFile() }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.slate)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }

    /// Install progress: the app's icon, a bar and the four steps.
    private var installingCard: some View {
        let name = installing?.name ?? installerName
        let step = installProgressStep
        return VStack(alignment: .leading, spacing: 20) {
            HomeCard(centered: true) {
                IconTile(image: installing?.icon ?? AppLibrary.icon(installerName),
                         letter: name.first.map(String.init), size: 72, systemImage: nil)
                VStack(spacing: 4) {
                    Text("Installing \(name)").font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(installer.status).font(.system(size: 14)).foregroundStyle(Theme.ink2)
                        .multilineTextAlignment(.center)
                }
                ProgressView(value: installer.progress ?? Double(step) / 4)
                    .tint(Theme.slate)
                    .scaleEffect(x: 1, y: 2, anchor: .center)
                HStack {
                    Text("Step \(min(step + 1, 4)) of 4")
                    Spacer()
                    Text("Keep Sideload open")
                }
                .font(.system(size: 12.5)).foregroundStyle(Theme.ink3)
            }
            VStack(alignment: .leading, spacing: 12) {
                stepRow("Connected to this iPhone", index: 0, current: step)
                stepRow("Signed in to Apple", index: 1, current: step)
                stepRow("Signing the app", index: 2, current: step)
                stepRow("Installing on this iPhone", index: 3, current: step)
            }
            .padding(.horizontal, 6)
        }
    }

    private var installerName: String {
        if case .done(let what) = installer.phase { return what }
        return installing?.key ?? "the app"
    }

    /// Which of the four steps is under way, from the engine's status.
    private var installProgressStep: Int {
        let s = installer.status.lowercased()
        if (installer.progress ?? 0) > 0.55 { return 3 }
        if s.contains("certificate") || s.contains("signing the app") { return 2 }
        if s.contains("signing in") || s.contains("code") { return 1 }
        return 0
    }

    private func stepRow(_ title: String, index: Int, current: Int) -> some View {
        HStack(spacing: 12) {
            Group {
                if index < current {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
                } else if index == current {
                    ProgressView().tint(Theme.slate)
                } else {
                    Image(systemName: "circle").foregroundStyle(Theme.hairline)
                }
            }
            .font(.system(size: 20))
            .frame(width: 22, height: 22)
            Text(title)
                .font(.system(size: 15, weight: index == current ? .semibold : .medium))
                .foregroundStyle(index < current ? Theme.good : index == current ? Theme.ink : Theme.ink3)
        }
    }

    /// Done, failed, or something needed: one message at the top, only when there is one.
    @ViewBuilder private var messages: some View {
        if case .done(let what) = installer.phase {
            Notice(good: true, title: "\(AppLibrary.displayName(what)) is installed",
                   detail: what == "Sideload"
                       ? "Sideload is renewed."
                       : "The first time, open Settings › General › VPN & Device Management, tap your Apple ID and Trust.") {
                installer.reset()
            }
        } else if case .failed(let message) = installer.phase {
            Notice(good: false, title: "Not installed", detail: message) { installer.reset() }
        } else if let hint {
            VStack(alignment: .leading, spacing: 10) {
                Notice(good: false, title: "One more step", detail: hint) { self.hint = nil; pending = nil }
                if let pending {
                    SmallButton(title: "Try anyway") { self.hint = nil; self.pending = nil; pending() }
                }
            }
        } else if let connectionError, !turningOn {
            Notice(good: false, title: "Connection", detail: connectionError) { self.connectionError = nil }
        } else if !builtIn {
            Notice(good: false, title: "Sideload's connection isn't available",
                   detail: "This copy of Sideload can't use its own connection: Apple only allows it with a paid developer account. On your Mac, put Sideload on this iPhone again, signed in with that Apple ID.")
        } else if case .failed(let message) = downloader.state {
            Notice(good: false, title: "Couldn't get Mailbox", detail: message)
        }
    }

    // MARK: Your apps

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("YOUR APPS")
                .font(.system(size: 13, weight: .semibold)).tracking(0.5).foregroundStyle(Theme.ink2)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(library, id: \.self) { key in
                    appRow(key: key, name: AppLibrary.displayName(key), icon: AppLibrary.icon(key), systemImage: nil) {
                        if let ipa = AppLibrary.url(key) {
                            run {
                                installing = PickedApp(url: ipa, key: key, name: AppLibrary.displayName(key),
                                                       subtitle: "", icon: AppLibrary.icon(key))
                                install(ipa, what: key)
                            }
                        }
                    }
                    .contextMenu {
                        Button("Remove from this list", role: .destructive) { AppLibrary.remove(key); refreshLibrary() }
                    }
                    rowDivider
                }
                if downloader.hasKey || Renewal.expiry("Mailbox") != nil {
                    appRow(key: "Mailbox", name: "Mailbox", icon: nil, systemImage: nil) {
                        installing = PickedApp(url: URL(fileURLWithPath: "/"), key: "Mailbox", name: "Mailbox", subtitle: "", icon: nil)
                        Task { await installMailbox() }
                    }
                    rowDivider
                }
                appRow(key: "Sideload", name: "Sideload", icon: nil, systemImage: "arrow.down.to.line") { renewSideload() }
            }
            .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: Theme.ink.opacity(0.06), radius: 3, y: 1)
        }
    }

    private var rowDivider: some View {
        Rectangle().fill(Theme.hairline.opacity(0.6)).frame(height: 1).padding(.leading, 76)
    }

    /// Days left before an app stops opening, as a fraction of its whole time, and in words.
    private func timeLeft(_ key: String) -> (fraction: Double, text: String, urgent: Bool, expired: Bool)? {
        guard let expiry = Renewal.expiry(key) else { return nil }
        let total = Double(Renewal.lifetimeDays(key)) * 24 * 3600
        let left = expiry.timeIntervalSinceNow
        let days = Int((left / 86400).rounded(.down))
        if left <= 0 { return (0, "Expired", true, true) }
        let text = days < 1 ? "Expires today" : days == 1 ? "Expires tomorrow" : "\(days) days left"
        return (max(0.03, min(1, left / total)), text, days <= 1, false)
    }

    private func appRow(key: String, name: String, icon: UIImage?, systemImage: String?, renew: @escaping () -> Void) -> some View {
        let left = timeLeft(key)
        let tone = left?.expired == true ? Theme.bad : left?.urgent == true ? Theme.warn : Theme.good
        return HStack(spacing: 14) {
            IconTile(image: icon, letter: systemImage == nil ? name.first.map(String.init) : nil, size: 46,
                     systemImage: systemImage, filled: systemImage != nil)
            VStack(alignment: .leading, spacing: 6) {
                Text(name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                if let left {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.track)
                            Capsule().fill(tone).frame(width: geo.size.width * left.fraction)
                        }
                    }
                    .frame(height: 4)
                    Text(left.text).font(.system(size: 12.5, weight: left.urgent ? .semibold : .regular))
                        .foregroundStyle(left.urgent ? tone : Theme.ink2)
                } else {
                    Text("Not installed yet").font(.system(size: 12.5)).foregroundStyle(Theme.ink2)
                }
            }
            Spacer(minLength: 8)
            Button(action: renew) {
                Text(left == nil ? "Install" : "Renew")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(left?.urgent == true ? .white : Theme.slate)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(left?.urgent == true ? Theme.slate : Theme.tint, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .opacity(busy ? 0.45 : 1)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    // MARK: Actions on home

    private func chooseFile() {
        if checkAccount() { choosingIPA = true }
    }

    /// Reads a chosen app file's name, version and icon, keeps it for renewing, and shows it.
    private func pick(_ file: URL, fallbackName: String) {
        let info = AppFile.info(file)
        let name = (info?.name.isEmpty == false ? info?.name : nil) ?? fallbackName
        let key = AppLibrary.key(for: name)
        let kept = AppLibrary.keep(file, as: key, icon: info?.iconData) ?? file
        refreshLibrary()
        var parts: [String] = []
        if let v = info?.version, !v.isEmpty { parts.append("Version \(v)") }
        if let size = info?.size, size > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        installer.reset()
        picked = PickedApp(url: kept, key: key, name: name,
                           subtitle: parts.isEmpty ? "App file" : parts.joined(separator: " · "),
                           icon: info?.icon)
    }

    private func renewSideload() {
        run {
            if let ipa = SelfPack.ipa() {
                installing = PickedApp(url: ipa, key: "Sideload", name: "Sideload", subtitle: "", icon: nil)
                install(ipa, what: "Sideload")
            } else {
                installer.phase = .failed("Couldn't prepare Sideload to renew itself. Renew it from Sideload on your Mac this time.")
            }
        }
    }

    // MARK: - Apple ID menu

    /// Free Apple IDs make 7-day profiles; paid developer accounts make year-long ones.
    private var paidAccount: Bool {
        guard let expiry = SigningProfile.own?["ExpirationDate"] as? Date,
              let created = SigningProfile.own?["CreationDate"] as? Date else { return false }
        return expiry.timeIntervalSince(created) > 30 * 24 * 3600
    }

    private var initial: String { appleID.first.map { String($0).uppercased() } ?? "?" }

    /// Top right: your Apple ID as a round button. It opens a drop-down of the Apple IDs saved
    /// on this iPhone; picking one switches to it. Nothing here can change a saved password.
    @ViewBuilder private var accountButton: some View {
        if appleID.contains("@") {
            Menu {
                Section(signedIn ? "Signed in" : "Password needed") {
                    ForEach(savedAccounts, id: \.self) { account in
                        Button { if account != appleID { switchTo(account) } } label: {
                            if account == appleID { Label(account, systemImage: "checkmark") } else { Text(account) }
                        }
                    }
                }
                Section {
                    if !signedIn {
                        Button { openAccount(passwordOnly: true) } label: { Label("Enter password…", systemImage: "key") }
                    }
                    Button { openAccount(passwordOnly: false) } label: { Label("Add an Apple ID…", systemImage: "plus") }
                }
                Section {
                    Button { renewSideload() } label: { Label("Renew Sideload", systemImage: "arrow.clockwise") }
                    Button {
                        installer.reset()
                        step = paired ? afterPairing : .pair
                        setupDone = false
                    } label: { Label("Show setup steps again", systemImage: "list.number") }
                }
                Section {
                    Button(role: .destructive) { confirmingRemove = true } label: {
                        Label("Remove this Apple ID…", systemImage: "trash")
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    avatar(size: 32)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.ink2)
                }
                .padding(.leading, 4).padding(.trailing, 10)
                .frame(height: 40)
                .background(Color.white, in: Capsule())
                .shadow(color: Theme.ink.opacity(0.08), radius: 2, y: 1)
                .overlay(alignment: .topTrailing) {
                    if !signedIn { Circle().fill(Theme.bad).frame(width: 10, height: 10).offset(x: 1, y: -1) }
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Apple ID: \(appleID)")
            .accessibilityHint("Choose a saved Apple ID or add one")
        } else {
            SmallButton(title: "Sign in") { openAccount(passwordOnly: false) }
        }
    }

    private func avatar(size: CGFloat) -> some View {
        Text(initial)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.slate, in: Circle())
            .accessibilityHidden(true)
    }

    /// Apple IDs saved on this iPhone, the signed-in one first.
    private var savedAccounts: [String] {
        var list = accountsList.split(separator: "\n").map(String.init).filter { $0.contains("@") }
        if appleID.contains("@") { list.removeAll { $0 == appleID }; list.insert(appleID, at: 0) }
        return list
    }

    private func remember(_ account: String) {
        var list = accountsList.split(separator: "\n").map(String.init)
        if !list.contains(account) { list.append(account) }
        accountsList = list.joined(separator: "\n")
    }

    private func forget(_ account: String) {
        accountsList = accountsList.split(separator: "\n").map(String.init).filter { $0 != account }.joined(separator: "\n")
    }

    /// Closes the menu, then opens the account sheet once the menu is gone. The saved Apple ID
    /// and password stay as they are: the sheet works on its own copy until Save.
    private func openAccount(passwordOnly: Bool) {
        accountMenuOpen = false
        self.passwordOnly = passwordOnly
        accountError = nil
        draftEmail = passwordOnly ? appleID : ""
        draftPassword = ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            editingAccount = true
            focus = passwordOnly ? .password : .email
        }
    }

    private func switchTo(_ account: String) {
        accountMenuOpen = false
        appleID = account
        password = PasswordStore.load(account) ?? ""
        hint = nil
    }

    /// Signs out of the current Apple ID (its password is removed from this iPhone) and
    /// switches to another saved one, if there is one.
    private func signOut() {
        accountMenuOpen = false
        let current = appleID
        if !current.isEmpty { PasswordStore.delete(current); forget(current) }
        if let next = savedAccounts.first(where: { $0 != current }) {
            appleID = next
            password = PasswordStore.load(next) ?? ""
        } else {
            appleID = ""
            password = ""
        }
        hint = nil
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
                       : "The first time, open Settings › General › VPN & Device Management, tap your Apple ID and Trust. If the app asks, turn on Developer Mode in Settings › Privacy & Security.") {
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
            Text(passwordOnly ? "Apple didn't accept the saved password" : signedIn ? "Use another Apple ID" : "Sign in with an Apple ID")
                .font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(passwordOnly
                 ? "Enter the new password for this Apple ID. The install carries on after you save."
                 : signedIn
                    ? "You stay signed in as \(appleID) until this one is saved. Nothing changes if you cancel. Both stay saved, so you can switch back from the menu."
                    : "Sideload signs apps with this Apple ID. The password stays in this iPhone's Keychain and is only sent to Apple.")
                .font(.system(size: 15)).foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                if passwordOnly {
                    HStack(spacing: 12) {
                        avatar(size: 32)
                        Text(appleID).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).frame(height: 52)
                } else {
                    TextField("Email", text: $draftEmail, prompt: Text("Apple ID email").foregroundStyle(Theme.ink2.opacity(0.6)))
                        .textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .email)
                        .onSubmit { focus = .password }
                        .padding(.horizontal, 14).frame(height: 52)
                }
                Divider().overlay(Theme.hairline)
                SecureField("Password", text: $draftPassword,
                            prompt: Text(passwordOnly ? "New password" : "Apple ID password").foregroundStyle(Theme.ink2.opacity(0.6)))
                    .textContentType(.password)
                    .submitLabel(.done)
                    .focused($focus, equals: .password)
                    .onSubmit(saveDraft)
                    .padding(.horizontal, 14).frame(height: 52)
            }
            .font(.system(size: 17))
            .foregroundStyle(Theme.ink)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline))
            if let accountError {
                Text(accountError).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.bad)
            }
            PrimaryButton(title: passwordOnly ? "Save and try again" : signedIn ? "Sign in and switch" : "Save") { saveDraft() }
            TextLink(title: "Cancel") { editingAccount = false }
            Spacer(minLength: 0)
        }
        .padding(24)
        .background(Theme.page.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }

    /// Saves what's typed in the account sheet: a new password for the signed-in Apple ID, or
    /// another Apple ID to switch to.
    private func saveDraft() {
        let email = (passwordOnly ? appleID : draftEmail).trimmingCharacters(in: .whitespaces)
        guard email.contains("@") else { accountError = "Enter the Apple ID email."; focus = .email; return }
        guard !draftPassword.isEmpty else { accountError = "Enter the password."; focus = .password; return }
        PasswordStore.save(draftPassword, for: email)
        remember(email)
        appleID = email
        password = draftPassword
        draftPassword = ""
        accountError = nil
        focus = nil
        editingAccount = false
        if passwordOnly, let last = lastInstall {
            installer.reset()
            run { install(last.ipa, what: last.what) }
        }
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

    /// The step after pairing: the connection.
    private var afterPairing: Step { .connectVPN }
    private var connectionName: String { "Sideload's connection" }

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

    private func refreshLibrary() { library = AppLibrary.names }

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
            // An app file shared to Sideload ("Open in Sideload" from Files, Safari or Mail).
            let scoped = url.startAccessingSecurityScopedResource()
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: url, to: copy)
            if scoped { url.stopAccessingSecurityScopedResource() }
            pick(copy, fallbackName: url.deletingPathExtension().lastPathComponent)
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
        remember(appleID)
        accountError = nil
        focus = nil
        return true
    }

    /// On the home screen: is everything there to install? If not, says what and returns false.
    private func checkAccount() -> Bool {
        if !paired {
            hint = "This iPhone isn't paired. Tap your Apple ID at the top, then Show setup steps again."
            return false
        }
        if !signedIn {
            hint = nil
            openAccount(passwordOnly: appleID.contains("@"))
            accountError = "Add your Apple ID password to install."
            return false
        }
        return true
    }

    /// Runs an install action, first making sure the account is there and the connection is on.
    /// If the connection looks off, it explains, and offers "Try anyway" in case the check is wrong.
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
            hint = "Sideload's connection isn't available on this copy. On your Mac, put Sideload on this iPhone again, signed in with your paid developer Apple ID."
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
            // Straight to the step that links it, rather than a message about where to find it.
            hint = nil
            step = .mailbox
            setupDone = false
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
        guard signedIn else { openAccount(passwordOnly: appleID.contains("@")); return }
        focus = nil
        lastInstall = (ipa, what)
        PasswordStore.save(password, for: appleID)
        remember(appleID)
        installer.install(ipa: ipa, what: what, appleID: appleID, password: password)
    }
}
