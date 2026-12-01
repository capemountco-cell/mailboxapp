import AuthenticationServices
import Foundation
import MailboxCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// "Sign in with Google": Google's own sign-in page in a secure browser sheet, no app password.
/// The page hands back a one-time code, which is swapped for a refresh token kept in the Keychain.
@MainActor
final class GoogleSignInFlow: NSObject, ASWebAuthenticationPresentationContextProviding {
    /// The OAuth client ID from Mailbox's Google Cloud project (an iOS client; not a secret).
    /// Empty until the project is set up: the "Sign in with Google" button stays hidden.
    static let clientID = ""

    static var isConfigured: Bool { clientID.hasSuffix(".apps.googleusercontent.com") }

    /// Google's redirect for installed apps: the client ID backwards ("com.googleusercontent.apps.123-abc").
    static var redirectScheme: String { clientID.split(separator: ".").reversed().joined(separator: ".") }
    static var redirectURI: String { redirectScheme + ":/oauth2redirect" }

    private var session: ASWebAuthenticationSession?

    struct Result {
        let email: String
        let credential: String
    }

    func signIn(hint: String?) async throws -> Result {
        let verifier = PKCE.verifier()
        let url = GoogleTokens.authorizationURL(clientID: Self.clientID, redirectURI: Self.redirectURI,
                                                challenge: PKCE.challenge(for: verifier), loginHint: hint)
        let callback: URL = try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: Self.redirectScheme) { url, error in
                if let url { cont.resume(returning: url) }
                else { cont.resume(throwing: error ?? MailError.authenticationFailed("Sign-in was cancelled.")) }
            }
            s.presentationContextProvider = self
            session = s
            s.start()
        }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value else {
            throw MailError.authenticationFailed("Google didn’t finish signing in. Please try again.")
        }
        let grant = try await GoogleTokens.exchange(code: code, verifier: verifier, clientID: Self.clientID,
                                                    redirectURI: Self.redirectURI)
        guard let email = (grant.email ?? hint)?.lowercased(), email.contains("@") else {
            throw MailError.authenticationFailed("Google didn’t say which account you signed in with. Please try again.")
        }
        return Result(email: email, credential: OAuthCredential.make(clientID: Self.clientID, refreshToken: grant.refreshToken))
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            #if os(iOS)
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first.map { UIWindow(windowScene: $0) } ?? ASPresentationAnchor()
            #else
            return NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
            #endif
        }
    }
}
