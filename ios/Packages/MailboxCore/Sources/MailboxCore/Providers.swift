import Foundation

public enum SecurityMode: String, Codable, Sendable, Hashable {
    /// TLS from the first byte (ports 993 / 465).
    case tls
    /// Plain connection upgraded with STARTTLS (port 587).
    case startTLS
}

public struct ServerSettings: Codable, Hashable, Sendable {
    public var host: String
    public var port: Int
    public var security: SecurityMode

    public init(host: String, port: Int, security: SecurityMode) {
        self.host = host
        self.port = port
        self.security = security
    }
}

public enum MailProvider: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case gmail, icloud, yahoo, fastmail, aol, zoho, other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gmail: return "Gmail"
        case .icloud: return "iCloud Mail"
        case .yahoo: return "Yahoo Mail"
        case .fastmail: return "Fastmail"
        case .aol: return "AOL Mail"
        case .zoho: return "Zoho Mail"
        case .other: return "Other (IMAP)"
        }
    }

    public var imap: ServerSettings? {
        switch self {
        case .gmail: return .init(host: "imap.gmail.com", port: 993, security: .tls)
        case .icloud: return .init(host: "imap.mail.me.com", port: 993, security: .tls)
        case .yahoo: return .init(host: "imap.mail.yahoo.com", port: 993, security: .tls)
        case .fastmail: return .init(host: "imap.fastmail.com", port: 993, security: .tls)
        case .aol: return .init(host: "imap.aol.com", port: 993, security: .tls)
        case .zoho: return .init(host: "imap.zoho.com", port: 993, security: .tls)
        case .other: return nil
        }
    }

    public var smtp: ServerSettings? {
        switch self {
        case .gmail: return .init(host: "smtp.gmail.com", port: 465, security: .tls)
        case .icloud: return .init(host: "smtp.mail.me.com", port: 587, security: .startTLS)
        case .yahoo: return .init(host: "smtp.mail.yahoo.com", port: 465, security: .tls)
        case .fastmail: return .init(host: "smtp.fastmail.com", port: 465, security: .tls)
        case .aol: return .init(host: "smtp.aol.com", port: 465, security: .tls)
        case .zoho: return .init(host: "smtp.zoho.com", port: 465, security: .tls)
        case .other: return nil
        }
    }

    /// Plain-language steps for creating an app password.
    public var appPasswordHelp: String {
        switch self {
        case .gmail:
            return "Turn on 2-Step Verification in your Google Account, then search for “App passwords”, create one called Mailbox, and paste the 16 letters here."
        case .icloud:
            return "Go to account.apple.com → Sign-In and Security → App-Specific Passwords, create one called Mailbox, and paste it here."
        case .yahoo:
            return "Open Yahoo Account Security → Generate app password, name it Mailbox, and paste it here."
        case .fastmail:
            return "Open Fastmail Settings → Privacy & Security → App passwords, create one for Mail (IMAP/SMTP), and paste it here."
        case .aol:
            return "Open AOL Account Security → Generate app password, name it Mailbox, and paste it here."
        case .zoho:
            return "Open Zoho Accounts → Security → App Passwords, create one called Mailbox, and paste it here."
        case .other:
            return "Use the IMAP and SMTP details from your email provider. Many providers require an app password instead of your normal password."
        }
    }

    public var appPasswordURL: URL? {
        switch self {
        case .gmail: return URL(string: "https://myaccount.google.com/apppasswords")
        case .icloud: return URL(string: "https://account.apple.com")
        case .yahoo: return URL(string: "https://login.yahoo.com/account/security")
        case .fastmail: return URL(string: "https://app.fastmail.com/settings/security/apppasswords")
        case .aol: return URL(string: "https://login.aol.com/account/security")
        case .zoho: return URL(string: "https://accounts.zoho.com/home#security/app_password")
        case .other: return nil
        }
    }

    /// Guess the provider from an email address.
    public static func detect(email: String) -> MailProvider {
        let domain = email.split(separator: "@").last.map { $0.lowercased() } ?? ""
        switch domain {
        case "gmail.com", "googlemail.com": return .gmail
        case "icloud.com", "me.com", "mac.com": return .icloud
        case "yahoo.com", "ymail.com", "rocketmail.com": return .yahoo
        case "fastmail.com", "fastmail.fm": return .fastmail
        case "aol.com": return .aol
        case "zoho.com", "zohomail.com": return .zoho
        default:
            if domain.hasPrefix("yahoo.") { return .yahoo }
            return .other
        }
    }
}

public struct MailAccount: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var provider: MailProvider
    public var email: String
    public var displayName: String
    public var username: String
    public var imap: ServerSettings
    public var smtp: ServerSettings
    /// Accent dot colour index for multi-account lists.
    public var colorIndex: Int

    public init(
        id: String = UUID().uuidString, provider: MailProvider, email: String, displayName: String,
        username: String? = nil, imap: ServerSettings? = nil, smtp: ServerSettings? = nil, colorIndex: Int = 0
    ) {
        self.id = id
        self.provider = provider
        self.email = email
        self.displayName = displayName
        self.username = username ?? email
        self.imap = imap ?? provider.imap ?? .init(host: "", port: 993, security: .tls)
        self.smtp = smtp ?? provider.smtp ?? .init(host: "", port: 465, security: .tls)
        self.colorIndex = colorIndex
    }
}
