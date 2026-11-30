import XCTest
@testable import MailboxCore

final class SearchTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()
    var now: Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 12))! }
    func day(_ m: Int, _ d: Int, _ y: Int = 2026) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 10))! }

    // MARK: BODYSTRUCTURE

    func testGmailStyleBodyStructure() {
        let raw = #"* 1 FETCH (UID 7 BODYSTRUCTURE ((("TEXT" "PLAIN" ("CHARSET" "UTF-8") NIL NIL "QUOTED-PRINTABLE" 120 4 NIL NIL NIL)("TEXT" "HTML" ("CHARSET" "UTF-8") NIL NIL "QUOTED-PRINTABLE" 900 20 NIL NIL NIL) "ALTERNATIVE" ("BOUNDARY" "b1") NIL NIL)("APPLICATION" "PDF" ("NAME" "Lease-renewal-2027.pdf") "<f1>" NIL "BASE64" 549888 NIL ("ATTACHMENT" ("FILENAME" "Lease-renewal-2027.pdf")) NIL)("IMAGE" "PNG" ("NAME" "=?UTF-8?B?Zmxvb3IgcGxhbi5wbmc=?=") NIL NIL "BASE64" 40000 NIL ("INLINE" ("FILENAME" "=?UTF-8?B?Zmxvb3IgcGxhbi5wbmc=?=")) NIL) "MIXED" ("BOUNDARY" "b0") NIL NIL))"# + "\r\n"
        let msg = IMAPParse.fetch(IMAPTokenizer.tokenize(Data(raw.utf8)))
        let atts = msg?.attachments ?? []
        XCTAssertEqual(atts.map(\.filename), ["Lease-renewal-2027.pdf", "floor plan.png"])
        XCTAssertEqual(atts.first?.section, "2")
        XCTAssertEqual(atts.first?.mimeType, "application/pdf")
        XCTAssertEqual(atts.first?.size, 412416) // base64 → real size
        XCTAssertEqual(atts.first?.fileExtension, "pdf")
        XCTAssertEqual(atts.last?.section, "3")
    }

    func testPlainEmailHasNoAttachments() {
        let raw = #"* 1 FETCH (UID 8 BODYSTRUCTURE ("TEXT" "PLAIN" ("CHARSET" "us-ascii") NIL NIL "7BIT" 20 1 NIL NIL NIL))"# + "\r\n"
        XCTAssertEqual(IMAPParse.fetch(IMAPTokenizer.tokenize(Data(raw.utf8)))?.attachments.count, 0)
    }

    // MARK: Understanding descriptions

    func testUnderstandsPeopleDatesAndFiles() {
        let q = QueryParser.parse("the lease pdf Jordan sent in October", now: now, calendar: cal)
        XCTAssertEqual(q.from, ["jordan"])
        XCTAssertEqual(q.fileTypes, ["pdf"])
        XCTAssertEqual(q.keywords, ["lease"])
        XCTAssertEqual(q.dateFrom, cal.date(from: DateComponents(year: 2026, month: 10, day: 1)))
        XCTAssertEqual(q.dateTo, cal.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        XCTAssertTrue(q.chips(calendar: cal).contains("From Jordan"))
        XCTAssertTrue(q.chips(calendar: cal).contains("October 2026"))
    }

    func testRelativeDatesAndFlags() {
        let q = QueryParser.parse("unread invoices from sam with attachments last month", now: now, calendar: cal)
        XCTAssertEqual(q.from, ["sam"])
        XCTAssertEqual(q.unread, true)
        XCTAssertEqual(q.hasAttachment, true)
        XCTAssertEqual(q.keywords, ["invoices"])
        XCTAssertEqual(q.dateFrom, cal.date(from: DateComponents(year: 2026, month: 10, day: 1)))

        let r = QueryParser.parse("photos from the last 2 weeks", now: now, calendar: cal)
        XCTAssertEqual(r.fileTypes, ["image"])
        XCTAssertEqual(r.dateFrom, cal.date(byAdding: .weekOfYear, value: -2, to: cal.startOfDay(for: now)))

        let s = QueryParser.parse("flight to denver", now: now, calendar: cal)
        XCTAssertTrue(s.to.isEmpty, "a place isn't a recipient")
        XCTAssertEqual(s.keywords, ["flight", "denver"])

        let t = QueryParser.parse("what did I send to maya@studio.co", now: now, calendar: cal)
        XCTAssertEqual(t.to, ["maya@studio.co"])

        let future = QueryParser.parse("december tax documents", now: now, calendar: cal)
        XCTAssertEqual(future.dateFrom, cal.date(from: DateComponents(year: 2025, month: 12, day: 1)), "a month later than now means last year")
        XCTAssertEqual(future.fileTypes, ["document"])
    }

    func testSmartReaderJSON() {
        let json: [String: Any] = ["from": ["Jordan"], "keywords": ["lease"], "related": ["rental", "tenancy"],
                                   "dateFrom": "2026-10-01", "dateTo": "2026-10-31", "fileTypes": ["pdf"]]
        let q = SearchQuery.fromServer(json, text: "x", timeZone: cal.timeZone)
        XCTAssertEqual(q.from, ["jordan"])
        XCTAssertEqual(q.related, ["rental", "tenancy"])
        XCTAssertEqual(q.hasAttachment, true)
        XCTAssertEqual(q.dateTo, cal.date(from: DateComponents(year: 2026, month: 11, day: 1)), "end date is inclusive")
    }

    // MARK: Ranking

    func msg(_ id: String, from: String, _ name: String, _ subject: String, _ text: String, date: Date,
             attachments: [AttachmentInfo] = [], folder: MailFolder = .inbox, read: Bool = true) -> MailMessage {
        MailMessage(id: id, accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "<\(id)@x>",
                    from: EmailAddress(name: name, address: from), subject: subject, date: date, snippet: String(text.prefix(80)),
                    isRead: read, folder: folder, hasAttachments: !attachments.isEmpty,
                    attachments: attachments.isEmpty ? nil : attachments, searchText: text)
    }

    lazy var mail: [MailMessage] = [
        msg("lease", from: "jordan@reyes.com", "Jordan Reyes", "Signed copy attached", "Here is the renewal for the apartment.",
            date: day(10, 14), attachments: [AttachmentInfo(filename: "Lease-renewal-2027.pdf", mimeType: "application/pdf", size: 412_000, section: "2", encoding: "base64")]),
        msg("draft", from: "jordan@reyes.com", "Jordan Reyes", "Draft lease for your review", "Take a look when you can.", date: day(10, 9)),
        msg("photos", from: "ana@lopez.com", "Ana López", "Trip photos", "48 photos from the weekend",
            date: day(11, 20), attachments: [AttachmentInfo(filename: "IMG_2041.HEIC", mimeType: "image/heic", size: 2_000_000, section: "2")]),
        msg("invoice", from: "billing@studio.co", "Studio Billing", "Invoice #1042 for November", "Amount due $1,200 by Dec 15.",
            date: day(11, 2), attachments: [AttachmentInfo(filename: "Invoice-1042.pdf", mimeType: "application/pdf", size: 90_000, section: "2")]),
        msg("news", from: "news@daily.com", "Daily News", "Lease prices are rising", "Renters everywhere...", date: day(10, 20), folder: .noise),
        msg("junk", from: "x@spam.biz", "Prize", "Lease pdf winner", "click", date: day(10, 21), folder: .spam),
    ]

    func testFindsTheRightLeasePDF() {
        let q = QueryParser.parse("the lease pdf Jordan sent in October", now: now, calendar: cal)
        let r = SearchEngine.search(q, in: mail)
        XCTAssertEqual(r.messages.map(\.id), ["lease"], "only Jordan's October email with a PDF")
        XCTAssertEqual(r.attachments.first?.attachment.filename, "Lease-renewal-2027.pdf")
    }

    func testTyposPluralsAndSynonyms() {
        let typo = SearchEngine.search(QueryParser.parse("from jordon about lease", now: now, calendar: cal), in: mail)
        XCTAssertEqual(Set(typo.messages.map(\.id)), ["lease", "draft"], "one-letter typo in a name still finds Jordan; 'lease' matches file name and subject")
        let plural = SearchEngine.search(QueryParser.parse("invoices", now: now, calendar: cal), in: mail)
        XCTAssertEqual(plural.messages.first?.id, "invoice")
        var q = SearchQuery(); q.keywords = ["rental"]; q.related = ["lease"]
        XCTAssertTrue(SearchEngine.search(q, in: mail).messages.contains { $0.id == "lease" })
    }

    func testEveryWordMustMatch() {
        let more = mail + [
            msg("tiktokbill", from: "collection@tiktok.com", "collection", "TikTok Inc. - Statement of account",
                "TikTok statement of account for Flipagram Labs", date: day(11, 4),
                attachments: [AttachmentInfo(filename: "Statement of Account-Flipagram Labs-TikTok.xlsx", mimeType: "application/vnd.ms-excel", size: 23_000, section: "2")]),
            msg("tiktoknews", from: "taylor@tiktok.com", "Taylor from TikTok", "Your next customer can message or call",
                "New buttons for your profile", date: day(11, 20)),
            msg("otherbill", from: "billing@lovable.dev", "Lovable Labs", "Your receipt", "Invoice ILAIDVYD-0028",
                date: day(11, 3), attachments: [AttachmentInfo(filename: "Invoice-ILAIDVYD-0028.pdf", mimeType: "application/pdf", size: 40_000, section: "2")]),
        ]
        let q = QueryParser.parse("bill tied to tiktok", now: now, calendar: cal)
        XCTAssertEqual(q.keywords, ["bill", "tiktok"])
        let r = SearchEngine.search(q, in: more)
        XCTAssertEqual(r.messages.map(\.id), ["tiktokbill"], "a bill AND TikTok, not every bill or every TikTok email")
        XCTAssertFalse(r.isLoose)
        XCTAssertEqual(r.attachments.map(\.attachment.filename), ["Statement of Account-Flipagram Labs-TikTok.xlsx"])
        let none = SearchEngine.search(QueryParser.parse("bill tied to spotify", now: now, calendar: cal), in: more)
        XCTAssertTrue(none.isLoose, "nothing has both words, so it falls back and says so")
    }

    func testSpamIsLeftOutUnlessAsked() {
        let r = SearchEngine.search(QueryParser.parse("lease", now: now, calendar: cal), in: mail)
        XCTAssertFalse(r.messages.contains { $0.id == "junk" })
        XCTAssertTrue(r.messages.contains { $0.id == "news" }, "Noise is still searchable")
        let inSpam = SearchEngine.search(QueryParser.parse("lease in spam", now: now, calendar: cal), in: mail)
        XCTAssertEqual(inSpam.messages.map(\.id), ["junk"])
    }

    func testAttachmentFinderByKind() {
        let images = SearchEngine.search(QueryParser.parse("photos", now: now, calendar: cal), in: mail)
        XCTAssertEqual(images.attachments.map(\.attachment.filename), ["IMG_2041.HEIC"])
        let pdfs = SearchEngine.search(QueryParser.parse("pdf files", now: now, calendar: cal), in: mail)
        XCTAssertEqual(Set(pdfs.attachments.map(\.attachment.filename)), ["Lease-renewal-2027.pdf", "Invoice-1042.pdf"])
        XCTAssertEqual(SearchEngine.allAttachments(in: mail).count, 3)
    }

    // MARK: Asking the provider

    func testGmailQuery() {
        let q = QueryParser.parse("the lease pdf Jordan sent in October", now: now, calendar: cal)
        let g = ProviderSearch.gmailQuery(q)
        XCTAssertTrue(g.contains("from:(jordan)"))
        XCTAssertTrue(g.contains("after:2026/10/01"))
        XCTAssertTrue(g.contains("filename:pdf"))
        XCTAssertTrue(g.contains("has:attachment"))
        XCTAssertTrue(g.contains("lease"))
        let imap = ProviderSearch.imapCriteria(q)
        XCTAssertTrue(imap.contains("FROM \"jordan\""))
        XCTAssertTrue(imap.contains("SINCE 1-Oct-2026"))
    }

    func testEndToEndAttachmentAndProviderSearch() async throws {
        let pdfBytes = Data("%PDF-1.4 lease".utf8)
        let raw = """
        From: Jordan Reyes <jordan@reyes.com>
        To: me@gmail.com
        Subject: Signed copy attached
        Date: Wed, 14 Oct 2026 10:00:00 -0400
        Message-ID: <lease@reyes.com>
        Content-Type: multipart/mixed; boundary="b0"

        --b0
        Content-Type: text/plain; charset=utf-8

        Here is the renewal for the apartment.
        --b0
        Content-Type: application/pdf; name="Lease-renewal-2027.pdf"
        Content-Disposition: attachment; filename="Lease-renewal-2027.pdf"
        Content-Transfer-Encoding: base64

        \(pdfBytes.base64EncodedString())
        --b0--
        """
        let server = FakeIMAPServer()
        server.boxes["[Gmail]/All Mail"] = [.init(uid: 31, raw: raw, flags: ["\\Seen"])]
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        var roles = MailboxRoles(); roles.archive = "[Gmail]/All Mail"

        let q = QueryParser.parse("the lease pdf Jordan sent in October", now: now, calendar: cal)
        let found = try await engine.searchProvider(q, account: account, password: "app-pass", roles: roles, filter: SpamFilter(), knownIDs: [])
        XCTAssertEqual(found.count, 1)
        XCTAssertTrue(server.commands.contains { $0.contains("X-GM-RAW") && $0.contains("filename:pdf") })
        let m = try XCTUnwrap(found.first)
        XCTAssertEqual(m.attachments?.first?.filename, "Lease-renewal-2027.pdf")
        XCTAssertEqual(m.searchText?.contains("renewal for the apartment"), true)

        let bytes = try await engine.download(m.attachments![0], of: m, account: account, password: "app-pass")
        XCTAssertEqual(bytes, pdfBytes)
    }
}
