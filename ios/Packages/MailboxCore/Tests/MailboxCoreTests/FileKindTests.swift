import XCTest
@testable import MailboxCore

final class FileKindTests: XCTestCase {
    func testByExtension() {
        XCTAssertEqual(FileKind.of(filename: "Lease_Renewal_4B.PDF"), .pdf)
        XCTAssertEqual(FileKind.of(filename: "House rules.docx"), .doc)
        XCTAssertEqual(FileKind.of(filename: "budget.xlsx"), .sheet)
        XCTAssertEqual(FileKind.of(filename: "deck.key"), .slides)
        XCTAssertEqual(FileKind.of(filename: "IMG_5659.HEIC"), .image)
        XCTAssertEqual(FileKind.of(filename: "photos.zip"), .archive)
        XCTAssertEqual(FileKind.of(filename: "invite.ics"), .invite)
    }

    func testFallsBackToMimeType() {
        XCTAssertEqual(FileKind.of(filename: "document", mimeType: "application/pdf"), .pdf)
        XCTAssertEqual(FileKind.of(filename: "scan", mimeType: "image/jpeg"), .image)
        XCTAssertEqual(FileKind.of(filename: "x", mimeType: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"), .sheet)
        XCTAssertEqual(FileKind.of(filename: "mystery.bin", mimeType: "application/octet-stream"), .other)
    }

    func testLabels() {
        XCTAssertEqual(FileKind.pdf.label, "PDF")
        XCTAssertEqual(FileKind.other.label, "FILE")
        XCTAssertEqual(AttachmentInfo(filename: "a.pdf", mimeType: "", size: 1).kind.description, "PDF document")
    }
}
