import XCTest
@testable import MailboxCore

final class MIMETests: XCTestCase {
    func testEncodedWordsBase64AndQ() {
        XCTAssertEqual(EncodedWord.decode("=?UTF-8?B?Q2Fmw6kgdGltZQ==?="), "Café time")
        XCTAssertEqual(EncodedWord.decode("=?iso-8859-1?Q?Caf=E9_ouvert?="), "Café ouvert")
        XCTAssertEqual(EncodedWord.decode("Re: =?UTF-8?Q?Hi?= =?UTF-8?Q?_there?="), "Re: Hi there")
        XCTAssertEqual(EncodedWord.decode("Plain subject"), "Plain subject")
    }

    func testHeaderUnfoldingAndLookup() {
        let h = MailHeaders(parsing: "Subject: A long\r\n  folded subject\r\nFrom: a@b.com\r\nReceived: one\r\nReceived: two\r\n\r\nbody")
        XCTAssertEqual(h["subject"], "A long folded subject")
        XCTAssertEqual(h.all("received"), ["one", "two"])
    }

    func testAddressParsing() {
        let list = AddressParser.parseList("\"Doe, Jane\" <jane@example.com>, bob@example.org, =?UTF-8?B?Sm9zw6k=?= <jose@x.es>")
        XCTAssertEqual(list.count, 3)
        XCTAssertEqual(list[0].name, "Doe, Jane")
        XCTAssertEqual(list[0].address, "jane@example.com")
        XCTAssertEqual(list[1].displayName, "bob")
        XCTAssertEqual(list[2].name, "José")
        XCTAssertEqual(list[0].initials, "DJ")
        XCTAssertEqual(list[2].domain, "x.es")
    }

    func testDates() {
        let d = MailDate.parse("Fri, 17 Jul 2026 09:44:25 +0000 (UTC)")
        XCTAssertNotNil(d)
        XCTAssertEqual(d?.timeIntervalSince1970, 1784281465)
        XCTAssertNotNil(MailDate.parse("17 Jul 2026 09:44:25 GMT"))
        XCTAssertNotNil(MailDate.parse("17-Jul-2026 02:44:25 -0700"))
        XCTAssertNil(MailDate.parse("not a date"))
    }

    func testQuotedPrintableRoundTrip() {
        let text = "Héllo = world, this line is quite long and should be wrapped because quoted printable lines max out at seventy six characters."
        let encoded = TransferEncoding.encodeQuotedPrintable(text)
        XCTAssertTrue(encoded.split(separator: "\r\n").allSatisfy { $0.count <= 76 })
        let decoded = String(decoding: TransferEncoding.decodeQuotedPrintable(encoded), as: UTF8.self)
        XCTAssertEqual(decoded, text)
    }

    func testMultipartAlternativePrefersPlainAndListsAttachments() {
        let raw = """
        From: a@b.com
        Content-Type: multipart/mixed; boundary="outer"

        --outer
        Content-Type: multipart/alternative; boundary="inner"

        --inner
        Content-Type: text/plain; charset=utf-8
        Content-Transfer-Encoding: quoted-printable

        Hello there=2C friend.
        --inner
        Content-Type: text/html; charset=utf-8

        <p>Hello there, <b>friend</b>.</p>
        --inner--
        --outer
        Content-Type: application/pdf; name="invoice.pdf"
        Content-Disposition: attachment; filename="invoice.pdf"
        Content-Transfer-Encoding: base64

        JVBERi0xLjQK
        --outer--
        """
        let body = MIMEParser.extractBody(from: raw)
        XCTAssertEqual(body.plainText, "Hello there, friend.")
        XCTAssertEqual(body.html?.contains("<b>friend</b>"), true)
        XCTAssertEqual(body.attachments.first?.filename, "invoice.pdf")
        XCTAssertEqual(body.attachments.first?.size, 9)
    }

    func testHTMLOnlyBecomesReadableText() {
        let html = "<html><head><style>p{color:red}</style></head><body><h1>Sale</h1><p>Save&nbsp;50% &amp; more&#33;</p><ul><li>One</li><li>Two</li></ul></body></html>"
        let text = HTMLText.toPlainText(html)
        XCTAssertFalse(text.contains("color"))
        XCTAssertTrue(text.contains("Save 50% & more!"))
        XCTAssertTrue(text.contains("• One"))
    }

    func testBase64BodyWithLatin1Charset() {
        let raw = "Content-Type: text/plain; charset=iso-8859-1\nContent-Transfer-Encoding: base64\n\n" + Data([0x43, 0x61, 0x66, 0xE9]).base64EncodedString()
        XCTAssertEqual(MIMEParser.extractBody(from: raw).plainText, "Café")
    }

    func testSnippetSkipsQuotesAndCollapses() {
        XCTAssertEqual(MIMEParser.makeSnippet("Hi Sam,\n\n> old quoted text\nSee you   soon!"), "Hi Sam, See you soon!")
        XCTAssertTrue(MIMEParser.makeSnippet(String(repeating: "word ", count: 100), limit: 20).hasSuffix("…"))
    }

    func testRFC2231Filename() {
        let v = HeaderValue("attachment; filename*=utf-8''r%C3%A9sum%C3%A9.pdf")
        XCTAssertEqual(v.params["filename"], "résumé.pdf")
    }

    // A PDF in a mixed email must keep its part number, or it can't be downloaded on its own.
    func testAttachmentsKeepTheirPartNumbers() {
        let pdf = Data("%PDF-1.4 hello".utf8).base64EncodedString()
        let raw = """
        From: a@b.com\r
        Subject: Rooms\r
        Content-Type: multipart/mixed; boundary="X"\r
        \r
        --X\r
        Content-Type: multipart/alternative; boundary="Y"\r
        \r
        --Y\r
        Content-Type: text/plain\r
        \r
        Hi there\r
        --Y\r
        Content-Type: text/html\r
        \r
        <p>Hi there</p>\r
        --Y--\r
        --X\r
        Content-Type: application/pdf; name="CCAuth_and_RoomList.pdf"\r
        Content-Disposition: attachment; filename="CCAuth_and_RoomList.pdf"\r
        Content-Transfer-Encoding: base64\r
        \r
        \(pdf)\r
        --X--\r
        """
        let body = MIMEParser.extractBody(from: raw)
        XCTAssertEqual(body.plainText, "Hi there")
        XCTAssertEqual(body.attachments.count, 1)
        XCTAssertEqual(body.attachments.first?.section, "2")
        XCTAssertEqual(body.attachments.first?.encoding, "base64")
        let data = MIMEParser.attachmentData(body.attachments[0], in: raw)
        XCTAssertEqual(data.map { String(decoding: $0, as: UTF8.self) }, "%PDF-1.4 hello")
        // Found by name too, when the part number isn't known.
        var noSection = body.attachments[0]
        noSection.section = nil
        XCTAssertEqual(MIMEParser.attachmentData(noSection, in: raw)?.count, 14)
    }

    func testSinglePartAttachmentIsPartOne() {
        let raw = "Content-Type: application/pdf; name=\"a.pdf\"\nContent-Transfer-Encoding: base64\n\n\(Data("abc".utf8).base64EncodedString())\n"
        XCTAssertEqual(MIMEParser.extractBody(from: raw).attachments.first?.section, "1")
    }
}
