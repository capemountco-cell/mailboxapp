import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One window, in the same look as Sideload for iPhone: your Apple ID as a drop-down, the
/// chosen app with its own icon, one big Install button, and Sideload for iPhone below.
struct ContentView: View {
    @StateObject private var installer = Installer()
    @StateObject private var downloader = IPADownloader()
    @AppStorage("appleID") private var appleID = ""
    /// Every Apple ID saved on this Mac (passwords in the Keychain), one per line.
    @AppStorage("accounts") private var accountsList = ""
    @State private var password = ""
    @State private var ipa: URL? = nil  // nothing picked for the person: they choose the file
    @State private var devices: [MacDevice] = []
    /// Which iPhone gets the app: a device's ID, or "all".
    @AppStorage("installTarget") private var target = "all"
    @State private var info: MacAppInfo? = nil
    @State private var code = ""
    @State private var dropping = false
    @State private var addingAccount = false
    @State private var confirmingRemove = false
    @State private var draftEmail = ""
    @State private var draftPassword = ""
    @State private var accountError: String? = nil
    /// An Apple ID with its password is saved: the fields give way to the drop-down.
    @State private var accountSaved = false

    private var signedIn: Bool { appleID.contains("@") && !password.isEmpty }
    private var working: Bool { installer.phase == .working }
    private var canInstall: Bool { signedIn && ipa != nil && !working }
    private var appName: String {
        if let name = info?.name, !name.isEmpty { return name }
        return ipa?.deletingPathExtension().lastPathComponent ?? "app"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            if !accountSaved { signInCard }
            messages
            if working { progressCard } else { appCard }
            phoneAppCard
            Text("Your Apple ID is only sent to Apple. Plug in your iPhone with a cable the first time; after that Wi-Fi works.")
                .font(.system(size: 11.5)).foregroundStyle(MacTheme.ink3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24)
        .padding(.top, 30)
        .padding(.bottom, 22)
        .background(MacTheme.page)
        .task {
            // Keep the list of connected iPhones current while the window is open.
            while !Task.isCancelled {
                if !working { devices = await MacDevice.list() }
                try? await Task.sleep(for: .seconds(4))
            }
        }
        .onAppear {
            if !appleID.isEmpty, let saved = PasswordStore.load(appleID) { password = saved; remember(appleID); accountSaved = true }
            readInfo()
            // No app is picked for the person: the card stays empty until they choose a file.
        }
        .onChange(of: ipa) { _, _ in readInfo() }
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
        .sheet(isPresented: $addingAccount) { accountSheet }
        .confirmationDialog("Remove \(appleID) from this Mac?", isPresented: $confirmingRemove) {
            Button("Remove", role: .destructive) { removeAccount() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its saved password is deleted. Apps already installed keep working until they expire.")
        }
    }

    // MARK: Header and Apple ID

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text("Sideload").font(.system(size: 24, weight: .bold)).foregroundStyle(MacTheme.ink)
                Text("Install apps on your iPhone").font(.system(size: 13)).foregroundStyle(MacTheme.ink2)
            }
            Spacer()
            if accountSaved { accountMenu }
        }
    }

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

    /// Your Apple ID: a drop-down of the saved ones. Nothing here edits a saved password.
    private var accountMenu: some View {
        Menu {
            Section("Signed in") {
                ForEach(savedAccounts, id: \.self) { account in
                    Button {
                        appleID = account
                        password = PasswordStore.load(account) ?? ""
                    } label: {
                        if account == appleID { Label(account, systemImage: "checkmark") } else { Text(account) }
                    }
                }
            }
            Button("Add an Apple ID…") { draftEmail = ""; draftPassword = ""; accountError = nil; addingAccount = true }
            Divider()
            Button("Remove this Apple ID…", role: .destructive) { confirmingRemove = true }
        } label: {
            HStack(spacing: 6) {
                Text(appleID.first.map { String($0).uppercased() } ?? "?")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(MacTheme.slate, in: Circle())
                Text(appleID).font(.system(size: 12.5, weight: .medium)).foregroundStyle(MacTheme.ink)
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 140)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Choose a saved Apple ID or add one")
    }

    /// The first time (or with no saved password): the Apple ID fields, once.
    private var signInCard: some View {
        MacCard {
            Text("Sign in with an Apple ID").font(.system(size: 15, weight: .semibold)).foregroundStyle(MacTheme.ink)
            VStack(spacing: 8) {
                TextField("Apple ID email", text: $appleID).textContentType(.username)
                SecureField("Apple ID password", text: $password).textContentType(.password)
            }
            .textFieldStyle(.roundedBorder)
            .controlSize(.large)
            Text("Any Apple ID works. It's saved on this Mac, so you only enter it once.")
                .font(.system(size: 11.5)).foregroundStyle(MacTheme.ink2)
        }
    }

    // MARK: The app to install

    private var appCard: some View {
        MacCard {
            HStack(spacing: 14) {
                if ipa != nil {
                    MacIconTile(image: info?.icon, letter: appName.first.map(String.init), size: 56)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(MacTheme.good, in: Circle())
                                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                                .offset(x: 4, y: 4)
                        }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(appName).font(.system(size: 16, weight: .semibold)).foregroundStyle(MacTheme.ink).lineLimit(1)
                        Text(downloader.state == .ready ? "Newest version" : info?.subtitle ?? "App file")
                            .font(.system(size: 12.5)).foregroundStyle(MacTheme.ink2)
                    }
                    Spacer()
                    Button("Change…") { chooseFile() }.buttonStyle(.link).font(.system(size: 13))
                } else if downloader.state == .downloading {
                    MacIconTile(image: nil, letter: nil, size: 56)
                    ProgressView().controlSize(.small)
                    Text("Getting the newest app…").font(.system(size: 13)).foregroundStyle(MacTheme.ink2)
                    Spacer()
                } else {
                    MacIconTile(image: nil, letter: nil, size: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Choose an app file").font(.system(size: 15, weight: .semibold)).foregroundStyle(MacTheme.ink)
                        Text("Drop an .ipa here, or press Choose.").font(.system(size: 12.5)).foregroundStyle(MacTheme.ink2)
                    }
                    Spacer()
                    Button("Choose…") { chooseFile() }
                }
            }
            MacBigButton(title: ipa == nil ? "Install" : "Install \(appName)", enabled: canInstall) {
                guard let ipa else { return }
                saveAccount()
                installer.install(ipa: ipa, appleID: appleID, password: password, udids: chosenUDIDs)
            }
            .keyboardShortcut(.defaultAction)
            deviceRow
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(MacTheme.slate.opacity(dropping ? 0.6 : 0), lineWidth: 2))
    }

    /// The iPhones the app goes to: none yet (plug one in), the one connected, or a choice.
    @ViewBuilder private var deviceRow: some View {
        if devices.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "cable.connector").font(.system(size: 12))
                Text("Plug in your iPhone and unlock it.").font(.system(size: 12))
            }
            .foregroundStyle(MacTheme.ink2)
        } else if devices.count == 1 {
            // Always a menu, so it's clear the iPhone can be changed once another is connected.
            HStack(spacing: 8) {
                Image(systemName: "iphone").font(.system(size: 12)).foregroundStyle(MacTheme.ink2)
                Menu {
                    Button { } label: { Label(devices[0].name, systemImage: "checkmark") }
                    Divider()
                    Text("To add another iPhone, plug it in and unlock it.")
                } label: {
                    Text("Installs on \(devices[0].name)").font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: "iphone").font(.system(size: 12)).foregroundStyle(MacTheme.ink2)
                Picker("Install on", selection: $target) {
                    Text("All \(devices.count) iPhones").tag("all")
                    Divider()
                    ForEach(devices) { d in Text(d.name).tag(d.udid) }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .font(.system(size: 12))
            }
        }
    }

    /// The devices to install on; empty lets the engine use the one connected.
    private var chosenUDIDs: [String] {
        if devices.count <= 1 { return devices.map(\.udid) }
        if target != "all", devices.contains(where: { $0.udid == target }) { return [target] }
        return devices.map(\.udid)
    }

    private var progressCard: some View {
        MacCard(centered: true) {
            if installer.installingPhoneApp {
                MacIconTile(image: nil, letter: nil, size: 60, systemImage: "arrow.down.to.line", filled: true)
            } else {
                MacIconTile(image: info?.icon, letter: appName.first.map(String.init), size: 60)
            }
            VStack(spacing: 3) {
                Text("Installing \(installer.installingPhoneApp ? "Sideload" : appName)")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(MacTheme.ink)
                Text(installer.status).font(.system(size: 12.5)).foregroundStyle(MacTheme.ink2)
                    .multilineTextAlignment(.center)
            }
            if let p = installer.progress { ProgressView(value: p).tint(MacTheme.slate) }
            else { ProgressView().progressViewStyle(.linear).tint(MacTheme.slate) }
            Text("Keep your iPhone connected and unlocked.").font(.system(size: 11.5)).foregroundStyle(MacTheme.ink3)
        }
    }

    // MARK: Sideload for iPhone

    /// Sideload for iPhone, bundled inside this app.
    private var phoneApp: URL? { Bundle.main.url(forResource: "Sideload-iPhone", withExtension: "ipa") }

    @ViewBuilder private var phoneAppCard: some View {
        if let phoneApp {
            MacCard {
                HStack(spacing: 14) {
                    MacIconTile(image: nil, letter: nil, size: 44, systemImage: "iphone", filled: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sideload on iPhone").font(.system(size: 14, weight: .semibold)).foregroundStyle(MacTheme.ink)
                        Text("Install and renew apps from the iPhone itself.")
                            .font(.system(size: 12)).foregroundStyle(MacTheme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button("Put on iPhone") {
                        saveAccount()
                        installer.install(ipa: phoneApp, appleID: appleID, password: password, phoneApp: true, udids: chosenUDIDs)
                    }
                    .controlSize(.large)
                    .disabled(!signedIn || working)
                }
            }
        }
    }

    // MARK: Messages

    @ViewBuilder private var messages: some View {
        switch installer.phase {
        case .done where installer.installingPhoneApp:
            notice(good: true, title: "Sideload is on your iPhone",
                   detail: "On the iPhone: trust your Apple ID in Settings → General → VPN & Device Management, then open Sideload. It walks you through the rest.")
        case .done:
            notice(good: true, title: "\(appName) is on your iPhone",
                   detail: "The first time, open Settings → General → VPN & Device Management on the iPhone, tap your Apple ID and Trust.")
        case .failed(let message):
            notice(good: false, title: "Not installed", detail: message)
        default:
            if case .failed(let message) = downloader.state, ipa == nil {
                notice(good: false, title: "Couldn't get the app", detail: message)
            }
        }
    }

    private func notice(good: Bool, title: String, detail: String) -> some View {
        let tone = good ? MacTheme.good : MacTheme.bad
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: good ? "checkmark.circle.fill" : "exclamationmark.circle.fill").font(.system(size: 16))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                Text(detail).font(.system(size: 12.5)).foregroundStyle(MacTheme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { installer.reset() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                .buttonStyle(.plain).foregroundStyle(MacTheme.ink3)
                .accessibilityLabel("Dismiss")
        }
        .foregroundStyle(tone)
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tone.opacity(0.3)))
    }

    // MARK: Sheets

    private var accountSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add an Apple ID").font(.system(size: 18, weight: .bold))
            Text("You stay signed in as \(appleID) until this one is saved. Both stay saved on this Mac.")
                .font(.system(size: 12.5)).foregroundStyle(MacTheme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                TextField("Apple ID email", text: $draftEmail).textContentType(.username)
                SecureField("Password", text: $draftPassword).textContentType(.password)
            }
            .textFieldStyle(.roundedBorder).controlSize(.large)
            if let accountError {
                Text(accountError).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(MacTheme.bad)
            }
            HStack {
                Spacer()
                Button("Cancel") { addingAccount = false }
                Button("Sign in and switch") {
                    let email = draftEmail.trimmingCharacters(in: .whitespaces)
                    guard email.contains("@") else { accountError = "Enter the Apple ID email."; return }
                    guard !draftPassword.isEmpty else { accountError = "Enter the password."; return }
                    PasswordStore.save(draftPassword, for: email)
                    remember(email)
                    appleID = email
                    password = draftPassword
                    accountSaved = true
                    addingAccount = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 380)
    }

    private var codeSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Enter the code from Apple").font(.system(size: 18, weight: .bold))
            if case .needsCode(let to) = installer.phase {
                Text("Apple sent a 6-digit code to \(to).").font(.system(size: 13)).foregroundStyle(MacTheme.ink2)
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

    // MARK: Doing things

    private func readInfo() {
        guard let ipa else { info = nil; return }
        Task.detached(priority: .userInitiated) {
            let read = MacAppInfo.read(ipa)
            await MainActor.run { if self.ipa == ipa { info = read } }
        }
    }

    private func saveAccount() {
        PasswordStore.save(password, for: appleID)
        remember(appleID)
        accountSaved = true
    }

    private func removeAccount() {
        let current = appleID
        PasswordStore.delete(current)
        accountsList = accountsList.split(separator: "\n").map(String.init).filter { $0 != current }.joined(separator: "\n")
        if let next = savedAccounts.first(where: { $0 != current }) {
            appleID = next
            password = PasswordStore.load(next) ?? ""
        } else {
            appleID = ""
            password = ""
            accountSaved = false
        }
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
