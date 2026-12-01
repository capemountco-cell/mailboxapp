import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// "Sign in with Google": instead of an app password, the Keychain holds a Google refresh token.
/// It's stored as one string so it travels through the same places a password does; the mail
/// clients turn it into a short-lived access token and sign in with XOAUTH2.
public enum OAuthCredential {
    static let prefix = "oauth2|google|"

    public static func make(clientID: String, refreshToken: String) -> String {
        prefix + clientID + "|" + refreshToken
    }

    /// Client ID and refresh token, when the stored secret is a Google sign-in rather than a password.
    public static func parse(_ secret: String) -> (clientID: String, refreshToken: String)? {
        guard secret.hasPrefix(prefix) else { return nil }
        let rest = secret.dropFirst(prefix.count)
        guard let bar = rest.firstIndex(of: "|") else { return nil }
        let id = String(rest[..<bar]), token = String(rest[rest.index(after: bar)...])
        guard !id.isEmpty, !token.isEmpty else { return nil }
        return (id, token)
    }

    public static func isOAuth(_ secret: String) -> Bool { parse(secret) != nil }

    /// The SASL XOAUTH2 string IMAP and SMTP expect, already base64-encoded.
    public static func xoauth2(user: String, accessToken: String) -> String {
        Data("user=\(user)\u{1}auth=Bearer \(accessToken)\u{1}\u{1}".utf8).base64EncodedString()
    }
}

/// Talks to Google's sign-in service: turns the code from the sign-in page into tokens, and keeps
/// a short-lived access token per account (refreshed a few minutes before it runs out).
public actor GoogleTokens {
    public static let shared = GoogleTokens()

    public static let authorizeURL = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    public static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
    /// Full mail access (IMAP and SMTP) plus the address the person signed in with.
    public static let scopes = "https://mail.google.com/ openid email"

    private var cache: [String: (token: String, expires: Date)] = [:]

    public struct Grant: Sendable {
        public let refreshToken: String
        public let accessToken: String
        public let email: String?
    }

    /// The sign-in page address, with PKCE.
    public static func authorizationURL(clientID: String, redirectURI: String, challenge: String, loginHint: String?) -> URL {
        var c = URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]
        if let hint = loginHint, hint.contains("@") { items.append(URLQueryItem(name: "login_hint", value: hint)) }
        c.queryItems = items
        return c.url!
    }

    /// Swaps the code from the sign-in page for tokens.
    public static func exchange(code: String, verifier: String, clientID: String, redirectURI: String) async throws -> Grant {
        let json = try await post([
            "code": code, "code_verifier": verifier, "client_id": clientID,
            "redirect_uri": redirectURI, "grant_type": "authorization_code",
        ])
        guard let refresh = json["refresh_token"] as? String, let access = json["access_token"] as? String else {
            throw MailError.authenticationFailed("Google didn’t finish signing in. Please try again.")
        }
        return Grant(refreshToken: refresh, accessToken: access, email: (json["id_token"] as? String).flatMap(emailFromIDToken))
    }

    /// A valid access token for this sign-in, from the cache or freshly refreshed.
    public func accessToken(clientID: String, refreshToken: String, now: Date = Date()) async throws -> String {
        if let hit = cache[refreshToken], hit.expires > now.addingTimeInterval(120) { return hit.token }
        let json = try await Self.post([
            "client_id": clientID, "refresh_token": refreshToken, "grant_type": "refresh_token",
        ])
        guard let token = json["access_token"] as? String else {
            throw MailError.authenticationFailed("Sign in with Google again to keep getting mail.")
        }
        let seconds = (json["expires_in"] as? Double) ?? Double((json["expires_in"] as? Int) ?? 3600)
        cache[refreshToken] = (token, now.addingTimeInterval(seconds))
        return token
    }

    private static func post(_ fields: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: tokenURL, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            if (json["error"] as? String) == "invalid_grant" {
                throw MailError.authenticationFailed("Sign in with Google again to keep getting mail.")
            }
            throw MailError.authenticationFailed("Google didn’t accept the sign-in. Please try again.")
        }
        return json
    }

    /// The address inside Google's ID token (the middle, base64url part of the JWT).
    static func emailFromIDToken(_ jwt: String) -> String? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return json["email"] as? String
    }
}

/// PKCE: a random verifier and its SHA-256 challenge, so the code from the sign-in page is useless to anyone else.
public enum PKCE {
    public static func verifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        return base64URL(Data(bytes))
    }

    public static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256Digest.hash(Array(verifier.utf8))))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// A small SHA-256 (the core package also builds on Linux, where CryptoKit isn't available).
enum SHA256Digest {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func hash(_ message: [UInt8]) -> [UInt8] {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var msg = message
        let bitLength = UInt64(message.count) * 8
        msg.append(0x80)
        while msg.count % 64 != 56 { msg.append(0) }
        for i in (0..<8).reversed() { msg.append(UInt8((bitLength >> (UInt64(i) * 8)) & 0xff)) }
        func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
        for chunk in stride(from: 0, to: msg.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let b = chunk + i * 4
                w[i] = UInt32(msg[b]) << 24 | UInt32(msg[b + 1]) << 16 | UInt32(msg[b + 2]) << 8 | UInt32(msg[b + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        return h.flatMap { v in (0..<4).map { UInt8((v >> (24 - UInt32($0) * 8)) & 0xff) } }
    }
}
