import XCTest
@testable import MailboxCore

final class OAuthTests: XCTestCase {
    func testSHA256AndPKCE() {
        let hex = SHA256Digest.hash(Array("abc".utf8)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(hex, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(PKCE.challenge(for: "verifier-123_abc"), "YRj0KPOZ8GNEz85-jmijsem_5KiwCHDE5OrdDzKAEUg")
        XCTAssertGreaterThanOrEqual(PKCE.verifier().count, 43)
    }

    func testCredentialRoundTrip() {
        let c = OAuthCredential.make(clientID: "123-abc.apps.googleusercontent.com", refreshToken: "1//rt|with-bar")
        let p = OAuthCredential.parse(c)
        XCTAssertEqual(p?.clientID, "123-abc.apps.googleusercontent.com")
        XCTAssertEqual(p?.refreshToken, "1//rt|with-bar")
        XCTAssertNil(OAuthCredential.parse("abcdefghijklmnop"), "an app password isn't a Google sign-in")
    }

    func testXOAUTH2String() {
        let s = OAuthCredential.xoauth2(user: "me@gmail.com", accessToken: "ya29.t")
        XCTAssertEqual(String(decoding: Data(base64Encoded: s)!, as: UTF8.self), "user=me@gmail.com\u{1}auth=Bearer ya29.t\u{1}\u{1}")
    }

    func testEmailFromIDToken() {
        XCTAssertEqual(GoogleTokens.emailFromIDToken("x.eyJlbWFpbCI6ICJtZUBnbWFpbC5jb20ifQ.y"), "me@gmail.com")
    }

    func testAuthorizationURL() {
        let u = GoogleTokens.authorizationURL(clientID: "id", redirectURI: "com.googleusercontent.apps.id:/oauth2redirect", challenge: "ch", loginHint: "me@gmail.com")
        let q = URLComponents(url: u, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(q.first { $0.name == "scope" }?.value, "https://mail.google.com/ openid email")
        XCTAssertEqual(q.first { $0.name == "login_hint" }?.value, "me@gmail.com")
        XCTAssertEqual(q.first { $0.name == "access_type" }?.value, "offline")
    }
}
