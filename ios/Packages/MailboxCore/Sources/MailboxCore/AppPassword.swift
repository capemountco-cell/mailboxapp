import Foundation

/// One step in getting an app password from a provider, in plain language.
public struct AppPasswordStep: Sendable, Hashable {
    public var title: String
    public var detail: String
    public var buttonTitle: String
    public var url: URL?
    /// A step people often have done already (e.g. 2-Step Verification).
    public var mayBeDone: Bool
}

/// What the app password field currently holds.
public enum AppPasswordCheck: Equatable, Sendable {
    case empty
    /// Still typing or pasting a code of the right kind.
    case typing(count: Int, of: Int)
    /// Exactly the shape the provider's codes have.
    case looksRight
    /// Almost certainly the person's normal account password. Never send it.
    case looksLikeAccountPassword
    /// The provider's codes have no fixed shape; anything non-empty is allowed.
    case anyFormat
}

public enum CodeAlphabet: Sendable { case letters, lettersAndDigits }

extension MailProvider {
    /// Length and alphabet of this provider's app passwords, when they are fixed.
    public var appPasswordShape: (length: Int, alphabet: CodeAlphabet)? {
        switch self {
        case .gmail, .yahoo, .aol, .icloud: return (16, .letters)
        case .fastmail: return (16, .lettersAndDigits)
        case .zoho, .other: return nil
        }
    }

    /// What people call the code on the provider's own pages.
    public var appPasswordName: String {
        switch self {
        case .icloud: return "app-specific password"
        default: return "app password"
        }
    }

    public var appPasswordExample: String? {
        switch self {
        case .gmail, .yahoo, .aol: return "abcd efgh ijkl mnop"
        case .icloud: return "abcd-efgh-ijkl-mnop"
        default: return nil
        }
    }

    /// The steps to get a code, in order.
    public var appPasswordSteps: [AppPasswordStep] {
        switch self {
        case .gmail:
            return [
                AppPasswordStep(title: "Turn on 2-Step Verification",
                                detail: "Google requires it before it will make a code. Already on? You can skip this step.",
                                buttonTitle: "Open Google security",
                                url: URL(string: "https://myaccount.google.com/signinoptions/twosv"), mayBeDone: true),
                AppPasswordStep(title: "Make a code for Mailbox",
                                detail: "On Google’s App passwords page, type Mailbox and tap Create. Copy the 16 letters it shows.",
                                buttonTitle: "Get my code from Google",
                                url: URL(string: "https://myaccount.google.com/apppasswords"), mayBeDone: false),
            ]
        case .icloud:
            return [
                AppPasswordStep(title: "Make a code for Mailbox",
                                detail: "Sign in to your Apple Account, open Sign-In and Security, then App-Specific Passwords. Name it Mailbox and copy the code.",
                                buttonTitle: "Open Apple Account",
                                url: URL(string: "https://account.apple.com/account/manage/section/security"), mayBeDone: false),
            ]
        case .yahoo:
            return [
                AppPasswordStep(title: "Make a code for Mailbox",
                                detail: "In Yahoo Account Security, choose Generate app password, name it Mailbox, and copy the 16 letters.",
                                buttonTitle: "Open Yahoo security",
                                url: URL(string: "https://login.yahoo.com/myaccount/security/app-password"), mayBeDone: false),
            ]
        case .aol:
            return [
                AppPasswordStep(title: "Make a code for Mailbox",
                                detail: "In AOL Account Security, choose Generate app password, name it Mailbox, and copy the 16 letters.",
                                buttonTitle: "Open AOL security",
                                url: URL(string: "https://login.aol.com/myaccount/security/app-password"), mayBeDone: false),
            ]
        case .fastmail, .zoho:
            return [
                AppPasswordStep(title: "Make a code for Mailbox", detail: appPasswordHelp,
                                buttonTitle: "Open \(title) settings", url: appPasswordURL, mayBeDone: false),
            ]
        case .other:
            return []
        }
    }

    /// Opens a step's page for the right account.
    ///
    /// Google goes to whichever account the browser is signed into. `authuser` alone is
    /// not enough: when that address isn't signed in to the browser (common on a Mac, where
    /// the browser is often signed into a work account), Google quietly uses the other
    /// account and shows "The setting you are looking for is not available for your
    /// account". So Gmail links go through Google's account chooser with the address filled
    /// in: if it's already signed in it carries straight on, otherwise Google asks to sign
    /// in to exactly that account, then opens the page.
    public func url(for step: AppPasswordStep, email: String) -> URL? {
        guard let url = step.url else { return nil }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard self == .gmail, address.contains("@"),
              var page = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        page.queryItems = (page.queryItems ?? []) + [URLQueryItem(name: "authuser", value: address)]
        guard let target = page.url,
              var chooser = URLComponents(string: "https://accounts.google.com/AccountChooser") else { return url }
        chooser.queryItems = [
            URLQueryItem(name: "Email", value: address),
            URLQueryItem(name: "continue", value: target.absoluteString),
        ]
        // URLComponents leaves ":", "/", "?", "=" and "@" alone inside a query value, but the
        // continue address must arrive as one value, so encode it fully.
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        chooser.percentEncodedQueryItems = chooser.queryItems?.map {
            URLQueryItem(name: $0.name, value: $0.value?.addingPercentEncoding(withAllowedCharacters: allowed))
        }
        return chooser.url ?? target
    }

    /// Removes the spaces and dashes providers show for readability.
    public func normalizedAppPassword(_ raw: String) -> String {
        guard let shape = appPasswordShape else { return raw.trimmingCharacters(in: .whitespacesAndNewlines) }
        let code = raw.filter { !$0.isWhitespace && $0 != "-" }
        // Only tidy something that is exactly a code; anything else is sent as typed.
        guard code.count == shape.length, code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard shape.alphabet == .letters, code.allSatisfy({ $0.isLetter }) else { return code }
        // These codes are all lowercase. In Google's font a lowercase l looks like a capital I,
        // so a typed capital I is read as l; anything else is just lowercased.
        return String(code.map { $0 == "I" ? "l" : $0 }).lowercased()
    }

    /// Judges the field without sending anything anywhere.
    public func checkAppPassword(_ raw: String) -> AppPasswordCheck {
        let code = String(raw.filter { !$0.isWhitespace && $0 != "-" }.map { $0 == "I" ? "l" : $0 }).lowercased()
        if code.isEmpty { return .empty }
        guard let shape = appPasswordShape else { return .anyFormat }
        let allowed: (Character) -> Bool = {
            switch shape.alphabet {
            case .letters: return { $0.isASCII && $0.isLetter }
            case .lettersAndDigits: return { $0.isASCII && ($0.isLetter || $0.isNumber) }
            }
        }()
        // Never block: anything that isn't exactly a code is still allowed through.
        guard code.allSatisfy(allowed), code.count <= shape.length else { return .anyFormat }
        return code.count == shape.length ? .looksRight : .typing(count: code.count, of: shape.length)
    }
}
