import XCTest
@testable import MailboxCore

final class SettingsSyncAccountsTests: XCTestCase {
    func testAccountsTravelWithoutPasswordsAndOldSettingsStillRead() {
        let account = MailAccount(provider: .gmail, email: "second@gmail.com", displayName: "Second")
        let s = SyncedSettings(updatedAt: Date(timeIntervalSince1970: 1_800_000_000), rules: [],
                               senderLists: SenderLists(), accounts: [account])
        let back = SyncedSettings.from(body: s.messageBody())
        XCTAssertEqual(back?.accounts?.map(\.email), ["second@gmail.com"])
        XCTAssertFalse(s.messageBody().lowercased().contains("password\":"))

        let old = SyncedSettings(updatedAt: Date(timeIntervalSince1970: 1_800_000_000), rules: [], senderLists: SenderLists())
        XCTAssertNil(SyncedSettings.from(body: old.messageBody())?.accounts)
    }
}
