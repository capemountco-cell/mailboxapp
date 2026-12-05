import Foundation
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif
import UserNotifications
import MailboxCore

/// A swipe action waiting a few seconds so it can be undone.
/// Undo send: how long a sent email waits on the device before it goes out (0 = off). Default 10 seconds.
enum UndoSend {
    static let key = "undoSendSeconds"
    static let choices = [0, 5, 10, 20, 30]
    static var seconds: Int { UserDefaults.standard.object(forKey: key) as? Int ?? 10 }
}

/// An email waiting out its undo seconds: shown as the "Sending to …" bar with Undo.
struct QueuedSend: Identifiable, Equatable {
    let id = UUID()
    let to: String
    let subject: String
    let deadline: Date
    let seconds: Int
}

/// A draft brought back after Undo (or a send that failed), reopened in the compose window with a note.
struct ReopenedDraft: Identifiable {
    let id = UUID()
    let draft: ComposeDraft
    var note: String? = nil
}

struct PendingAction: Identifiable, Equatable {
    enum Kind: Equatable { case archive, trash, spam, notSpam, toInbox, toNoise, snooze(Date), unsnooze }
    let id = UUID()
    let kind: Kind
    let messageID: String
    let label: String
}

@MainActor
@Observable
final class MailboxModel {
    /// The running model, for actions taken straight from a notification.
    static weak var current: MailboxModel?
    // Stored state
    private(set) var snapshot: MailboxSnapshot
    private let store: SnapshotStore
    private let engine: MailEngine
    private let assist: AssistClient

    // UI state
    var isSyncing = false
    /// Something the person has to act on (a password that stopped working, an action we undid).
    var syncProblem: SyncProblem?
    /// True only after several checks in a row couldn't reach the server — shown as one quiet line.
    var isOffline = false
    private var failedChecks = 0
    private var retryTask: Task<Void, Never>?
    var toast: PendingAction?
    var bodies: [String: MessageBody] = [:]
    var showNotificationPrimer = false
    private var pendingTask: Task<Void, Never>?
    private var pendingRevert: (() -> Void)?
    /// Other emails from the same sender moved along with a "spam" action, still waiting to be sent to the server.
    private var pendingSiblings: [MailMessage] = []
    /// The email as it was before the waiting action, so a failure can really put it back.
    private var pendingOriginal: MailMessage?
    private var autoRefresh: Task<Void, Never>?

    init(store: SnapshotStore = SnapshotStore(url: SnapshotStore.defaultURL()),
         engine: MailEngine = .live,
         assist: AssistClient = AssistClient()) {
        self.store = store
        self.engine = engine
        self.assist = assist
        self.snapshot = store.load()
        // Newsletters got their own place: split older Noise once into Newsletters and promotions.
        if snapshot.newslettersSplit != true {
            Categorizer.splitNewsletters(&snapshot.messages, lists: snapshot.senderLists)
            snapshot.newslettersSplit = true
            try? store.save(snapshot)
        }
        // Login and verification codes sorted into Spam or Noise before they were recognised: back to the Inbox.
        if snapshot.codesRescued != true {
            let recent = Date().addingTimeInterval(-30 * 86_400)
            for i in snapshot.messages.indices {
                let m = snapshot.messages[i]
                guard [MailFolder.spam, .noise].contains(m.folder), m.date > recent,
                      !snapshot.senderLists.isBlocked(m.from), snapshot.senderLists.rule(for: m.from.address) == nil,
                      Categorizer.isLoginCode(subject: m.subject, snippet: m.snippet) else { continue }
                snapshot.messages[i].folder = .inbox
                snapshot.messages[i].category = .alert
                snapshot.messages[i].spamReasons = []
            }
            snapshot.codesRescued = true
            try? store.save(snapshot)
        }
        // Account confirmations, sign-in links and password resets sorted out of the Inbox before they were
        // recognised ("Confirm your account" from a no-reply address): back to the Inbox, once.
        if snapshot.accountMailRescued != true {
            InboxGuard.rescueAccountMail(&snapshot.messages, lists: snapshot.senderLists)
            snapshot.accountMailRescued = true
            try? store.save(snapshot)
        }
        refreshShipments()
        MailboxModel.current = self
        // Saves run in the background; when the app is put away or quits, the latest is written at once.
        #if os(iOS)
        let leaving = UIApplication.didEnterBackgroundNotification
        #else
        let leaving = NSApplication.willTerminateNotification
        #endif
        leaveObserver = NotificationCenter.default.addObserver(forName: leaving, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
        #if os(macOS)
        // macOS slows down ("App Nap") apps that sit in the background, which held new-mail checks and
        // notifications back by minutes. Mailbox is a mail app: keep it awake (the Mac can still sleep).
        appNapGuard = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep],
                                                            reason: "Watching for new mail")
        #endif
    }
    private var leaveObserver: NSObjectProtocol?
    private var appNapGuard: NSObjectProtocol?

    /// Writes the mailbox right now, on this thread (used when the app is put away or quits).
    func saveNow() {
        saveSequence += 1
        SnapshotWriter.gate.write(snapshot, sequence: saveSequence, to: store)
    }

    // MARK: Derived

    var accounts: [MailAccount] { snapshot.accounts }
    var hasAccounts: Bool { !snapshot.accounts.isEmpty }

    /// Which account the lists show: nil = all accounts. Remembered between launches.
    var accountFilter: String? = UserDefaults.standard.string(forKey: "mailboxAccountFilter") {
        didSet { UserDefaults.standard.set(accountFilter, forKey: "mailboxAccountFilter") }
    }
    /// The account being shown, or nil for All accounts (also nil if that account was removed).
    var shownAccount: MailAccount? {
        guard let id = accountFilter else { return nil }
        return snapshot.accounts.first { $0.id == id }
    }
    /// True when several accounts are mixed in one list (each email then gets a coloured dot).
    var showsAccountDots: Bool { snapshot.accounts.count > 1 && shownAccount == nil }
    private func inShownAccount(_ m: MailMessage) -> Bool {
        guard let a = shownAccount else { return true }
        return m.accountID == a.id
    }
    var summary: InboxSummary { InboxSummary.make(from: snapshot.messages) }
    /// Server summaries, quick replies and describe-it search (Settings › Smart sorting).
    var serverAssistOn: Bool { snapshot.smartSorting }

    var smartSorting: Bool {
        get { snapshot.smartSorting }
        set { snapshot.smartSorting = newValue; persist() }
    }
    var blockedSenders: [String] { snapshot.senderLists.blockedSenders.sorted() }
    var inboxSenders: [String] { snapshot.senderLists.allowedSenders.sorted() }
    var noiseSenders: [String] { snapshot.senderLists.noiseSenders.sorted() }
    var tidyServer: Bool {
        get { snapshot.tidyServer ?? true }
        set { snapshot.tidyServer = newValue; persist() }
    }

    /// First-time people waiting for a yes/no.
    var screener: [MailMessage] {
        var seen = Set<String>()
        return snapshot.messages
            .filter { $0.folder == .inbox && $0.isNewSender }
            .sorted { $0.date > $1.date }
            .filter { seen.insert($0.from.address.lowercased()).inserted }
    }

    struct SenderGroup: Identifiable {
        var id: String { address }
        let address: String
        let name: String
        let count: Int
        let unread: Int
        let latest: MailMessage
        let unsubscribe: UnsubscribeInfo?
        let category: MailCategory
    }

    /// Noise grouped by sender, busiest first, so cleanup is one tap per sender.
    func noiseGroups(category: MailCategory? = nil, search: String = "") -> [SenderGroup] {
        // Newsletters live inside Noise as their own tab; "All" shows them with the rest.
        let items: [MailMessage]
        if category == .newsletter {
            items = messages(in: .newsletters, search: search)
        } else {
            items = messages(in: .noise, category: category, search: search)
                + (category == nil ? messages(in: .newsletters, search: search) : [])
        }
        let grouped = Dictionary(grouping: items) { $0.from.address.lowercased() }
        return grouped.compactMap { address, list -> SenderGroup? in
            guard let latest = list.max(by: { $0.date < $1.date }) else { return nil }
            return SenderGroup(address: address, name: latest.from.displayName, count: list.count,
                               unread: list.filter { !$0.isRead }.count, latest: latest,
                               unsubscribe: list.compactMap(\.unsubscribe).first, category: latest.category)
        }
        .sorted { ($0.count, $0.latest.date) > ($1.count, $1.latest.date) }
    }
    var lastSync: Date? { snapshot.lastSync }

    func messages(in folder: MailFolder, category: MailCategory? = nil, search: String = "") -> [MailMessage] {
        var list = snapshot.messages.filter { $0.folder == folder && inShownAccount($0) }
        if let category { list = list.filter { $0.category == category } }
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.subject.lowercased().contains(q) || $0.from.displayName.lowercased().contains(q)
                    || $0.from.address.lowercased().contains(q) || $0.snippet.lowercased().contains(q)
            }
        }
        if folder == .later {
            return list.sorted { ($0.snoozedUntil ?? .distantFuture) < ($1.snoozedUntil ?? .distantFuture) }
        }
        return list.sorted { $0.date > $1.date }
    }

    func count(_ folder: MailFolder, category: MailCategory? = nil, unreadOnly: Bool = true) -> Int {
        snapshot.messages.filter {
            $0.folder == folder && inShownAccount($0) && (category == nil || $0.category == category) && (!unreadOnly || !$0.isRead)
        }.count
    }

    func message(id: String) -> MailMessage? { snapshot.messages.first { $0.id == id } }
    func account(for message: MailMessage) -> MailAccount? { snapshot.accounts.first { $0.id == message.accountID } }
    /// Unread Inbox emails for one account (nil = all), for the account switcher.
    func newCount(account id: String?) -> Int {
        snapshot.messages.filter { $0.folder == .inbox && !$0.isRead && (id == nil || $0.accountID == id) }.count
    }

    // MARK: Persistence

    private func persist() {
        // Saved in the background: with the whole Inbox kept, writing every email out on each tap or check
        // took long enough to freeze scrolling and taps. Writes stay in order and only the newest is written.
        let snap = snapshot
        let store = store
        saveSequence += 1
        let seq = saveSequence
        Task.detached(priority: .utility) { await SnapshotWriter.shared.save(snap, sequence: seq, to: store) }
        refreshShipments()
        noteSettingsChange()
    }

    // MARK: Rules & sender choices shared between iPhone and Mac (through the user's own email account)

    private static let settingsChangedKey = "settingsChangedAt"
    private static let settingsFingerprintKey = "settingsFingerprint"
    private var applyingRemoteSettings = false

    /// Accounts added on your other device that aren't on this one yet. Only the address travels;
    /// each device needs its own code, so these are offered with an Add button.
    private var heardAccounts: [MailAccount] = []
    var accountsElsewhere: [MailAccount] {
        let mine = Set(snapshot.accounts.map { $0.email.lowercased() })
        return heardAccounts.filter { !mine.contains($0.email.lowercased()) }
    }
    /// Opens Add account filled in for one of `accountsElsewhere`.
    var addAccountPrefill: MailAccount?
    private static let dismissedElsewhereKey = "accountsElsewhereDismissed"

    func dismissElsewhere(_ account: MailAccount) {
        var gone = Set(UserDefaults.standard.stringArray(forKey: Self.dismissedElsewhereKey) ?? [])
        gone.insert(account.email.lowercased())
        UserDefaults.standard.set(Array(gone), forKey: Self.dismissedElsewhereKey)
        heardAccounts.removeAll { $0.email.lowercased() == account.email.lowercased() }
    }

    /// What this device shares: its own accounts plus the ones it has heard of from the other device.
    private var syncedAccounts: [MailAccount] {
        var out = snapshot.accounts
        for a in accountsElsewhere where !out.contains(where: { $0.email.lowercased() == a.email.lowercased() }) {
            out.append(a)
        }
        return out
    }

    private func learnAccounts(from remote: SyncedSettings?) {
        let gone = Set(UserDefaults.standard.stringArray(forKey: Self.dismissedElsewhereKey) ?? [])
        var seen = Set<String>()
        heardAccounts = (remote?.accounts ?? []).filter { a in
            let e = a.email.lowercased()
            return !gone.contains(e) && seen.insert(e).inserted
        }
    }
    private var settingsPushTask: Task<Void, Never>?

    /// What's shared, without the parts that change on their own (rule hit counts, people you've written to).
    private var settingsFingerprint: String {
        var lists = snapshot.senderLists
        lists.contacts = []
        let rules = (snapshot.rules ?? []).map { r -> MailRule in var r = r; r.hits = 0; return r }
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        let a = (try? enc.encode(rules)) ?? Data(), b = (try? enc.encode(lists)) ?? Data()
        // A new account counts as a change too, so the other device hears about it.
        let emails = snapshot.accounts.map { $0.email.lowercased() }.sorted().joined(separator: ",")
        return a.base64EncodedString() + "|" + b.base64EncodedString() + "|" + emails
    }

    /// Called on every save: a changed rule or sender choice is sent to the account a few seconds later.
    private func noteSettingsChange() {
        guard !applyingRemoteSettings else { return }
        let print = settingsFingerprint
        let d = UserDefaults.standard
        guard d.string(forKey: Self.settingsFingerprintKey) != print else { return }
        let firstLook = d.string(forKey: Self.settingsFingerprintKey) == nil
        d.set(print, forKey: Self.settingsFingerprintKey)
        // The very first look on a device isn't a change: whatever the other device saved should win.
        guard !firstLook else { return }
        d.set(Date(), forKey: Self.settingsChangedKey)
        settingsPushTask?.cancel()
        settingsPushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.syncSettings()
        }
    }

    /// Newest wins: the other device's saved settings if they're newer, else this device's go up.
    func syncSettings() async {
        guard let account = snapshot.accounts.first, let password = Keychain.read(account.id) else { return }
        let d = UserDefaults.standard
        let localChanged = d.object(forKey: Self.settingsChangedKey) as? Date
        let remote: SyncedSettings?
        do {
            remote = try await engine.pullSettings(account: account, password: password)
        } catch {
            // Couldn't reach the account: try again on the next check.
            return
        }
        learnAccounts(from: remote)
        let hasAny = !(snapshot.rules ?? []).isEmpty || snapshot.senderLists != SenderLists()
        // First time both devices meet: keep everything from both, then share the result.
        if let remote, localChanged == nil, hasAny {
            applyingRemoteSettings = true
            var rules = snapshot.rules ?? []
            for r in remote.rules where !rules.contains(where: { $0.id == r.id || ($0.from == r.from && $0.subject == r.subject && $0.place == r.place) }) {
                rules.append(r)
            }
            snapshot.rules = rules
            let r = remote.senderLists
            snapshot.senderLists.allowedSenders.formUnion(r.allowedSenders)
            snapshot.senderLists.blockedSenders.formUnion(r.blockedSenders)
            snapshot.senderLists.allowedDomains.formUnion(r.allowedDomains)
            snapshot.senderLists.blockedDomains.formUnion(r.blockedDomains)
            snapshot.senderLists.contacts.formUnion(r.contacts)
            snapshot.senderLists.noiseSenders.formUnion(r.noiseSenders)
            snapshot.senderLists.noiseDomains.formUnion(r.noiseDomains)
            persist()
            applyingRemoteSettings = false
            d.set(settingsFingerprint, forKey: Self.settingsFingerprintKey)
            let merged = SyncedSettings(updatedAt: Date(), rules: snapshot.rules ?? [], senderLists: snapshot.senderLists, accounts: syncedAccounts)
            if (try? await engine.pushSettings(merged, account: account, password: password)) != nil {
                d.set(merged.updatedAt, forKey: Self.settingsChangedKey)
            }
            return
        }
        if let remote, remote.updatedAt > (localChanged ?? .distantPast) {
            applyingRemoteSettings = true
            let hits = Dictionary((snapshot.rules ?? []).map { ($0.id, $0.hits) }, uniquingKeysWith: { a, _ in a })
            snapshot.rules = remote.rules.map { r in var r = r; r.hits = max(r.hits, hits[r.id] ?? 0); return r }
            let contacts = snapshot.senderLists.contacts
            snapshot.senderLists = remote.senderLists
            snapshot.senderLists.contacts.formUnion(contacts)
            persist()
            applyingRemoteSettings = false
            d.set(settingsFingerprint, forKey: Self.settingsFingerprintKey)
            d.set(remote.updatedAt, forKey: Self.settingsChangedKey)
            return
        }
        let changedAt = localChanged ?? (hasAny ? Date() : nil)
        guard let changedAt, changedAt > (remote?.updatedAt ?? .distantPast) else { return }
        let s = SyncedSettings(updatedAt: changedAt, rules: snapshot.rules ?? [], senderLists: snapshot.senderLists, accounts: syncedAccounts)
        if (try? await engine.pushSettings(s, account: account, password: password)) != nil {
            d.set(changedAt, forKey: Self.settingsChangedKey)
        }
    }

    // MARK: Packages (read from shipping emails on the device; no tracking service)

    private(set) var shipments: [Shipment] = []

    func refreshShipments() {
        // Read in the background too, so the list never waits on it; only the newest result is kept.
        let messages = snapshot.messages
        shipmentsTask?.cancel()
        shipmentsTask = Task.detached(priority: .utility) { [weak self] in
            let fresh = PackageTracker.shipments(in: messages)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                if fresh != self.shipments { self.shipments = fresh }
            }
        }
    }
    private var shipmentsTask: Task<Void, Never>?
    private var saveSequence = 0

    private static let deliveredKey = "notifiedDeliveredPackages"

    /// A delivered package gets a quiet notice: it waits in Notification Center, with no sound, banner or buzz.
    private func notifyDelivered(_ center: UNUserNotificationCenter) {
        guard PackagesSetting.isOn else { return }
        var done = UserDefaults.standard.stringArray(forKey: Self.deliveredKey) ?? []
        for s in shipments where s.stage == .delivered && !done.contains(s.id) {
            done.append(s.id)
            // Only fresh news: an old delivery found on first launch stays silent.
            guard Date().timeIntervalSince(s.updated) < 6 * 3600 else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Delivered: \(s.store)"
            content.body = s.statusLine()
            content.sound = nil
            content.interruptionLevel = .passive
            content.threadIdentifier = "packages"
            center.add(UNNotificationRequest(identifier: "package-\(s.latestMessageID)", content: content, trigger: nil))
        }
        UserDefaults.standard.set(Array(done.suffix(200)), forKey: Self.deliveredKey)
    }

    private func update(_ id: String, _ change: (inout MailMessage) -> Void) {
        guard let i = snapshot.messages.firstIndex(where: { $0.id == id }) else { return }
        change(&snapshot.messages[i])
    }

    // MARK: Accounts

    func addAccount(email: String, password: String, provider: MailProvider, displayName: String,
                    imap: ServerSettings? = nil, smtp: ServerSettings? = nil) async throws {
        let trimmedEmail = email.trimmingCharacters(in: .whitespaces).lowercased()
        let cleanPassword = provider == .gmail ? password.replacingOccurrences(of: " ", with: "") : password
        let account = MailAccount(provider: provider, email: trimmedEmail,
                                  displayName: displayName.isEmpty ? trimmedEmail : displayName,
                                  imap: imap, smtp: smtp, colorIndex: snapshot.accounts.count)
        let roles = try await engine.verify(account, password: cleanPassword)
        Keychain.save(cleanPassword, for: account.id)
        snapshot.accounts.append(account)
        snapshot.roles[account.id] = roles
        persist()
        await refresh()
    }

    func removeAccount(_ account: MailAccount) {
        // Let go of its live connection now, not when the server next speaks.
        watchers[account.id]?.task.cancel()
        watchers[account.id] = nil
        cannotWatch.remove(account.id)
        Keychain.delete(account.id)
        snapshot.accounts.removeAll { $0.id == account.id }
        snapshot.messages.removeAll { $0.accountID == account.id }
        snapshot.roles[account.id] = nil
        persist()
    }

    // MARK: Sync

    func startAutoRefresh(every seconds: TimeInterval = 60) {
        autoRefresh?.cancel()
        autoRefresh = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }

    // MARK: Live new mail (IMAP IDLE)

    /// One open connection per account waiting on the Inbox: the server says the moment mail lands and a
    /// check starts straight away, instead of waiting up to a minute for the next timer check.
    private var watchers: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    private var watching = false
    /// Accounts whose server can't hold a connection open for new mail: the timer check covers them.
    private var cannotWatch: Set<String> = []
    /// New mail was reported while a check was already running: check again as soon as it's done.
    private var refreshQueued = false

    /// While the app is open (iPhone) or running (Mac).
    func startWatching() {
        watching = true
        launchWatchers()
    }

    /// iPhone: iOS suspends the app in the background, so the connections are let go.
    func stopWatching() {
        watching = false
        watchers.values.forEach { $0.task.cancel() }
        watchers = [:]
    }

    private func launchWatchers() {
        guard watching else { return }
        for account in snapshot.accounts where watchers[account.id] == nil && !cannotWatch.contains(account.id) {
            let id = account.id
            let token = UUID()
            let task = Task { [weak self] in
                var failures = 0
                while !Task.isCancelled {
                    guard let self, let account = self.snapshot.accounts.first(where: { $0.id == id }),
                          let password = Keychain.read(id) else { break }
                    do {
                        // Servers drop a quiet connection after about ten minutes: start a fresh wait before then.
                        guard let arrived = try await self.engine.waitForNewMail(account, password: password,
                                                                                 maxWait: 9 * 60) else {
                            self.cannotWatch.insert(id)
                            break // The server can't do this; the regular check every minute carries on.
                        }
                        failures = 0
                        if arrived && !Task.isCancelled { self.refreshSoon() }
                    } catch {
                        // No signal or a server hiccup: wait a little longer each time, up to five minutes.
                        failures += 1
                        try? await Task.sleep(nanoseconds: UInt64(min(300, 10 * failures)) * 1_000_000_000)
                    }
                }
                self?.watcherEnded(id, token: token)
            }
            watchers[id] = (token, task)
        }
    }

    /// Forgets a watcher that stopped by itself (account removed, signed out), so a later check can start it again.
    private func watcherEnded(_ id: String, token: UUID) {
        if watchers[id]?.token == token { watchers[id] = nil }
    }

    /// Checks now, or right after the check that's running.
    func refreshSoon() {
        if isSyncing { refreshQueued = true } else { Task { await refresh() } }
    }

    func refresh() async {
        await sendDueScheduled()
        guard !isSyncing else { return }
        wakeSnoozed()
        guard hasAccounts else { return }
        launchWatchers()
        isSyncing = true
        var problems: [SyncProblem] = []
        var unreachable = false
        var reached = false
        for account in snapshot.accounts {
            guard let password = Keychain.read(account.id) else {
                problems.append(SyncProblem(title: "Sign in again to keep getting mail", detail: account.email, fixInSettings: true))
                continue
            }
            var roles = snapshot.roles[account.id] ?? MailboxRoles()
            if roles.drafts == nil, let fresh = try? await engine.verify(account, password: password) {
                // Accounts added before drafts were synced: look up the Drafts folder once.
                roles.drafts = fresh.drafts
                if roles.noise == nil { roles.noise = fresh.noise }
                snapshot.roles[account.id] = roles
            }
            for folder in [MailFolder.inbox, .noise, .spam, .sent] {
                guard let box = roles.serverName(for: folder) else { continue }
                let filter = SpamFilter(model: snapshot.spamModel, lists: snapshot.senderLists)
                var known: [UInt32: MailMessage] = [:]
                // An email held without a server number (uid 0) isn't known by number: several would collapse
                // into one entry. It takes its new number when it is downloaded again (see merge).
                for m in snapshot.messages where m.accountID == account.id && m.serverMailbox == box && m.uid != 0 { known[m.uid] = m }
                // Hidden second copies (an email Gmail has in both Inbox and Noise) count as known, so they
                // aren't downloaded again on every check.
                for m in shadowCopies.values where m.accountID == account.id && m.serverMailbox == box && m.uid != 0 && known[m.uid] == nil {
                    known[m.uid] = m
                }
                let validityKey = "\(account.id)|\(box)"
                do {
                    let result = try await engine.sync(account, password: password, roles: roles, folder: folder,
                                                       known: known, filter: filter, limit: folder == .sent ? 60 : 150,
                                                       knownValidity: snapshot.uidValidity?[validityKey],
                                                       // The Inbox shows everything still in it, however old.
                                                       wholeFolder: folder == .inbox,
                                                       depth: max(300, 1500 / max(1, snapshot.accounts.count)))
                    merge(result, folder: folder, account: account)
                    if result.uidValidity != 0 {
                        var validity = snapshot.uidValidity ?? [:]
                        validity[validityKey] = result.uidValidity
                        snapshot.uidValidity = validity
                    }
                    reached = true
                } catch {
                    if case MailError.authenticationFailed = error {
                        problems.append(SyncProblem(title: "Sign in again to keep getting mail", detail: account.email, fixInSettings: true))
                    } else {
                        // A dropped signal, a slow network or a hiccup on the server: say nothing and retry soon.
                        // Carry on with the other folders, so one bad folder never hides mail in the rest.
                        unreachable = true
                        continue
                    }
                    break
                }
            }
            // Gmail can hold one email in both Inbox and Noise (moved back to the Inbox in the Gmail app).
            // The Inbox wins, and this runs before Noise is filed on the server so it isn't undone.
            preferServerInbox(account: account, roles: snapshot.roles[account.id] ?? roles)
            // Replies to emails you sent stay in the Inbox, before anything is filed away on the server.
            let sentIDs = Set(snapshot.messages.lazy.filter { $0.accountID == account.id && $0.folder == .sent && !$0.messageID.isEmpty }.map(\.messageID))
            InboxGuard.rescueReplies(&snapshot.messages, arrived: arrivedThisSync, sentMessageIDs: sentIDs,
                                     inboxes: [roles.inbox], lists: snapshot.senderLists)
            await fileFiltered(account: account, password: password, roles: roles)
        }
        // Rules and sender choices made on the other device arrive before new mail is sorted.
        await syncSettings()
        if !arrivedThisSync.isEmpty {
            applyRules(to: arrivedThisSync)
            quietUnopenedSenders(arrivedThisSync)
            applySaleSeasons(arrivedThisSync)
            arrivedThisSync = []
        }
        let previousSync = snapshot.lastSync
        if unreachable && !reached {
            failedChecks += 1
            isOffline = failedChecks >= 3
            scheduleRetry()
        } else {
            failedChecks = 0
            isOffline = false
            retryTask?.cancel()
            snapshot.lastSync = Date()
        }
        // A one-off notice (a scheduled email that may have gone or was refused, a move put back) stays until
        // it's dismissed: a check finishing right after it must not wipe it before it's seen.
        if let problem = problems.first {
            syncProblem = problem
        } else if syncProblem?.fixInSettings != false {
            syncProblem = nil
        }
        persist()
        // Mail is in: let the next check start even while summaries are still being written.
        isSyncing = false
        if refreshQueued {
            refreshQueued = false
            Task { await refresh() }
        }
        await smartSort()
        // Notify before the summaries written on the device: those take a few seconds per email and held
        // every notification back until all were done.
        notifyNewMail(previousSync: previousSync)
        await onDeviceSummaries()
        // Fetch the newest emails' text in the background so they open instantly.
        Task { await prefetchBodies() }
    }

    /// Tries again a few seconds after a check that couldn't reach the server, backing off.
    private func scheduleRetry() {
        retryTask?.cancel()
        let delays: [Double] = [5, 15, 45]
        guard failedChecks <= delays.count else { return } // the regular timer keeps trying
        let wait = delays[failedChecks - 1]
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    /// Loads the text of the top inbox emails (unread first) ahead of time, a few at a time.
    func prefetchBodies(limit: Int = 15) async {
        let inbox = messages(in: .inbox)
        let order = inbox.filter { !$0.isRead } + inbox.filter { $0.isRead }
        for m in order.prefix(limit) where bodies[m.id] == nil {
            if Task.isCancelled { return }
            _ = await body(for: m)
        }
    }

    /// Loads the next email's text while you read this one.
    func prefetch(ids: [String]) {
        Task {
            for id in ids {
                if let m = message(id: id), bodies[m.id] == nil { _ = await body(for: m) }
            }
        }
    }

    private func merge(_ result: SyncResult, folder: MailFolder, account: MailAccount) {
        // The server renumbered the folder: emails waiting in Later give up their old numbers, so they can't
        // hide the different email that has that number now (they take their own new one when it comes down).
        InboxGuard.releaseNumbers(&snapshot.messages, renumbered: result.renumberedIDs)
        snapshot.messages.removeAll { result.removedIDs.contains($0.id) && $0.folder != .later }
        for id in result.removedIDs { shadowCopies[id] = nil }
        // Only look for a copy without a server number when there is one (rare): saves a scan per new email.
        let hasUnnumbered = snapshot.messages.contains { $0.uid == 0 && $0.accountID == account.id }
        var index: [String: Int] = [:]
        for (i, m) in snapshot.messages.enumerated() { index[m.id] = i }
        for incoming in result.messages {
            if shadowCopies[incoming.id] != nil {
                // A hidden second copy: just keep it current.
                shadowCopies[incoming.id] = incoming
                continue
            }
            if let i = index[incoming.id] {
                var existing = snapshot.messages[i]
                existing.isRead = SnoozeEngine.syncedIsRead(id: existing.id, local: existing.isRead,
                                                            server: incoming.isRead, wokenUnread: &wokenUnread)
                if existing.isFlagged && !incoming.isFlagged { existing.unstarred(isKnownContact: isContact(existing)) }
                existing.isFlagged = incoming.isFlagged
                // Only when something changed: rewriting unchanged emails redrew the whole list on every check.
                if existing != snapshot.messages[i] { snapshot.messages[i] = existing }
            } else if hasUnnumbered, let i = InboxGuard.adoptNumber(from: incoming, into: &snapshot.messages) {
                // Our copy had lost its server number (moved without one being reported, or renumbered):
                // it takes this one and stays where it was, rather than showing twice.
                index[snapshot.messages[i].id] = i
            } else {
                snapshot.messages.append(incoming)
                index[incoming.id] = snapshot.messages.count - 1
                // Only recent mail gets the automatic sorting (rules, habits, sale seasons): older mail you
                // kept in your Inbox, downloaded now that the Inbox shows everything, stays as you left it.
                if folder == .inbox || folder == .noise, incoming.date > Date().addingTimeInterval(-30 * 86_400) {
                    arrivedThisSync.insert(incoming.id)
                }
            }
            if folder == .sent {
                for r in incoming.to + incoming.cc { snapshot.senderLists.contacts.insert(r.address.lowercased()) }
            }
        }
        // Keep the cache a sensible size. Later is always kept and Inbox mail goes before Spam, Noise and
        // the rest, so a busy Spam folder can't push recent Inbox mail out of the app.
        if snapshot.messages.count > 2000 {
            snapshot.messages = InboxGuard.trim(snapshot.messages, limit: 2000)
        }
    }

    /// Second copies of emails Gmail has in both Inbox and Noise, hidden from every list. Kept in memory only.
    private var shadowCopies: [String: MailMessage] = [:]

    /// When an email is in the server's Inbox and its Noise folder at once, show the Inbox copy in the Inbox
    /// and hide the Noise copy.
    private func preferServerInbox(account: MailAccount, roles: MailboxRoles) {
        let hide = InboxGuard.preferInbox(&snapshot.messages, accountID: account.id, roles: roles, lists: snapshot.senderLists)
        guard !hide.isEmpty else { return }
        for m in snapshot.messages where hide.contains(m.id) { shadowCopies[m.id] = m }
        snapshot.messages.removeAll { hide.contains($0.id) }
        arrivedThisSync.subtract(hide)
    }

    /// Noise and spam our filter caught while still in the server inbox get filed into folders on the server,
    /// so the inbox stays clean on your other devices too (when "Tidy my server inbox" is on).
    private func fileFiltered(account: MailAccount, password: String, roles: MailboxRoles) async {
        guard tidyServer else { return }
        // An email you just moved to Spam or Noise (and the sender's others) is still within its few seconds
        // of Undo: leave it to that action. Filed now, it would get a new id and Undo would leave it in Spam.
        var waiting = Set(pendingSiblings.map(\.id))
        if pendingRevert != nil, let t = toast { waiting.insert(t.messageID) }
        let mine = snapshot.messages.filter { $0.accountID == account.id && $0.serverMailbox == roles.inbox && !waiting.contains($0.id) }
        let spam = mine.filter { $0.folder == .spam }
        let noise = mine.filter { $0.folder == .noise }
        if !spam.isEmpty, roles.spam != nil,
           let moved = try? await engine.moveMany(spam, to: .spam, account: account, password: password, roles: roles) {
            for (id, loc) in moved { relocate(id, mailbox: loc.mailbox, uid: loc.uid) }
        }
        if !noise.isEmpty, let r = try? await noiseRoles(account, password: password),
           let moved = try? await engine.moveMany(noise, to: .noise, account: account, password: password, roles: r) {
            for (id, loc) in moved { relocate(id, mailbox: loc.mailbox, uid: loc.uid) }
        }
    }

    /// Roles with a server Noise folder, creating it the first time it's needed.
    private func noiseRoles(_ account: MailAccount, password: String) async throws -> MailboxRoles {
        let roles = snapshot.roles[account.id] ?? MailboxRoles()
        if roles.noise != nil { return roles }
        let updated = try await engine.ensureNoiseFolder(account, password: password, roles: roles)
        snapshot.roles[account.id] = updated
        persist()
        return updated
    }

    /// After a server move, point our cached copy at its new home (or drop it if the new UID is unknown).
    private func relocate(_ id: String, mailbox: String, uid: UInt32?) {
        guard let i = snapshot.messages.firstIndex(where: { $0.id == id }) else { return }
        guard let uid else {
            // "Not spam" or "Move to Inbox" on a server that doesn't report the new number used to make the
            // email vanish until the next check: it now stays, and takes its number when that check finds it.
            if !InboxGuard.keepsWithoutNumber(snapshot.messages[i]) {
                snapshot.messages.remove(at: i)
            } else {
                // Keep showing it, but forget the old folder's number: left in place it could match a
                // different email in the new folder, and that email would then never be downloaded.
                snapshot.messages[i].serverMailbox = mailbox
                snapshot.messages[i].uid = 0
            }
            return
        }
        var m = snapshot.messages[i]
        m.serverMailbox = mailbox
        m.uid = uid
        m.id = "\(m.accountID)|\(mailbox)|\(uid)"
        if snapshot.messages.contains(where: { $0.id == m.id }) {
            snapshot.messages.remove(at: i)
        } else {
            snapshot.messages[i] = m
        }
    }

    private func smartSort() async {
        guard serverAssistOn else { return }
        let fresh = snapshot.messages.filter { $0.gist == nil }.sorted { $0.date > $1.date }
        let inbox = fresh.filter { $0.folder == .inbox }
        let noise = fresh.filter { $0.folder == .noise && !$0.isBulk }
        let candidates = Array((inbox + noise).prefix(25))
        guard !candidates.isEmpty, let results = await assist.triage(candidates) else { return }
        withAnimation(.easeInOut) {
            AssistClient.apply(results, to: &snapshot.messages, lists: snapshot.senderLists, rules: rules)
        }
        persist()
    }

    /// Summaries written on the device by Apple's own model (newer iPhones and Macs), when Server
    /// summaries are off.
    private func onDeviceSummaries() async {
        guard !serverAssistOn, OnDeviceWriter.isOn, OnDeviceWriter.isAvailable else { return }
        let allowance = 10
        let candidates = snapshot.messages
            .filter { $0.gist == nil && $0.folder == .inbox && !$0.isBulk && $0.category.belongsInInbox }
            .sorted { $0.date > $1.date }
            .prefix(allowance)
        for m in candidates {
            if Task.isCancelled { return }
            let text = bodies[m.id]?.plainText ?? m.searchText ?? m.snippet
            guard let gist = await OnDeviceWriter.summary(subject: m.subject, from: m.from.displayName, text: text) else { continue }
            update(m.id) { $0.gist = gist }
        }
        persist()
    }

    private func wakeSnoozed() {
        let woken = SnoozeEngine.wake(&snapshot.messages)
        guard !woken.isEmpty else { return }
        // Unread on the server too, or the next check's flags would mark it read again. Until the server
        // says so, a sync keeps it unread here (see merge).
        for m in woken {
            wokenUnread.insert(m.id)
            if m.uid != 0 { serverFlag("\\Seen", on: false, message: m) }
        }
        persist()
    }
    /// Emails just woken from Later: kept unread through syncs until the server reports them unread too.
    private var wokenUnread: Set<String> = []

    // MARK: Actions (with undo)

    func perform(_ kind: PendingAction.Kind, on message: MailMessage) {
        commitPending()
        let before = message
        // Spam on one email clears that sender out of Inbox and Noise too (unless turned off in Settings).
        let senderKey = message.from.address.lowercased()
        var isSpam = false
        if case .spam = kind { isSpam = true }
        let siblings: [MailMessage] = (isSpam && SpamWholeSender.isOn && !senderKey.isEmpty)
            ? snapshot.messages.filter { $0.id != message.id && $0.from.address.lowercased() == senderKey && [MailFolder.inbox, .newsletters, .noise].contains($0.folder) }
            : []
        let label: String
        switch kind {
        case .archive: label = "Archived"
        case .trash: label = "Moved to Trash"
        case .spam:
            label = siblings.isEmpty ? "Marked as spam"
                : "Marked \(siblings.count + 1) emails from \(message.from.displayName) as spam"
        case .notSpam, .toInbox: label = "Moved to Inbox"
        case .toNoise: label = "Moved to Noise"
        case .snooze(let date): label = "Back " + Formatters.wake(date)
        case .unsnooze: label = "Back in Inbox"
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            update(message.id) { m in
                switch kind {
                case .archive: m.folder = .archive; m.isRead = true
                case .trash: m.folder = .trash
                case .spam: m.folder = .spam; m.category = .spam
                case .notSpam: m.folder = .inbox; m.category = m.category == .spam ? .everyday : m.category; m.spamReasons = []
                case .toInbox: m.folder = .inbox
                case .toNoise: m.folder = .noise; m.newSender = nil
                case .snooze(let date): m.folder = .later; m.snoozedUntil = date
                case .unsnooze: m.folder = .inbox; m.snoozedUntil = nil
                }
            }
            for s in siblings {
                update(s.id) { m in m.folder = .spam; m.category = .spam; m.newSender = nil }
            }
        }
        let action = PendingAction(kind: kind, messageID: message.id, label: label)
        toast = action
        pendingSiblings = siblings
        pendingOriginal = before
        pendingRevert = { [weak self] in
            withAnimation {
                self?.update(before.id) { $0 = before }
                for s in siblings { self?.update(s.id) { $0 = s } }
            }
        }
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.finish(action, original: before, siblings: siblings)
        }
        if case .snooze(let date) = kind { scheduleReminder(for: message, at: date) }
        if case .unsnooze = kind { cancelReminder(for: message) }
    }

    func undo() {
        pendingTask?.cancel()
        pendingTask = nil
        pendingRevert?()
        pendingRevert = nil
        pendingSiblings = []
        if let t = toast, case .snooze = t.kind, let m = message(id: t.messageID) { cancelReminder(for: m) }
        withAnimation { toast = nil }
    }

    /// Runs the waiting action right away (e.g. when a new action starts).
    /// One-tap actions from a notification: done at once, with no undo wait.
    func performFromNotification(_ action: String, messageID: String) {
        guard let m = message(id: messageID) else { return }
        switch action {
        case "block": setRule(.block, for: m.from.address)
        case "noise":
            setRule(.noise, for: m.from.address)
        case "archive":
            perform(.archive, on: m)
            commitPending()
        default: break
        }
    }

    private func commitPending() {
        guard let t = toast, let task = pendingTask else { return }
        task.cancel()
        pendingTask = nil
        pendingRevert = nil
        toast = nil
        let siblings = pendingSiblings
        pendingSiblings = []
        let before = pendingOriginal
        pendingOriginal = nil
        if let original = before ?? message(id: t.messageID) {
            Task { await self.finish(t, original: original, siblings: siblings) }
        }
    }

    private func finish(_ action: PendingAction, original: MailMessage, siblings: [MailMessage] = []) async {
        if toast?.id == action.id { withAnimation { toast = nil } }
        pendingRevert = nil
        pendingSiblings = []
        // Whole-sender spam: block them so new mail goes to Spam, and move the rest on the server.
        if case .spam = action.kind, SpamWholeSender.isOn {
            let key = original.from.address.lowercased()
            if !key.isEmpty { snapshot.senderLists.set(.block, for: key) }
            if !siblings.isEmpty { Task { await self.serverMove(siblings, to: .spam) } }
        }
        guard let account = account(for: original), let password = Keychain.read(account.id) else { return }
        let roles = snapshot.roles[account.id] ?? MailboxRoles()
        var filter = SpamFilter(model: snapshot.spamModel, lists: snapshot.senderLists)
        do {
            switch action.kind {
            case .archive:
                if let moved = try await engine.move(original, to: .archive, account: account, password: password, roles: roles) {
                    relocate(original.id, mailbox: moved.mailbox, uid: moved.uid)
                }
            case .trash:
                if let moved = try await engine.move(original, to: .trash, account: account, password: password, roles: roles) {
                    relocate(original.id, mailbox: moved.mailbox, uid: moved.uid)
                }
            case .spam:
                filter.learn(original, isSpam: true)
                snapshot.spamModel = filter.model
                snapshot.senderLists = filter.lists
                if let moved = try await engine.move(original, to: .spam, account: account, password: password, roles: roles) {
                    relocate(original.id, mailbox: moved.mailbox, uid: moved.uid)
                }
            case .notSpam:
                filter.learn(original, isSpam: false)
                snapshot.spamModel = filter.model
                snapshot.senderLists = filter.lists
                if original.serverMailbox != roles.inbox,
                   let moved = try await engine.move(original, to: .inbox, account: account, password: password, roles: roles) {
                    relocate(original.id, mailbox: moved.mailbox, uid: moved.uid)
                }
            case .toInbox:
                if original.serverMailbox != roles.inbox,
                   let moved = try await engine.move(original, to: .inbox, account: account, password: password, roles: roles) {
                    relocate(original.id, mailbox: moved.mailbox, uid: moved.uid)
                }
            case .toNoise:
                if let moved = try await engine.move(original, to: .noise, account: account, password: password,
                                                     roles: try await noiseRoles(account, password: password)) {
                    relocate(original.id, mailbox: moved.mailbox, uid: moved.uid)
                }
            case .snooze, .unsnooze:
                break // Snoozing is kept on this device; the message stays in your server inbox.
            }
            persist()
        } catch {
            // Put it back where it was and explain gently.
            update(original.id) { $0 = original }
            if case MailError.authenticationFailed = error {
                syncProblem = SyncProblem(title: "Sign in again to keep getting mail", detail: account.email, fixInSettings: true)
            } else {
                syncProblem = SyncProblem(title: "Couldn’t reach your mail, so we put that back", detail: "Try again in a moment.", fixInSettings: false)
            }
            persist()
        }
    }

    func markRead(_ message: MailMessage, _ read: Bool = true) {
        guard message.isRead != read else { return }
        wokenUnread.remove(message.id)
        update(message.id) { $0.isRead = read }
        persist()
        serverFlag("\\Seen", on: read, message: message)
    }

    private func isContact(_ m: MailMessage) -> Bool {
        snapshot.senderLists.contacts.contains(m.from.address.lowercased())
    }

    func toggleFlag(_ message: MailMessage) {
        let on = !message.isFlagged
        update(message.id) { m in
            m.isFlagged = on
            if on { m.starred() } else { m.unstarred(isKnownContact: isContact(m)) }
        }
        persist()
        serverFlag("\\Flagged", on: on, message: message)
    }

    private func serverFlag(_ flag: String, on: Bool, message: MailMessage) {
        guard let account = account(for: message), let password = Keychain.read(account.id) else { return }
        let engine = self.engine
        Task.detached {
            try? await engine.setFlag(flag, on: on, message: message, account: account, password: password)
        }
    }

    func unblock(_ sender: String) {
        snapshot.senderLists.blockedSenders.remove(sender)
        persist()
    }

    // MARK: Email rules (BlackBerry-style: when… then…)

    private var arrivedThisSync: Set<String> = []
    /// Ids a rule said never / always to notify about (kept for this run of the app).
    private var ruleMuted: Set<String> = []
    private var ruleForced: Set<String> = []

    var rules: [MailRule] { snapshot.rules ?? [] }

    func saveRule(_ rule: MailRule) {
        var list = rules
        if let i = list.firstIndex(where: { $0.id == rule.id }) { list[i] = rule } else { list.append(rule) }
        snapshot.rules = list
        persist()
    }

    func deleteRule(_ id: UUID) {
        snapshot.rules = rules.filter { $0.id != id }
        persist()
    }

    func moveRules(from source: IndexSet, to destination: Int) {
        var list = rules
        list.move(fromOffsets: source, toOffset: destination)
        snapshot.rules = list
        persist()
    }

    func toggleRule(_ id: UUID) {
        guard var r = rules.first(where: { $0.id == id }) else { return }
        r.enabled.toggle()
        saveRule(r)
    }

    /// Subjects of a sender's emails on this device, newest first (for "Keep only issues like this").
    func subjects(from address: String) -> [String] {
        let key = address.lowercased()
        return snapshot.messages.filter { $0.from.address.lowercased() == key }
            .sorted { $0.date > $1.date }.prefix(30).map(\.subject)
    }

    /// How many emails already on this device a rule would catch.
    func matchCount(_ rule: MailRule) -> Int {
        snapshot.messages.filter { [.inbox, .newsletters, .noise].contains($0.folder) && rule.matches($0) }.count
    }

    /// Runs one rule over the emails already here (after saving it). Returns how many it caught.
    @discardableResult
    func applyRuleToExisting(_ rule: MailRule) -> Int {
        let ids = Set(snapshot.messages.filter { [.inbox, .newsletters, .noise].contains($0.folder) && rule.matches($0) }.map(\.id))
        guard !ids.isEmpty else { return 0 }
        applyRules(to: ids, only: [rule])
        return ids.count
    }

    /// Learns from what you do (Settings › Smart sorting › Learn from what I do, on by default):
    /// new mail from a sender you've never opened over weeks goes to Noise. Your own sender choices,
    /// people you've written to, starred mail and account alerts are never moved.
    private func quietUnopenedSenders(_ ids: Set<String>) {
        guard LearnHabits.isOn else { return }
        let quiet = SenderHabits.neverOpened(snapshot.messages, contacts: snapshot.senderLists.contacts)
        guard !quiet.isEmpty else { return }
        for i in snapshot.messages.indices where ids.contains(snapshot.messages[i].id) {
            let m = snapshot.messages[i]
            let key = m.from.address.lowercased()
            guard m.folder == .inbox, quiet.contains(key), snapshot.senderLists.rule(for: key) == nil,
                  !m.isFlagged, m.category != .alert, m.category != .important else { continue }
            // Your own rules always win over learning.
            if let o = RuleEngine.evaluate(rules.filter(\.enabled), for: m), o.place != .keep || o.important { continue }
            snapshot.messages[i].folder = .noise
            snapshot.messages[i].newSender = nil
            if snapshot.messages[i].category.belongsInInbox { snapshot.messages[i].category = .promotion }
        }
    }

    /// Sale seasons: during a season that's on, new sale emails that reached the Inbox go to Noise (or wait in
    /// Later until the day after it ends). People, receipts, shipping, codes, alerts and your rules stay put.
    private func applySaleSeasons(_ ids: Set<String>) {
        var moved: [MailMessage] = []
        for i in snapshot.messages.indices where ids.contains(snapshot.messages[i].id) {
            let m = snapshot.messages[i]
            guard m.folder == .inbox, let season = SaleSeasonsSetting.active(at: m.date), m.looksLikeSale else { continue }
            let key = m.from.address.lowercased()
            guard !snapshot.senderLists.contacts.contains(key), !m.isFlagged,
                  m.category != .alert, m.category != .important, m.category != .receipt,
                  !Categorizer.isLoginCode(subject: m.subject, snippet: m.snippet),
                  m.actionLabel == nil,
                  PackageTracker.stage(in: m.subject + " " + m.snippet, subject: m.subject) == nil else { continue }
            if RuleEngine.evaluate(rules.filter(\.enabled), for: m) != nil { continue }
            if SaleSeasonsSetting.toLater, let end = season.next(after: m.date)?.end {
                snapshot.messages[i].folder = .later
                snapshot.messages[i].snoozedUntil = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: end) ?? end
            } else {
                snapshot.messages[i].folder = .noise
                if snapshot.messages[i].category.belongsInInbox { snapshot.messages[i].category = .promotion }
                moved.append(snapshot.messages[i])
            }
        }
        persist()
        if !moved.isEmpty { Task { await serverMove(moved, to: .noise) } }
    }

    private func applyRules(to ids: Set<String>, only: [MailRule]? = nil) {
        let list = only ?? rules
        guard list.contains(where: \.enabled) else { return }
        var hits: [UUID: Int] = [:]
        var moves: [MailFolder: [MailMessage]] = [:]
        var reads: [MailMessage] = []
        for i in snapshot.messages.indices where ids.contains(snapshot.messages[i].id) {
            let m = snapshot.messages[i]
            guard let out = RuleEngine.evaluate(list, for: m) else { continue }
            for id in out.matched { hits[id, default: 0] += 1 }
            if out.important { snapshot.messages[i].category = .important }
            if out.markRead && !m.isRead { snapshot.messages[i].isRead = true; reads.append(m) }
            switch out.notify {
            case .never: ruleMuted.insert(m.id)
            case .always: ruleForced.insert(m.id)
            case .usual: break
            }
            let target: MailFolder?
            switch out.place {
            case .keep: target = nil
            case .inbox: target = .inbox
            case .newsletters: target = .newsletters
            case .noise: target = .noise
            case .archive: target = .archive
            case .trash: target = .trash
            }
            if let target, target != m.folder {
                snapshot.messages[i].folder = target
                if target == .inbox && !snapshot.messages[i].category.belongsInInbox { snapshot.messages[i].category = .everyday }
                if target == .newsletters { snapshot.messages[i].category = .newsletter }
                moves[target, default: []].append(snapshot.messages[i])
            }
        }
        if !hits.isEmpty {
            var all = rules
            for j in all.indices { all[j].hits += hits[all[j].id] ?? 0 }
            snapshot.rules = all
        }
        persist()
        for m in reads { serverFlag("\\Seen", on: true, message: m) }
        for (folder, items) in moves { Task { await serverMove(items, to: folder) } }
    }

    // MARK: Everything before a day (BlackBerry's "Mark prior opened")

    enum BulkAction { case markRead, archive, trash }

    /// Emails in this folder from the given day or earlier.
    func onOrBefore(_ day: Date, in folder: MailFolder) -> [MailMessage] {
        let end = Calendar.current.startOfDay(for: day).addingTimeInterval(86_400)
        return snapshot.messages.filter { $0.folder == folder && $0.date < end }
    }

    func bulk(_ action: BulkAction, onOrBefore day: Date, in folder: MailFolder) {
        commitPending()
        let items = onOrBefore(day, in: folder)
        guard !items.isEmpty else { return }
        let ids = Set(items.map(\.id))
        withAnimation {
            for i in snapshot.messages.indices where ids.contains(snapshot.messages[i].id) {
                switch action {
                case .markRead: snapshot.messages[i].isRead = true
                case .archive: snapshot.messages[i].folder = .archive; snapshot.messages[i].isRead = true
                case .trash: snapshot.messages[i].folder = .trash
                }
            }
        }
        persist()
        switch action {
        case .markRead: for m in items where !m.isRead { serverFlag("\\Seen", on: true, message: m) }
        case .archive: Task { await serverMove(items, to: .archive) }
        case .trash: Task { await serverMove(items, to: .trash) }
        }
    }

    // MARK: Sender rules (always win over automatic sorting)

    /// "Always put in Inbox", "Send to Noise" or "Block" for everything from this sender — past and future.
    func setRule(_ rule: SenderLists.Rule, for address: String) {
        commitPending()
        let key = address.lowercased()
        snapshot.senderLists.set(rule, for: key)
        let target: MailFolder = rule == .inbox ? .inbox : rule == .noise ? .noise : .spam
        var toMove: [MailMessage] = []
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            for i in snapshot.messages.indices where snapshot.messages[i].from.address.lowercased() == key {
                snapshot.messages[i].newSender = nil
                let f = snapshot.messages[i].folder
                guard [MailFolder.inbox, .newsletters, .noise, .spam].contains(f), f != target else { continue }
                toMove.append(snapshot.messages[i])
                snapshot.messages[i].folder = target
                if target == .spam { snapshot.messages[i].category = .spam }
                else if snapshot.messages[i].category == .spam { snapshot.messages[i].category = target == .inbox ? .everyday : .promotion }
                if target == .inbox && !snapshot.messages[i].category.belongsInInbox { snapshot.messages[i].category = .everyday }
            }
        }
        persist()
        guard !toMove.isEmpty else { return }
        Task { await serverMove(toMove, to: target) }
    }

    private func serverMove(_ messages: [MailMessage], to folder: MailFolder) async {
        for (accountID, items) in Dictionary(grouping: messages, by: \.accountID) {
            guard let account = snapshot.accounts.first(where: { $0.id == accountID }),
                  let password = Keychain.read(account.id) else { continue }
            var roles = snapshot.roles[account.id] ?? MailboxRoles()
            if folder == .noise {
                guard tidyServer, let r = try? await noiseRoles(account, password: password) else { continue }
                roles = r
            }
            if let moved = try? await engine.moveMany(items, to: folder, account: account, password: password, roles: roles) {
                for (id, loc) in moved { relocate(id, mailbox: loc.mailbox, uid: loc.uid) }
                persist()
            }
        }
    }

    func clearRule(for address: String) {
        let a = address.lowercased()
        snapshot.senderLists.allowedSenders.remove(a)
        snapshot.senderLists.noiseSenders.remove(a)
        snapshot.senderLists.blockedSenders.remove(a)
        persist()
    }

    enum UnsubscribeResult { case done, openPage(URL), unavailable }

    /// Unsubscribes, then keeps anything else they send in Noise.
    func unsubscribe(from address: String) async -> UnsubscribeResult {
        let key = address.lowercased()
        guard let sample = snapshot.messages.first(where: { $0.from.address.lowercased() == key && $0.unsubscribe != nil }),
              let info = sample.unsubscribe,
              let account = account(for: sample), let password = Keychain.read(account.id) else { return .unavailable }
        let roles = snapshot.roles[account.id] ?? MailboxRoles()
        let outcome = await engine.unsubscribe(info, account: account, password: password, roles: roles)
        setRule(.noise, for: key)
        switch outcome {
        case .done:
            unsubscribed.insert(key)
            return .done
        case .openPage(let url): return .openPage(url)
        case .unavailable: return .unavailable
        }
    }

    /// Senders unsubscribed during this session (for the "Unsubscribed" label).
    var unsubscribed: Set<String> = []

    /// Archives everything in Noise in one go.
    func clearNoise() {
        commitPending()
        let items = snapshot.messages.filter { $0.folder == .noise || $0.folder == .newsletters }
        guard !items.isEmpty else { return }
        withAnimation {
            for i in snapshot.messages.indices where snapshot.messages[i].folder == .noise || snapshot.messages[i].folder == .newsletters {
                snapshot.messages[i].folder = .archive
                snapshot.messages[i].isRead = true
            }
        }
        persist()
        Task { await serverMove(items, to: .archive) }
    }

    // MARK: Drafts (saved on every change; reopened after a crash)

    let draftStore = DraftStore(directory: DraftStore.defaultDirectory())
    var drafts: [Draft] = []
    private var draftSyncTasks: [UUID: Task<Void, Never>] = [:]

    func loadDrafts() { drafts = draftStore.all() }

    /// The draft that was open when the app last closed unexpectedly.
    func draftToRecover() -> ComposeDraft? {
        draftStore.draftToRecover().map { ComposeDraft($0, recovered: true) }
    }

    /// Saves instantly to the device. Returns the stored draft (with its versions).
    @discardableResult
    func saveDraft(_ c: ComposeDraft) -> Draft? {
        var d = draftStore.load(c.id) ?? Draft(id: c.id)
        d.accountID = c.accountID ?? snapshot.accounts.first?.id
        d.to = c.to; d.cc = c.cc; d.bcc = c.bcc.isEmpty ? nil : c.bcc; d.subject = c.subject; d.body = c.fullBody
        d.inReplyTo = c.inReplyTo; d.references = c.references
        d.rich = c.rich
        d.attachments = c.attachments.isEmpty ? nil : c.attachments
        let saved = draftStore.save(d)
        syncDraftSoon(c.id)
        // Never claim "Saved" for a draft that didn't reach the device's storage.
        return draftStore.lastSaveFailed ? nil : saved
    }

    func openedDraft(_ id: UUID) { draftStore.markOpen(id) }

    /// Keeps a copy of a file with the draft (so it survives the app closing) and returns its description.
    func addAttachment(_ data: Data, filename: String, mimeType: String, to draftID: UUID) -> DraftAttachment? {
        draftStore.addAttachment(data, filename: filename, mimeType: mimeType, to: draftID)
    }

    func removeAttachment(_ a: DraftAttachment, from draftID: UUID) { draftStore.removeAttachment(a, draftID: draftID) }

    /// The draft's files, ready to send.
    func attachmentsToSend(_ c: ComposeDraft) -> [OutgoingAttachment] {
        c.attachments.compactMap { a in
            draftStore.attachmentData(a, draftID: c.id).map { OutgoingAttachment(filename: a.filename, mimeType: a.mimeType, data: $0) }
        }
    }

    func closedDraft(_ id: UUID) {
        draftStore.markClosed(id)
        if let d = draftStore.load(id), d.isBlank { draftStore.delete(id) }
        syncDraftSoon(id, immediately: true)
        loadDrafts()
    }

    // MARK: Send later (off by default)

    /// Saves the draft with a send time; it goes out from this device when that time comes.
    func scheduleSend(_ c: ComposeDraft, at date: Date) {
        saveDraft(c)
        guard var d = draftStore.load(c.id) else { return }
        d.sendAt = date
        draftStore.save(d)
        loadDrafts()
    }

    func cancelScheduledSend(_ id: UUID) {
        guard var d = draftStore.load(id) else { return }
        d.sendAt = nil
        draftStore.save(d)
        loadDrafts()
    }

    /// Sends any scheduled emails whose time has come. Runs on every check for mail.
    func sendDueScheduled() async {
        for listed in draftStore.dueToSend() where !scheduledInFlight.contains(listed.id) {
            // Sending the one before may have taken a while: in that time this one may have been unscheduled,
            // edited, or sent by an overlapping check. Use it as it is now, and only if it's still due.
            guard let d = draftStore.stillDue(listed.id) else { continue }
            // Only ever from the account it was written in; never quietly from a different one.
            guard let account = snapshot.accounts.first(where: { $0.id == d.accountID })
                    ?? (d.accountID == nil ? snapshot.accounts.first : nil) else { continue }
            let to = AddressParser.parseList(d.to)
            guard !to.isEmpty || !AddressParser.parseList(d.cc).isEmpty || !AddressParser.parseList(d.bcc ?? "").isEmpty else { continue }
            // A file it carries can't be read any more: never send it without the file. It waits in Drafts.
            guard let files = draftStore.outgoingAttachments(for: d) else {
                var kept = d
                kept.sendAt = nil
                _ = draftStore.save(kept)
                loadDrafts()
                syncProblem = SyncProblem(title: "A scheduled email wasn’t sent",
                                          detail: "A file attached to it couldn’t be opened. It’s in Drafts: attach the file again and send.",
                                          fixInSettings: false)
                continue
            }
            // Two checks can overlap: claim it so it's sent once.
            scheduledInFlight.insert(d.id)
            defer { scheduledInFlight.remove(d.id) }
            let outgoing = OutgoingMessage(
                from: EmailAddress(name: account.displayName == account.email ? "" : account.displayName, address: account.email),
                to: to, cc: AddressParser.parseList(d.cc), bcc: AddressParser.parseList(d.bcc ?? ""), subject: d.subject, body: d.body,
                inReplyTo: d.inReplyTo, references: d.references,
                html: d.html, attachments: files)
            do {
                try await send(outgoing, from: account)
                sentDraft(d.id)
            } catch MailError.maybeSent {
                // It may have gone out: don't send it again by itself. It waits in Drafts, unscheduled.
                var kept = d
                kept.sendAt = nil
                _ = draftStore.save(kept)
                loadDrafts()
                syncProblem = SyncProblem(title: "A scheduled email may have been sent",
                                          detail: "Your connection dropped as it went. It’s in Drafts; check Sent before sending it again.",
                                          fixInSettings: false)
            } catch let error as MailError where error.isPermanentRejection {
                // The server refused it for good (e.g. an address that doesn't exist): nothing went out, and
                // retrying every check would fail the same way unseen. It waits in Drafts, unscheduled.
                var kept = d
                kept.sendAt = nil
                _ = draftStore.save(kept)
                loadDrafts()
                syncProblem = SyncProblem(title: "A scheduled email wasn’t sent",
                                          detail: "The mail server refused it. It’s in Drafts to check and send again.",
                                          fixInSettings: false)
            } catch {
                // Stays scheduled; tried again on the next check.
            }
        }
    }

    /// Scheduled emails being sent right now, so overlapping checks never send one twice.
    private var scheduledInFlight: Set<UUID> = []

    // MARK: Undo send

    var queuedSend: QueuedSend?
    var reopenedDraft: ReopenedDraft?
    private var queued: (outgoing: OutgoingMessage, account: MailAccount, draft: ComposeDraft, saved: Bool)?
    private var queuedTimer: Task<Void, Never>?

    /// Sends with a few seconds to take it back (Settings › Writing › Undo send). The email waits on this
    /// device; Undo means it never left. `saved`: the draft is in Drafts and is removed once it's really sent.
    /// With Undo send off it goes straight out, and a failure is thrown as before.
    func sendWithUndo(_ outgoing: OutgoingMessage, from account: MailAccount, draft: ComposeDraft, saved: Bool) async throws {
        let seconds = UndoSend.seconds
        guard seconds > 0 else {
            try await send(outgoing, from: account)
            if saved { sentDraft(draft.id) }
            return
        }
        sendQueuedNow() // one at a time: an earlier email still waiting goes out now
        queued = (outgoing, account, draft, saved)
        let names = outgoing.to.map { $0.name.isEmpty ? $0.address : $0.name }
        let to = names.count > 1 ? "\(names[0]) and \(names.count - 1) more" : (names.first ?? "")
        let item = QueuedSend(to: to, subject: outgoing.subject, deadline: Date().addingTimeInterval(Double(seconds)), seconds: seconds)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { queuedSend = item }
        queuedTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.deliverQueued()
        }
    }

    /// Undo: the email is not sent and opens again exactly as it was.
    func undoSend() {
        guard let q = queued else { return }
        queuedTimer?.cancel()
        queued = nil
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { queuedSend = nil }
        reopenedDraft = ReopenedDraft(draft: q.draft, note: "Not sent. It’s back here to edit.")
    }

    /// Sends a waiting email straight away (another send, or the app going to the background).
    func sendQueuedNow() {
        guard let q = queued else { return }
        queuedTimer?.cancel()
        // Take it now: a new email may be queued before this task runs, and must not replace it.
        queued = nil
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { queuedSend = nil }
        Task { await deliver(q) }
    }

    private func deliverQueued() async {
        guard let q = queued else { return }
        queued = nil
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { queuedSend = nil }
        await deliver(q)
    }

    private func deliver(_ q: (outgoing: OutgoingMessage, account: MailAccount, draft: ComposeDraft, saved: Bool)) async {
        #if os(iOS)
        // Leaving the app mid-send: ask iOS for time to finish, so the email isn't cut off halfway.
        let bg = UIApplication.shared.beginBackgroundTask(withName: "Sending email")
        defer { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) } }
        #endif
        do {
            try await send(q.outgoing, from: q.account)
            if q.saved { sentDraft(q.draft.id) }
        } catch {
            let note = (error as? MailError) == .maybeSent
                ? "Your connection dropped as it went, so it may have been sent. Check Sent before sending again."
                : "Couldn’t send. Check your connection and try again."
            reopenedDraft = ReopenedDraft(draft: q.draft, note: note)
        }
    }

    func sentDraft(_ id: UUID) { removeDraft(id) }
    func discardDraft(_ id: UUID) { removeDraft(id) }

    private func removeDraft(_ id: UUID) {
        draftSyncTasks[id]?.cancel()
        let d = draftStore.load(id)
        draftStore.delete(id)
        loadDrafts()
        if let d, let account = snapshot.accounts.first(where: { $0.id == d.accountID }), let password = Keychain.read(account.id) {
            let engine = self.engine
            Task.detached { try? await engine.deleteDraftFromServer(d, account: account, password: password) }
        }
    }

    /// Copies the draft to the account's Drafts folder within 5 seconds of a change (or right away when leaving the app).
    func syncDraftSoon(_ id: UUID, immediately: Bool = false) {
        if !immediately, draftSyncTasks[id] != nil { return }
        draftSyncTasks[id]?.cancel()
        draftSyncTasks[id] = Task { [weak self] in
            if !immediately { try? await Task.sleep(nanoseconds: 5_000_000_000) }
            guard !Task.isCancelled else { return }
            let uploaded = await self?.pushDraft(id) ?? false
            self?.draftSyncTasks[id] = nil
            // Typed more while it was uploading? Send that too, so the account copy is never behind.
            // (If offline, the copy on the device is still saved; we try again on the next change.)
            if uploaded, let self, let d = self.draftStore.load(id), d.needsServerSync {
                self.syncDraftSoon(id)
            }
        }
    }

    @discardableResult
    private func pushDraft(_ id: UUID) async -> Bool {
        guard var d = draftStore.load(id), d.needsServerSync,
              let account = snapshot.accounts.first(where: { $0.id == d.accountID }) ?? snapshot.accounts.first,
              let password = Keychain.read(account.id) else { return false }
        let roles = snapshot.roles[account.id] ?? MailboxRoles()
        guard roles.drafts != nil else { return false }
        let started = Date()
        guard let result = try? await engine.saveDraftToServer(d, account: account, password: password, roles: roles) else { return false }
        // Re-read: the person may have kept typing while we uploaded.
        guard let latest = draftStore.load(id) else {
            // Sent or deleted while uploading: remove the copy we just made, and don't bring the draft back.
            var gone = d
            gone.serverMailbox = result.mailbox
            gone.serverUID = result.uid
            let engine = self.engine
            Task.detached { try? await engine.deleteDraftFromServer(gone, account: account, password: password) }
            return false
        }
        d = latest
        d.serverMailbox = result.mailbox
        d.serverUID = result.uid
        d.serverSyncedAt = started
        draftStore.save(d)
        return true
    }

    // MARK: Search (matching runs on the device)

    func search(_ q: SearchQuery) -> SearchResults {
        SearchEngine.search(q, in: snapshot.messages)
    }

    var recentAttachments: [(message: MailMessage, attachment: AttachmentInfo)] {
        Array(SearchEngine.allAttachments(in: snapshot.messages).prefix(40))
    }

    /// Smart reading of the description. Sends only the typed words (never email), and only when smart features are on.
    func understand(_ text: String) async -> SearchQuery? {
        guard serverAssistOn, text.trimmingCharacters(in: .whitespaces).count >= 3 else { return nil }
        return await assist.understand(search: text)
    }

    /// Asks each email provider for older matches (device → provider; never our servers),
    /// adds them to the on-device copy and returns them.
    func searchOlder(_ q: SearchQuery) async -> [MailMessage] {
        guard !q.isEmpty else { return [] }
        var found: [MailMessage] = []
        let known = Set(snapshot.messages.map(\.id))
        let knownMessageIDs = Set(snapshot.messages.map(\.messageID).filter { !$0.isEmpty })
        for account in snapshot.accounts {
            guard let password = Keychain.read(account.id) else { continue }
            let roles = snapshot.roles[account.id] ?? MailboxRoles()
            let filter = SpamFilter(model: snapshot.spamModel, lists: snapshot.senderLists)
            if let more = try? await engine.searchProvider(q, account: account, password: password, roles: roles,
                                                           filter: filter, knownIDs: known) {
                found += more.filter { $0.messageID.isEmpty || !knownMessageIDs.contains($0.messageID) }
            }
        }
        if !found.isEmpty {
            snapshot.messages += found
            persist()
        }
        return found.sorted { $0.date > $1.date }
    }

    /// Downloads just one attachment to a temporary file for preview or sharing.
    func download(_ attachment: AttachmentInfo, of message: MailMessage) async throws -> URL {
        guard let account = account(for: message), let password = Keychain.read(account.id) else {
            throw MailError.authenticationFailed("missing password")
        }
        let data = try await engine.download(attachment, of: message, account: account, password: password)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MailboxFiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeName = attachment.filename.replacingOccurrences(of: "/", with: "-")
        let url = dir.appendingPathComponent(safeName)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: Reading

    func body(for message: MailMessage) async -> MessageBody {
        if let cached = bodies[message.id] { return cached }
        guard let account = account(for: message), let password = Keychain.read(account.id) else {
            return MessageBody(plainText: message.snippet)
        }
        do {
            let body = try await engine.body(of: message, account: account, password: password)
            bodies[message.id] = body
            // Keep the opened email's full text (and its attachment list) on the device for search.
            let text = body.plainText.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            update(message.id) { m in
                if text.count > (m.searchText?.count ?? 0) { m.searchText = String(text.prefix(8000)) }
            }
            persist()
            return body
        } catch {
            return MessageBody(plainText: message.snippet)
        }
    }

    /// Short reply ideas. Falls back to friendly defaults with no error if the service can't be reached.
    func quickReplies(for message: MailMessage, body: String) async -> [String] {
        if serverAssistOn, !message.isBulk, let ideas = await assist.replies(for: message, body: body) {
            return ideas
        }
        return message.isBulk ? [] : ["Thanks!", "Sounds good to me.", "Let me get back to you soon."]
    }

    // MARK: Sending

    func send(_ outgoing: OutgoingMessage, from account: MailAccount) async throws {
        guard let password = Keychain.read(account.id) else {
            throw MailError.authenticationFailed("missing password")
        }
        let roles = snapshot.roles[account.id] ?? MailboxRoles()
        let filed = try await engine.send(outgoing, account: account, password: password, roles: roles)
        if !filed {
            syncProblem = SyncProblem(title: "Sent, but no copy in your Sent folder",
                                      detail: "The email went out. Your mail server didn’t take the copy for Sent.", fixInSettings: false)
        }
        for r in outgoing.allRecipients { snapshot.senderLists.contacts.insert(r.address.lowercased()) }
        persist()
    }

    // MARK: Snooze reminders (local notifications, only after the user agrees)

    private static let askedKey = "notificationsAsked"
    private static let notifiedKey = "notifiedMessageIDs"

    /// Notifies only for new important / account & money mail, and keeps the icon badge current.
    private func notifyNewMail(previousSync: Date?) {
        var notified = Set(UserDefaults.standard.stringArray(forKey: Self.notifiedKey) ?? [])
        // Mail that a newer, overlapping check has downloaded but not yet sorted (your rules, quiet senders)
        // waits for that check to notify it: a rule saying "never notify" or "move to Noise" applies first.
        let fresh = NotificationPlanner.worthNotifying(snapshot.messages, alreadyNotified: notified, previousSync: previousSync,
                                                       muted: ruleMuted.union(arrivedThisSync), forced: ruleForced)
        let center = UNUserNotificationCenter.current()
        notifyDelivered(center)
        for m in fresh.prefix(3) {
            let content = UNMutableNotificationContent()
            content.title = m.from.displayName
            content.subtitle = m.category == .alert ? "Account & money · \(m.subject)" : m.subject
            content.body = Self.cleanPreview(m.gist ?? m.snippet)
            content.sound = .default
            // Press and hold for Archive, Send to Noise and Block sender.
            content.categoryIdentifier = NotificationRouter.mailCategory
            content.threadIdentifier = m.category.rawValue
            center.add(UNNotificationRequest(identifier: "mail-\(m.id)", content: content, trigger: nil))
        }
        if fresh.count > 3 {
            let content = UNMutableNotificationContent()
            content.title = "\(fresh.count - 3) more emails need you"
            content.body = "Open Mailbox to see them."
            center.add(UNNotificationRequest(identifier: "mail-more-\(Date().timeIntervalSince1970)", content: content, trigger: nil))
        }
        notified.formUnion(fresh.map(\.id))
        // Remember only recent ids so this never grows without bound.
        let recent = Set(snapshot.messages.map(\.id))
        UserDefaults.standard.set(Array(notified.intersection(recent)), forKey: Self.notifiedKey)
        center.setBadgeCount(NotificationPlanner.badge(for: snapshot.messages)) { _ in }
    }

    /// Drops "[image: Google]" and similar picture labels from a notification's text.
    static func cleanPreview(_ text: String) -> String {
        text.replacingOccurrences(of: #"\[(image|img)[^\]]*\]\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Called by the system in the background (iPhone) — sync, wake snoozed mail, notify.
    func backgroundRefresh() async {
        await refresh()
        // iOS suspends the app as soon as this returns: write now rather than leave it to the background
        // writer, which might not run again before the app is ended.
        saveNow()
    }

    func requestNotificationsIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.askedKey) else { return }
        showNotificationPrimer = true
    }

    func answerNotificationPrimer(allow: Bool) {
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        showNotificationPrimer = false
        guard allow else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func scheduleReminder(for message: MailMessage, at date: Date) {
        requestNotificationsIfNeeded()
        let content = UNMutableNotificationContent()
        content.title = message.from.displayName
        content.body = "Back in your inbox: \(message.subject)"
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let request = UNNotificationRequest(identifier: "snooze-\(message.id)", content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        UNUserNotificationCenter.current().add(request)
    }

    private func cancelReminder(for message: MailMessage) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["snooze-\(message.id)"])
    }

    // MARK: Previews / screenshots

    static func preview() -> MailboxModel {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("mailbox-preview.json")
        let model = MailboxModel(store: SnapshotStore(url: url))
        var snap = MailboxSnapshot()
        let acct = MailAccount(provider: .gmail, email: "you@gmail.com", displayName: "You")
        snap.accounts = [acct]
        let now = Date()
        func m(_ id: String, _ name: String, _ addr: String, _ subject: String, _ snippet: String, _ cat: MailCategory,
               folder: MailFolder = .inbox, minutes: Double, read: Bool = false, gist: String? = nil) -> MailMessage {
            MailMessage(id: id, accountID: acct.id, uid: UInt32(id.hashValue & 0xFFFF), serverMailbox: "INBOX", messageID: "",
                        from: EmailAddress(name: name, address: addr), subject: subject,
                        date: now.addingTimeInterval(-minutes * 60), snippet: snippet, isRead: read, folder: folder,
                        category: cat, gist: gist)
        }
        snap.messages = [
            m("1", "Maya Chen", "maya@studio.co", "Can you review the deck before 3?", "Hey! I pulled together the last slides — would love your eyes on the pricing page before we send it.", .important, minutes: 8, gist: "Wants your review of the pricing slides before 3pm."),
            m("2", "Dad", "dad@gmail.com", "Sunday dinner", "Mom's making lasagna. Bring the kids around 5?", .important, minutes: 55),
            m("3", "Linear", "notifications@linear.app", "3 issues assigned to you", "MBX-204 Menu bar counts drift after sleep…", .everyday, minutes: 120, read: true),
            m("4", "The Browser", "hello@thebrowser.com", "Five things worth reading", "This week: the quiet return of the long email, and why cream beats white.", .newsletter, minutes: 300),
            m("5", "Apple", "no_reply@email.apple.com", "Your receipt from Apple", "Mailbox Pro — Monthly. Total $2.99.", .receipt, minutes: 600, read: true),
            m("6", "PayPal Security", "alert@secure-verify.top", "URGENT: verify your account", "Unusual sign-in detected. Click here to restore access.", .spam, folder: .spam, minutes: 30),
        ]
        model.snapshot = snap
        return model
    }
}


extension MailMessage {
    /// Starring makes an email Important; remember what it was so unstarring can undo that.
    mutating func starred() {
        if category != .important { categoryBeforeStar = category }
        category = .important
    }

    /// Taking the star off puts the email back under its own label (Alerts, Other…).
    mutating func unstarred(isKnownContact: Bool) {
        guard category == .important else { categoryBeforeStar = nil; return }
        category = categoryBeforeStar ?? Categorizer.categoryIgnoringStar(self, isKnownContact: isKnownContact)
        categoryBeforeStar = nil
    }
}

/// Settings › "Spam removes everything from that sender" (on unless turned off).
enum SpamWholeSender {
    static let key = "spamWholeSender"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

extension MailboxModel {

}


/// Settings › Smart sorting › "Learn from what I do". On unless turned off.
enum LearnHabits {
    static let key = "learnHabits"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// Writes the saved mailbox off the main thread, one write at a time. While a write is running, further
/// saves only replace the waiting copy, so a burst of changes costs one or two writes, never a queue.
actor SnapshotWriter {
    static let shared = SnapshotWriter()
    /// Every write, background or immediate, goes through here: never an older copy over a newer one.
    nonisolated static let gate = SaveGate()
    private var pending: (MailboxSnapshot, Int)?
    private var writing = false

    func save(_ snapshot: MailboxSnapshot, sequence: Int, to store: SnapshotStore) async {
        if let p = pending, p.1 > sequence { return }
        pending = (snapshot, sequence)
        guard !writing else { return }
        writing = true
        while let next = pending {
            pending = nil
            Self.gate.write(next.0, sequence: next.1, to: store)
            await Task.yield()
        }
        writing = false
    }
}

final class SaveGate: @unchecked Sendable {
    private let lock = NSLock()
    private var lastWritten = 0

    func write(_ snapshot: MailboxSnapshot, sequence: Int, to store: SnapshotStore) {
        lock.lock()
        defer { lock.unlock() }
        guard sequence > lastWritten else { return }
        try? store.save(snapshot)
        lastWritten = sequence
    }
}
