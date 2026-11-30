import XCTest
@testable import MailboxCore

final class ReadableTextTests: XCTestCase {
    let lovable = """
    Your code is 518495. It expires in 10 minutes.

    Lovable Logo ( https://lovable.dev/?utm_campaign=93&utm_content=93&utm_medium=lifecycle&utm_source=cio )

    ***************
    Verify it's you
    ***************

    Enter this code to confirm it's you and continue. If you didn't request it,
    you can safely ignore this email.

    Verification code

    518495

    This code expires in 10 minutes.

    Terms ( https://lovable.dev/terms?utm_source=cio ) | Privacy ( https://lovable.dev/privacy?utm_source=cio )
    """

    func testCleansAPlainTextEmail() {
        let b = ReadableText.blocks(from: lovable)
        XCTAssertEqual(b[0], .paragraph([.init("Your code is 518495. It expires in 10 minutes.")]))
        XCTAssertEqual(b[1], .heading("Verify it's you"), "the logo line is dropped and the asterisk rows become a heading")
        XCTAssertEqual(b[2], .paragraph([.init("Enter this code to confirm it's you and continue. If you didn't request it, you can safely ignore this email.")]),
                       "a sentence wrapped across two lines is joined")
        XCTAssertEqual(b[3], .heading("Verification code"))
        XCTAssertEqual(b[4], .code("518495"))
        XCTAssertEqual(b[5], .paragraph([.init("This code expires in 10 minutes.")]))
        guard case .paragraph(let links) = b[6] else { return XCTFail("links paragraph") }
        XCTAssertEqual(links.first?.text, "Terms")
        XCTAssertEqual(links.first?.url?.absoluteString, "https://lovable.dev/terms", "tracking parameters are removed")
        XCTAssertTrue(links.contains { $0.text == "Privacy" && $0.url != nil })
        XCTAssertFalse(b.contains { if case .paragraph(let r) = $0 { return r.contains { $0.text.contains("utm_") } }; return false })
    }

    func testBareLinksShowShortAndListsStayLists() {
        let b = ReadableText.blocks(from: "See https://www.example.com/orders/123?utm_source=x for details.\n\n- First thing\n- Second thing")
        guard case .paragraph(let r) = b[0] else { return XCTFail() }
        XCTAssertEqual(r[1].text, "example.com/orders/123")
        XCTAssertEqual(r[1].url?.absoluteString, "https://www.example.com/orders/123")
        XCTAssertEqual(b[1], .list([[.init("First thing")], [.init("Second thing")]]))
    }
}
