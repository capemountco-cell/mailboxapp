import XCTest
@testable import MailboxCore

final class AppPasswordTests: XCTestCase {
    func testGoogleCodeIsAcceptedWithOrWithoutSpaces() {
        XCTAssertEqual(MailProvider.gmail.checkAppPassword("abcd efgh ijkl mnop"), .looksRight)
        XCTAssertEqual(MailProvider.gmail.checkAppPassword("abcdefghijklmnop"), .looksRight)
        XCTAssertEqual(MailProvider.gmail.normalizedAppPassword("abcd efgh ijkl mnop"), "abcdefghijklmnop")
    }

    func testNormalPasswordsAreCaughtBeforeSending() {
        for pw in ["MyDogRex2019!", "hunter2", "Password", "correct horse battery staple", "abcdefghijklmnopq"] {
            XCTAssertEqual(MailProvider.gmail.checkAppPassword(pw), .looksLikeAccountPassword, pw)
        }
    }

    func testPartialCodeShowsProgress() {
        XCTAssertEqual(MailProvider.gmail.checkAppPassword("abcd efgh"), .typing(count: 8, of: 16))
        XCTAssertEqual(MailProvider.gmail.checkAppPassword("   "), .empty)
    }

    func testAppleCodesUseDashes() {
        XCTAssertEqual(MailProvider.icloud.checkAppPassword("abcd-efgh-ijkl-mnop"), .looksRight)
        XCTAssertEqual(MailProvider.icloud.normalizedAppPassword("abcd-efgh-ijkl-mnop"), "abcdefghijklmnop")
    }

    func testGoogleLinksOpenTheAccountBeingConnected() {
        let step = MailProvider.gmail.appPasswordSteps[1]
        XCTAssertEqual(MailProvider.gmail.url(for: step, email: "jordan@gmail.com")?.absoluteString,
                       "https://myaccount.google.com/apppasswords?authuser=jordan@gmail.com")
        XCTAssertEqual(MailProvider.gmail.url(for: step, email: "")?.absoluteString,
                       "https://myaccount.google.com/apppasswords")
    }

    func testProvidersWithoutAFixedShapeAcceptAnything() {
        XCTAssertEqual(MailProvider.other.checkAppPassword("S3cret!"), .anyFormat)
        XCTAssertEqual(MailProvider.zoho.checkAppPassword("x"), .anyFormat)
    }

    func testGmailStepsTurnOnTwoStepFirst() {
        let steps = MailProvider.gmail.appPasswordSteps
        XCTAssertEqual(steps.count, 2)
        XCTAssertEqual(steps[0].url?.absoluteString, "https://myaccount.google.com/signinoptions/twosv")
        XCTAssertEqual(steps[1].url?.absoluteString, "https://myaccount.google.com/apppasswords")
    }
}
