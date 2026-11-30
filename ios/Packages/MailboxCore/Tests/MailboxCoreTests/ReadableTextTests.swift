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
        guard case .footer(let footer) = b[6], let links = footer.first else { return XCTFail("links become the small footer") }
        XCTAssertEqual(links.first?.text, "Terms")
        XCTAssertEqual(links.first?.url?.absoluteString, "https://lovable.dev/terms", "tracking parameters are removed")
        XCTAssertTrue(links.contains { $0.text == "Privacy" && $0.url != nil })
        XCTAssertFalse(b.contains { if case .paragraph(let r) = $0 { return r.contains { $0.text.contains("utm_") } }; return false })
    }

    func testSmallPrintAtTheEndBecomesOneFooter() {
        let mail = """
        Hi there, your project is ready to share with the world today.

        Open it any time from your dashboard.

        Terms ( https://lovable.dev/terms ) Privacy ( https://lovable.dev/privacy )

        X ( https://x.com/lovable )

        Instagram ( https://instagram.com/lovable )

        LinkedIn ( https://linkedin.com/company/lovable )

        Lovable Labs Incorporated 1111b South Governors Ave Dover, DE USA
        """
        let b = ReadableText.blocks(from: mail)
        XCTAssertEqual(b.count, 3, "two paragraphs, then one footer")
        guard case .footer(let lines) = b[2] else { return XCTFail("footer") }
        XCTAssertEqual(lines.count, 2, "all the links on one line, then the address")
        XCTAssertEqual(lines[0].filter { $0.url != nil }.map(\.text), ["Terms", "Privacy", "X", "Instagram", "LinkedIn"])
        XCTAssertEqual(lines[1].map(\.text).joined(), "Lovable Labs Incorporated 1111b South Governors Ave Dover, DE USA")
    }

    func testOrdinaryLastParagraphIsNotAFooter() {
        let b = ReadableText.blocks(from: "Are you free on Thursday?\n\nLet me know by tonight so I can book the table.")
        XCTAssertEqual(b.count, 2)
        if case .footer = b[1] { XCTFail("a normal sentence is not small print") }
    }

    func testBareLinksShowShortAndListsStayLists() {
        let b = ReadableText.blocks(from: "See https://www.example.com/orders/123?utm_source=x for details.\n\n- First thing\n- Second thing")
        guard case .paragraph(let r) = b[0] else { return XCTFail() }
        XCTAssertEqual(r[1].text, "example.com/orders/123")
        XCTAssertEqual(r[1].url?.absoluteString, "https://www.example.com/orders/123")
        XCTAssertEqual(b[1], .list([[.init("First thing")], [.init("Second thing")]]))
    }
}
