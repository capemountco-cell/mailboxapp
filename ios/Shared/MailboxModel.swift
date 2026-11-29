import Foundation
import Observation
import SwiftUI
import UserNotifications
import MailboxCore

/// A swipe action waiting a few seconds so it can be undone.
struct PendingAction: Identifiable, Equatable {
    enum Kind: Equatable { case archive, trash, spam, notSpam, toInbox, snooze(Date), unsnooze }
    let id = UUID()
    let kind: Kind
    let messageID: String
    let label: String
}

@MainActor
@Observable
final class MailboxModel {
    // Stored state
    private(set) var snapshot: MailboxSnapshot
    private let store: SnapshotStore
    private let engine: MailEngine
    private let assist: AssistClient

    // UI state
    var isSyncing = false
    var syncProblem: String?
    var toast: PendingAction?
    var bodies: [String: MessageBody] = [:]
    var showNotificationPrimer = false
    private var pendingTask: Task<Void, Never>?
    private var pendingRevert: (() -> Void)?
    private var autoRefresh: Task<Void, Never>?

    init(store: SnapshotStore = SnapshotStore(url: SnapshotStore.defaultURL()),
         engine: MailEngine = .live,
         assist: AssistClient = AssistClient()) {
        self.store = store
        self.engine = engine
        self.assist = assist
        self.snapshot = store.load()
    }

    // MARK: Derived

    var accounts: [MailAccount] { snapshot.accounts }
    var hasAccounts: Bool { !snapshot.accounts.isEmpty }
    var summary: InboxSummary { InboxSummary.make(from: snapshot.messages) }
    var smartSorting: Bool {
        get { snapshot.smartSorting }
        set { snapshot.smartSorting = newValue; persist() }
    }
    var blockedSenders: [String] { snapshot.senderLists.blockedSenders.sorted() }
    var lastSync: Date? { snapshot.lastSync }

    func messages(in folder: MailFolder, category: MailCategory? = nil, search: String = "") -> [MailMessage] {
        var list = snapshot.messages.filter { $0.folder == folder }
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
            $0.folder == folder && (category == nil || $0.category == category) && (!unreadOnly || !$0.isRead)
        }.count
    }

    func message(id: String) -> MailMessage? { snapshot.messages.first { $0.id == id } }
    func account(for message: MailMessage) -> MailAccount? { snapshot.accounts.first { $0.id == message.accountID } }

    // MARK: Persistence

    private func persist() {
        try? store.save(snapshot)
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
        Keychain.delete(account.id)
        snapshot.accounts.removeAll { $0.id == account.id }
        snapshot.messages.removeAll { $0.accountID == account.id }
        snapshot.roles[account.id] = nil
        persist()
    }

    // MARK: Sync

    func startAutoRefresh(every seconds: TimeInterval = 180) {
        autoRefresh?.cancel()
        autoRefresh = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }

    func refresh() async {
        guard !isSyncing else { return }
        wakeSnoozed()
        guard hasAccounts else { return }
        isSyncing = true
        defer { isSyncing = false }
        var problems: [String] = []
        for account in snapshot.accounts {
            guard let password = Keychain.read(account.id) else {
                problems.append("Sign in to \(account.email) again in Settings.")
                continue
            }
            let roles = snapshot.roles[account.id] ?? MailboxRoles()
            for folder in [MailFolder.inbox, .spam, .sent] {
                guard let box = roles.serverName(for: folder) else { continue }
                let filter = SpamFilter(model: snapshot.spamModel, lists: snapshot.senderLists)
                var known: [UInt32: MailMessage] = [:]
                for m in snapshot.messages where m.accountID == account.id && m.serverMailbox == box { known[m.uid] = m }
                do {
                    let result = try await engine.sync(account, password: password, roles: roles, folder: folder,
                                                       known: known, filter: filter, limit: folder == .sent ? 60 : 150)
                    merge(result, folder: folder, account: account)
                } catch {
                    problems.append((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                    break
                }
            }
            await fileFilteredSpam(account: account, password: password, roles: roles)
        }
        snapshot.lastSync = Date()
        syncProblem = problems.first
        persist()
        await smartSort()
    }

    private func merge(_ result: SyncResult, folder: MailFolder, account: MailAccount) {
        snapshot.messages.removeAll { result.removedIDs.contains($0.id) && $0.folder != .later }
        var index: [String: Int] = [:]
        for (i, m) in snapshot.messages.enumerated() { index[m.id] = i }
        for incoming in result.messages {
            if let i = index[incoming.id] {
                var existing = snapshot.messages[i]
                existing.isRead = incoming.isRead
                existing.isFlagged = incoming.isFlagged
                snapshot.messages[i] = existing
            } else {
                snapshot.messages.append(incoming)
                index[incoming.id] = snapshot.messages.count - 1
            }
            if folder == .sent {
                for r in incoming.to + incoming.cc { snapshot.senderLists.contacts.insert(r.address.lowercased()) }
            }
        }
        // Keep the cache a sensible size.
        if snapshot.messages.count > 2000 {
            snapshot.messages.sort { $0.date > $1.date }
            snapshot.messages = Array(snapshot.messages.prefix(2000))
        }
    }

    /// Messages our filter caught while still in the server inbox get moved to the server's spam folder,
    /// so your other devices stay clean too.
    private func fileFilteredSpam(account: MailAccount, password: String, roles: MailboxRoles) async {
        guard roles.spam != nil else { return }
        let caught = snapshot.messages.filter { $0.accountID == account.id && $0.folder == .spam && $0.serverMailbox == roles.inbox }
        for m in caught {
            if let moved = try? await engine.move(m, to: .spam, account: account, password: password, roles: roles) {
                relocate(m.id, mailbox: moved.mailbox, uid: moved.uid)
            }
        }
    }

    /// After a server move, point our cached copy at its new home (or drop it if the new UID is unknown).
    private func relocate(_ id: String, mailbox: String, uid: UInt32?) {
        guard let i = snapshot.messages.firstIndex(where: { $0.id == id }) else { return }
        guard let uid else {
            if snapshot.messages[i].folder != .archive && snapshot.messages[i].folder != .trash {
                snapshot.messages.remove(at: i)
            } else {
                snapshot.messages[i].serverMailbox = mailbox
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
        guard snapshot.smartSorting else { return }
        let candidates = snapshot.messages
            .filter { $0.folder == .inbox && $0.gist == nil }
            .sorted { $0.date > $1.date }
            .prefix(25)
        guard !candidates.isEmpty, let results = await assist.triage(Array(candidates)) else { return }
        withAnimation(.easeInOut) {
            AssistClient.apply(results, to: &snapshot.messages)
        }
        persist()
    }

    private func wakeSnoozed() {
        let woken = SnoozeEngine.wake(&snapshot.messages)
        if !woken.isEmpty { persist() }
    }

    // MARK: Actions (with undo)

    func perform(_ kind: PendingAction.Kind, on message: MailMessage) {
        commitPending()
        let before = message
        let label: String
        switch kind {
        case .archive: label = "Archived"
        case .trash: label = "Moved to Trash"
        case .spam: label = "Marked as spam"
        case .notSpam, .toInbox: label = "Moved to Inbox"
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
                case .snooze(let date): m.folder = .later; m.snoozedUntil = date
                case .unsnooze: m.folder = .inbox; m.snoozedUntil = nil
                }
            }
        }
        let action = PendingAction(kind: kind, messageID: message.id, label: label)
        toast = action
        pendingRevert = { [weak self] in
            withAnimation { self?.update(before.id) { $0 = before } }
        }
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.finish(action, original: before)
        }
        if case .snooze(let date) = kind { scheduleReminder(for: message, at: date) }
        if case .unsnooze = kind { cancelReminder(for: message) }
    }

    func undo() {
        pendingTask?.cancel()
        pendingTask = nil
        pendingRevert?()
        pendingRevert = nil
        if let t = toast, case .snooze = t.kind, let m = message(id: t.messageID) { cancelReminder(for: m) }
        withAnimation { toast = nil }
    }

    /// Runs the waiting action right away (e.g. when a new action starts).
    private func commitPending() {
        guard let t = toast, let task = pendingTask else { return }
        task.cancel()
        pendingTask = nil
        pendingRevert = nil
        toast = nil
        if let m = message(id: t.messageID) {
            let original = m
            Task { await self.finish(t, original: original) }
        }
    }

    private func finish(_ action: PendingAction, original: MailMessage) async {
        if toast?.id == action.id { withAnimation { toast = nil } }
        pendingRevert = nil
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
            case .snooze, .unsnooze:
                break // Snoozing is kept on this device; the message stays in your server inbox.
            }
            persist()
        } catch {
            // Put it back where it was and explain gently.
            update(original.id) { $0 = original }
            syncProblem = (error as? LocalizedError)?.errorDescription ?? "Couldn’t reach your mail server. We put the message back."
            persist()
        }
    }

    func markRead(_ message: MailMessage, _ read: Bool = true) {
        guard message.isRead != read else { return }
        update(message.id) { $0.isRead = read }
        persist()
        serverFlag("\\Seen", on: read, message: message)
    }

    func toggleFlag(_ message: MailMessage) {
        let on = !message.isFlagged
        update(message.id) { $0.isFlagged = on; if on { $0.category = .important } }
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

    // MARK: Reading

    func body(for message: MailMessage) async -> MessageBody {
        if let cached = bodies[message.id] { return cached }
        guard let account = account(for: message), let password = Keychain.read(account.id) else {
            return MessageBody(plainText: message.snippet)
        }
        do {
            let body = try await engine.body(of: message, account: account, password: password)
            bodies[message.id] = body
            return body
        } catch {
            return MessageBody(plainText: message.snippet)
        }
    }

    /// Short reply ideas. Falls back to friendly defaults with no error if the service can't be reached.
    func quickReplies(for message: MailMessage, body: String) async -> [String] {
        if snapshot.smartSorting, !message.isBulk, let ideas = await assist.replies(for: message, body: body) {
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
        try await engine.send(outgoing, account: account, password: password, roles: roles)
        for r in outgoing.allRecipients { snapshot.senderLists.contacts.insert(r.address.lowercased()) }
        persist()
    }

    // MARK: Snooze reminders (local notifications, only after the user agrees)

    private static let askedKey = "notificationsAsked"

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
