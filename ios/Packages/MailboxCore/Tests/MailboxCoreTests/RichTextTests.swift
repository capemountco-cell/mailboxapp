import XCTest
@testable import MailboxCore

final class RichTextTests: XCTestCase {
    func testFormattingBecomesTags() {
        let runs = [RichRun("Hi "), RichRun("Maya", bold: true), RichRun(", see "), RichRun("this", italic: true, underline: true, link: "example.com")]
        let html = RichText.html(runs)
        XCTAssertTrue(html.contains("Hi <b>Maya</b>, see <a href=\"https://example.com\"><i><u>this</u></i></a>"), html)
        XCTAssertTrue(RichText.hasFormatting(runs))
        XCTAssertFalse(RichText.hasFormatting([RichRun("plain")]))
    }

    func testEscapingAndUnsafeLinks() {
        let html = RichText.html([RichRun("<script>&", link: "javascript:alert(1)")])
        XCTAssertTrue(html.contains("&lt;script&gt;&amp;"))
        XCTAssertFalse(html.contains("javascript"))
        XCTAssertEqual(RichText.safeLink("a@b.com"), "mailto:a@b.com")
    }

    func testBulletsBecomeAList() {
        let html = RichText.html([RichRun("Notes:\n• one\n• "), RichRun("two", bold: true), RichRun("\nThanks")])
        XCTAssertTrue(html.contains("Notes:<ul style=\"margin:0 0 0 1.2em;padding:0\"><li>one</li><li><b>two</b></li></ul>Thanks"), html)
    }

    func testDraftHTMLKeepsQuotedEmail() {
        var d = Draft(body: "Hello\n\nOn Mon, A <a@b.c> wrote:\n> hi")
        XCTAssertNil(d.html)
        d.rich = [RichRun("Hello", bold: true)]
        let html = d.html ?? ""
        XCTAssertTrue(html.contains("<b>Hello</b><br><br>On Mon, A &lt;a@b.c&gt; wrote:<br>&gt; hi"), html)
    }

    func testMergedJoinsSameFormatting() {
        XCTAssertEqual(RichText.merged([RichRun("a"), RichRun("b"), RichRun("c", bold: true), RichRun("")]),
                       [RichRun("ab"), RichRun("c", bold: true)])
    }
}

final class ComposerPartsTests: XCTestCase {
    let me = EmailAddress(name: "", address: "me@x.com")

    func testPlainStaysSinglePart() {
        let text = String(decoding: MessageComposer.build(OutgoingMessage(from: me, to: [me], subject: "s", body: "hi")).data, as: UTF8.self)
        XCTAssertTrue(text.contains("Content-Type: text/plain"))
        XCTAssertFalse(text.contains("multipart"))
    }

    func testHTMLAndAttachment() {
        let m = OutgoingMessage(from: me, to: [me], subject: "s", body: "hi", html: "<b>hi</b>",
                                attachments: [OutgoingAttachment(filename: "résumé.pdf", mimeType: "application/pdf", data: Data("PDF".utf8))])
        let text = String(decoding: MessageComposer.build(m).data, as: UTF8.self)
        let headers = text.components(separatedBy: "\r\n\r\n")[0]
        XCTAssertTrue(headers.contains("Content-Type: multipart/mixed; boundary=\"mix-"), headers)
        XCTAssertTrue(text.contains("multipart/alternative"))
        XCTAssertTrue(text.contains("Content-Type: text/html; charset=utf-8"))
        XCTAssertTrue(text.contains("<b>hi</b>"))
        XCTAssertTrue(text.contains("Content-Disposition: attachment; filename*=utf-8''r%C3%A9sum%C3%A9.pdf"), text)
        XCTAssertTrue(text.contains("Content-Type: application/pdf; name*=utf-8''r%C3%A9sum%C3%A9.pdf"))
        XCTAssertTrue(text.contains(Data("PDF".utf8).base64EncodedString()))
        XCTAssertTrue(text.hasSuffix("--\r\n"))
    }

    func testAttachmentOnlyHasNoAlternative() {
        let m = OutgoingMessage(from: me, to: [me], subject: "s", body: "hi",
                                attachments: [OutgoingAttachment(filename: "a.txt", mimeType: "", data: Data("x".utf8))])
        let text = String(decoding: MessageComposer.build(m).data, as: UTF8.self)
        XCTAssertFalse(text.contains("alternative"))
        XCTAssertTrue(text.contains("Content-Type: application/octet-stream; name=\"a.txt\""))
    }

    func testDraftStoreKeepsFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = DraftStore(directory: dir)
        var d = Draft(to: "a@b.com", body: "hi")
        let a = try XCTUnwrap(store.addAttachment(Data("file".utf8), filename: "f.txt", mimeType: "text/plain", to: d.id))
        d.attachments = [a]
        store.save(d)
        XCTAssertEqual(store.load(d.id)?.attachments, [a])
        XCTAssertEqual(store.outgoingAttachments(for: d).first?.data, Data("file".utf8))
        XCTAssertEqual(store.all().count, 1)
        store.delete(d.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.filesDirectory(for: d.id).path))
    }
}
