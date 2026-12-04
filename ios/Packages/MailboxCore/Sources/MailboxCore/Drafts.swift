import Foundation

/// One saved version of a draft, so you can go back.
public struct DraftVersion: Codable, Sendable, Equatable {
    public var savedAt: Date
    public var subject: String
    public var body: String

    public var wordCount: Int { body.split(whereSeparator: { $0.isWhitespace }).count }
}

/// A file added to a draft. The file itself is kept in the draft's folder on the device.
public struct DraftAttachment: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var filename: String
    public var mimeType: String
    public var size: Int

    public init(id: UUID = UUID(), filename: String, mimeType: String, size: Int) {
        self.id = id
        self.filename = filename
        self.mimeType = mimeType
        self.size = size
    }

    /// "2.4 MB", "830 KB".
    public var sizeText: String {
        if size >= 1_000_000 { return String(format: "%.1f MB", Double(size) / 1_000_000) }
        return "\(max(1, size / 1000)) KB"
    }
}

/// An email being written. Saved to the device on every change.
public struct Draft: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var accountID: String?
    public var to: String
    public var cc: String
    /// Hidden copies (nil in drafts saved before Bcc existed).
    public var bcc: String?
    public var subject: String
    public var body: String
    public var inReplyTo: String?
    public var references: [String]
    public var createdAt: Date
    public var updatedAt: Date
    /// Where the cursor was, so a recovered draft reopens exactly where you left off.
    public var cursor: Int?
    public var versions: [DraftVersion]
    /// The copy in the email account's Drafts folder (replaced as the draft changes).
    public var serverMailbox: String?
    public var serverUID: UInt32?
    /// When the server copy was last brought up to date.
    public var serverSyncedAt: Date?
    /// Send later: when this email should go out (nil = not scheduled).
    public var sendAt: Date?
    /// The text with its formatting (nil = plain text only). `body` always holds the plain version.
    public var rich: [RichRun]?
    /// Files to send with it; kept beside the draft on the device.
    public var attachments: [DraftAttachment]?

    public init(id: UUID = UUID(), accountID: String? = nil, to: String = "", cc: String = "", subject: String = "",
                body: String = "", inReplyTo: String? = nil, references: [String] = [], now: Date = Date()) {
        self.id = id
        self.accountID = accountID
        self.to = to
        self.cc = cc
        self.subject = subject
        self.body = body
        self.inReplyTo = inReplyTo
        self.references = references
        self.createdAt = now
        self.updatedAt = now
        self.versions = []
        self.cursor = nil
    }

    /// Nothing worth keeping yet (no recipient, subject, text or attachment).
    public var isBlank: Bool {
        to.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && cc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (bcc ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (attachments ?? []).isEmpty
            && subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The formatted version to send, or nil when it's plain text. The earlier email in a reply
    /// (the part of `body` after what was typed) follows as plain text.
    public var html: String? {
        guard let rich, RichText.hasFormatting(rich) else { return nil }
        let typed = RichText.plainText(rich)
        let quoted = body.hasPrefix(typed) ? String(body.dropFirst(typed.count)) : ""
        return RichText.html(rich, quoted: quoted)
    }

    public var needsServerSync: Bool {
        guard !isBlank else { return false }
        guard let synced = serverSyncedAt else { return true }
        return updatedAt > synced
    }
}

/// Keeps drafts safe on the device.
///
/// - Every change is written to its own file in one atomic step (a new file is written, then swapped in),
///   so a crash or power loss mid-save can never damage the last good copy.
/// - While a draft is open, a small marker file records which one. If the app closes unexpectedly,
///   the marker is still there on the next launch and the draft reopens automatically.
/// - Up to 20 earlier versions are kept per draft, one per pause in writing.
public final class DraftStore: @unchecked Sendable {
    /// True when the last save couldn't be written (for example, the device is full).
    public private(set) var lastSaveFailed = false
    public let directory: URL
    public static let maxVersions = 20
    /// A new version is kept when you pause this long, or when the text changes a lot.
    public static let versionInterval: TimeInterval = 30
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("Mailbox/Drafts", isDirectory: true)
    }

    private func url(for id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).json") }
    private var markerURL: URL { directory.appendingPathComponent("open-draft.marker") }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    /// Saves the draft right now. Call on every change; it's fast (a few kilobytes).
    @discardableResult
    public func save(_ draft: Draft, now: Date = Date()) -> Draft {
        lock.lock(); defer { lock.unlock() }
        var d = draft
        let previous = loadUnlocked(d.id)
        d.versions = previous?.versions ?? d.versions
        let changed = previous.map {
            $0.body != d.body || $0.subject != d.subject || $0.to != d.to || $0.cc != d.cc || $0.bcc != d.bcc
                || $0.rich != d.rich || $0.attachments != d.attachments
        } ?? true
        if changed { d.updatedAt = now }
        if changed, !d.body.isEmpty || !d.subject.isEmpty {
            let last = d.versions.last
            let bigChange = last.map { abs($0.body.count - d.body.count) >= 200 } ?? true
            if last == nil || now.timeIntervalSince(last!.savedAt) >= Self.versionInterval || bigChange {
                d.versions.append(DraftVersion(savedAt: now, subject: d.subject, body: d.body))
            } else {
                d.versions[d.versions.count - 1] = DraftVersion(savedAt: now, subject: d.subject, body: d.body)
            }
            if d.versions.count > Self.maxVersions { d.versions.removeFirst(d.versions.count - Self.maxVersions) }
        }
        do {
            try Self.encoder.encode(d).write(to: url(for: d.id), options: [.atomic])
            lastSaveFailed = false
        } catch {
            lastSaveFailed = true
        }
        return d
    }

    public func load(_ id: UUID) -> Draft? {
        lock.lock(); defer { lock.unlock() }
        return loadUnlocked(id)
    }

    private func loadUnlocked(_ id: UUID) -> Draft? {
        guard let data = try? Data(contentsOf: url(for: id)) else { return nil }
        return try? Self.decoder.decode(Draft.self, from: data)
    }

    /// All drafts, newest first. Blank ones are left out.
    public func all() -> [Draft] {
        lock.lock(); defer { lock.unlock() }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? Self.decoder.decode(Draft.self, from: Data(contentsOf: $0)) }
            .filter { !$0.isBlank }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Removes a draft (only after it has actually been sent, or the person deletes it).
    public func delete(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: url(for: id))
        try? FileManager.default.removeItem(at: filesDirectory(for: id))
        if openDraftIDUnlocked() == id { try? FileManager.default.removeItem(at: markerURL) }
    }

    // MARK: Attachments

    /// Where a draft's files are kept.
    public func filesDirectory(for id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString)-files", isDirectory: true) }

    /// Keeps a copy of the file with the draft and returns its description.
    public func addAttachment(_ data: Data, filename: String, mimeType: String, to draftID: UUID) -> DraftAttachment? {
        let a = DraftAttachment(filename: filename, mimeType: mimeType, size: data.count)
        let folder = filesDirectory(for: draftID)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try data.write(to: folder.appendingPathComponent(a.id.uuidString), options: [.atomic])
            return a
        } catch {
            return nil
        }
    }

    public func attachmentData(_ a: DraftAttachment, draftID: UUID) -> Data? {
        try? Data(contentsOf: filesDirectory(for: draftID).appendingPathComponent(a.id.uuidString))
    }

    public func removeAttachment(_ a: DraftAttachment, draftID: UUID) {
        try? FileManager.default.removeItem(at: filesDirectory(for: draftID).appendingPathComponent(a.id.uuidString))
    }

    /// The files ready to send, or nil if any of them can't be read: the email must not go out quietly
    /// without a file it says is attached.
    public func outgoingAttachments(for d: Draft) -> [OutgoingAttachment]? {
        var out: [OutgoingAttachment] = []
        for a in d.attachments ?? [] {
            guard let data = attachmentData(a, draftID: d.id) else { return nil }
            out.append(OutgoingAttachment(filename: a.filename, mimeType: a.mimeType, data: data))
        }
        return out
    }

    // MARK: Crash recovery

    /// Records that this draft is open. Cleared when it's closed normally or sent.
    public func markOpen(_ id: UUID) {
        try? Data(id.uuidString.utf8).write(to: markerURL, options: [.atomic])
    }

    public func markClosed(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        if openDraftIDUnlocked() == id { try? FileManager.default.removeItem(at: markerURL) }
    }

    private func openDraftIDUnlocked() -> UUID? {
        guard let data = try? Data(contentsOf: markerURL) else { return nil }
        return UUID(uuidString: String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The draft that was open when the app last closed unexpectedly, if any.
    public func draftToRecover() -> Draft? {
        lock.lock()
        let id = openDraftIDUnlocked()
        lock.unlock()
        guard let id, let d = load(id), !d.isBlank else { return nil }
        return d
    }
}


/// The quick choices for Send later.
public enum SendLaterOption: CaseIterable, Sendable {
    case tomorrowMorning, tomorrowAfternoon, mondayMorning

    public var title: String {
        switch self {
        case .tomorrowMorning: return "Tomorrow morning"
        case .tomorrowAfternoon: return "Tomorrow afternoon"
        case .mondayMorning: return "Monday morning"
        }
    }

    public func date(from now: Date = Date(), calendar: Calendar = .current) -> Date {
        let startToday = calendar.startOfDay(for: now)
        switch self {
        case .tomorrowMorning:
            let day = calendar.date(byAdding: .day, value: 1, to: startToday)!
            return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
        case .tomorrowAfternoon:
            let day = calendar.date(byAdding: .day, value: 1, to: startToday)!
            return calendar.date(bySettingHour: 13, minute: 0, second: 0, of: day)!
        case .mondayMorning:
            // The next Monday strictly after today.
            var day = calendar.date(byAdding: .day, value: 1, to: startToday)!
            while calendar.component(.weekday, from: day) != 2 { day = calendar.date(byAdding: .day, value: 1, to: day)! }
            return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
        }
    }
}

extension DraftStore {
    /// Scheduled emails whose time has come.
    public func dueToSend(now: Date = Date()) -> [Draft] {
        all().filter { d in d.sendAt.map { $0 <= now } ?? false }
    }

    /// The draft as it is right now, if it is still scheduled and due. Sending works down a list made before
    /// the first email went: by the time a later one's turn comes, it may have been unscheduled, edited, or
    /// sent by an overlapping check, so it is looked up again rather than sent from the old list.
    public func stillDue(_ id: UUID, now: Date = Date()) -> Draft? {
        guard let d = load(id), let at = d.sendAt, at <= now else { return nil }
        return d
    }
}
