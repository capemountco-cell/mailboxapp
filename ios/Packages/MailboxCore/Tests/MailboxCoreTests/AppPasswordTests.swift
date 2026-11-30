import XCTest
@testable import MailboxCore

final class AppPasswordTests: XCTestCase {
    func testGoogleCodeIsAcceptedWithOrWithoutSpaces() {
        XCTAssertEqual(MailProvider.gmail.checkAppPassword("abcd efgh ijkl mnop"), .looksRight)
        XCTAssertEqual(MailProvider.gmail.checkAppPassword("abcdefghijklmnop"), .looksRight)
        XCTAssertEqual(MailProvider.gmail.normalizedAppPassword("abcd efgh ijkl mnop"), "abcdefghijklmnop")
    }

    func testCapitalIForLowercaseLStillCounts() {
        XCTAssertEqual(MailProvider.gmail.checkAppPassword("abcd Ixyz efgh ijkm"), .looksRight)
        XCTAssertEqual(MailProvider.gmail.normalizedAppPassword("abcd Ixyz ABCD efgh"), "abcdlxyzabcdefgh")
    }

    func testAnythingElseIsStillAllowed() {
        for pw in ["MyDogRex2019!", "hunter2", "abcdefghijklmnopq"] {
            XCTAssertEqual(MailProvider.gmail.checkAppPassword(pw), .anyFormat, pw)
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
        // Goes through Google's account chooser so a browser signed into another account
        // (often the case on a Mac) can't open the page for the wrong one.
        XCTAssertEqual(MailProvider.gmail.url(for: step, email: " jordan@gmail.com ")?.absoluteString,
                       "https://accounts.google.com/AccountChooser?Email=jordan%40gmail.com&continue=https%3A%2F%2Fmyaccount.google.com%2Fapppasswords%3Fauthuser%3Djordan%40gmail.com")
        let twoStep = MailProvider.gmail.appPasswordSteps[0]
        let chooser = MailProvider.gmail.url(for: twoStep, email: "jordan@gmail.com")
        let parts = chooser.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        XCTAssertEqual(parts?.host, "accounts.google.com")
        XCTAssertEqual(parts?.queryItems?.first { $0.name == "Email" }?.value, "jordan@gmail.com")
        XCTAssertEqual(parts?.queryItems?.first { $0.name == "continue" }?.value,
                       "https://myaccount.google.com/signinoptions/twosv?authuser=jordan@gmail.com")
        // Other providers' links are left alone.
        if let icloud = MailProvider.icloud.appPasswordSteps.last {
            XCTAssertEqual(MailProvider.icloud.url(for: icloud, email: "jordan@icloud.com"), icloud.url)
        }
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
