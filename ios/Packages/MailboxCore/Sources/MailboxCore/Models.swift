import Foundation

/// Where a message lives, from the user's point of view.
public enum MailFolder: String, Codable, CaseIterable, Sendable, Hashable {
    /// `newsletters`: newsletters people subscribe to, in their own place apart from promotions in Noise.
    case inbox, later, newsletters, noise, archive, spam, trash, sent

    public var title: String {
        switch self {
        case .inbox: return "Inbox"
        case .later: return "Later"
        case .newsletters: return "Newsletters"
        case .noise: return "Noise"
        case .archive: return "Archive"
        case .spam: return "Spam"
        case .trash: return "Trash"
        case .sent: return "Sent"
        }
    }
}

/// The sorting bucket shown as chips in the inbox.
public enum MailCategory: String, Codable, CaseIterable, Sendable, Hashable {
    /// `newsletter`: something you subscribed to read. `promotion`: sales, offers and other marketing.
    case important, alert, everyday, newsletter, promotion, receipt, spam

    public var title: String {
        switch self {
        case .important: return "Important"
        case .alert: return "Account & money"
        case .everyday: return "People"
        case .newsletter: return "Newsletters"
        case .promotion: return "Promotions"
        case .receipt: return "Receipts"
        case .spam: return "Spam"
        }
    }

    /// Categories that belong in the Inbox. Everything else is Noise or Spam.
    public var belongsInInbox: Bool { self == .important || self == .alert || self == .everyday }
}

/// Parsed List-Unsubscribe / List-Unsubscribe-Post headers.
public struct UnsubscribeInfo: Codable, Hashable, Sendable {
    public var web: URL?
    public var mailto: String?
    /// RFC 8058: a single POST unsubscribes, no web page needed.
    public var oneClick: Bool

    public init(web: URL? = nil, mailto: String? = nil, oneClick: Bool = false) {
        self.web = web
        self.mailto = mailto
        self.oneClick = oneClick
    }

    public static func parse(_ header: String?, post: String?) -> UnsubscribeInfo? {
        guard let header, !header.isEmpty else { return nil }
        var info = UnsubscribeInfo()
        var rest = Substring(header)
        while let lt = rest.firstIndex(of: "<"), let gt = rest[lt...].firstIndex(of: ">") {
            let item = rest[rest.index(after: lt)..<gt].trimmingCharacters(in: .whitespaces)
            if item.lowercased().hasPrefix("mailto:"), info.mailto == nil {
                info.mailto = String(item.dropFirst("mailto:".count))
            } else if item.lowercased().hasPrefix("https://") || item.lowercased().hasPrefix("http://"), info.web == nil {
                info.web = URL(string: item)
            }
            rest = rest[rest.index(after: gt)...]
        }
        info.oneClick = info.web != nil && (post ?? "").lowercased().contains("list-unsubscribe=one-click")
        return (info.web == nil && info.mailto == nil) ? nil : info
    }
}

public struct EmailAddress: Codable, Hashable, Sendable {
    public var name: String
    public var address: String

    public init(name: String = "", address: String) {
        self.name = name
        self.address = address
    }

    /// Name if there is one, otherwise the part before the @.
    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return trimmed }
        return address.split(separator: "@").first.map(String.init) ?? address
    }

    public var domain: String {
        guard let at = address.lastIndex(of: "@") else { return "" }
        return String(address[address.index(after: at)...]).lowercased()
    }

    /// Initials for avatar circles.
    public var initials: String {
        let words = displayName.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" })
        let letters = words.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }
}

public struct MailMessage: Codable, Hashable, Identifiable, Sendable {
    /// Stable id: account + mailbox + uid.
    public var id: String
    public var accountID: String
    public var uid: UInt32
    public var serverMailbox: String
    public var messageID: String
    public var from: EmailAddress
    public var replyTo: EmailAddress?
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    public var subject: String
    public var date: Date
    public var snippet: String
    public var isRead: Bool
    public var isFlagged: Bool
    public var folder: MailFolder
    public var category: MailCategory
    /// The label an email had before you starred it, so unstarring puts it back.
    public var categoryBeforeStar: MailCategory? = nil
    public var spamScore: Double
    /// One-line summary from the server sorter, if available.
    public var gist: String?
    public var snoozedUntil: Date?
    public var references: [String]
    public var hasAttachments: Bool
    public var isBulk: Bool
    /// How to unsubscribe, when the sender offers it.
    public var unsubscribe: UnsubscribeInfo?
    /// First time we've seen this person (shown in the screener). Optional for older saved data.
    public var newSender: Bool?
    public var isNewSender: Bool { newSender ?? false }
    /// Files attached to this email (names and types only; the files stay on the server until opened).
    public var attachments: [AttachmentInfo]?
    /// The first few thousand characters of the email's text, kept on the device for search.
    public var searchText: String?
    /// Plain-language reasons the filter flagged this message.
    public var spamReasons: [String]

    public init(
        id: String, accountID: String, uid: UInt32, serverMailbox: String, messageID: String,
        from: EmailAddress, replyTo: EmailAddress? = nil, to: [EmailAddress] = [], cc: [EmailAddress] = [],
        subject: String, date: Date, snippet: String, isRead: Bool = false, isFlagged: Bool = false,
        folder: MailFolder = .inbox, category: MailCategory = .everyday, spamScore: Double = 0,
        gist: String? = nil, snoozedUntil: Date? = nil, references: [String] = [],
        hasAttachments: Bool = false, isBulk: Bool = false, spamReasons: [String] = [],
        unsubscribe: UnsubscribeInfo? = nil, newSender: Bool? = nil,
        attachments: [AttachmentInfo]? = nil, searchText: String? = nil
    ) {
        self.id = id
        self.accountID = accountID
        self.uid = uid
        self.serverMailbox = serverMailbox
        self.messageID = messageID
        self.from = from
        self.replyTo = replyTo
        self.to = to
        self.cc = cc
        self.subject = subject
        self.date = date
        self.snippet = snippet
        self.isRead = isRead
        self.isFlagged = isFlagged
        self.folder = folder
        self.category = category
        self.spamScore = spamScore
        self.gist = gist
        self.snoozedUntil = snoozedUntil
        self.references = references
        self.hasAttachments = hasAttachments
        self.isBulk = isBulk
        self.spamReasons = spamReasons
        self.unsubscribe = unsubscribe
        self.newSender = newSender
        self.attachments = attachments
        self.searchText = searchText
    }
}

/// A fully downloaded message body for the reading view.
public struct MessageBody: Codable, Hashable, Sendable {
    public var plainText: String
    public var html: String?
    public var attachments: [AttachmentInfo]

    public init(plainText: String, html: String? = nil, attachments: [AttachmentInfo] = []) {
        self.plainText = plainText
        self.html = html
        self.attachments = attachments
    }
}

public struct AttachmentInfo: Codable, Hashable, Sendable {
    public var filename: String
    public var mimeType: String
    public var size: Int
    /// IMAP part number (e.g. "2" or "1.2") so just this file can be downloaded later.
    public var section: String?
    /// Transfer encoding of the part ("base64", "quoted-printable", ...).
    public var encoding: String?

    public init(filename: String, mimeType: String, size: Int, section: String? = nil, encoding: String? = nil) {
        self.filename = filename
        self.mimeType = mimeType
        self.size = size
        self.section = section
        self.encoding = encoding
    }

    /// Lower-cased file extension ("pdf"), empty if none.
    public var fileExtension: String {
        guard let dot = filename.lastIndex(of: ".") else { return "" }
        return String(filename[filename.index(after: dot)...]).lowercased()
    }
}
