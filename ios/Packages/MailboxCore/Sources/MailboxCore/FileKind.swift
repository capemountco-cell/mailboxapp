import Foundation

/// What kind of document an attachment is, for the small labelled tile (PDF, DOC, XLS…).
public enum FileKind: String, Sendable, CaseIterable {
    case pdf, doc, sheet, slides, image, archive, invite, audio, video, other

    /// The short label written on the tile.
    public var label: String {
        switch self {
        case .pdf: return "PDF"
        case .doc: return "DOC"
        case .sheet: return "XLS"
        case .slides: return "PPT"
        case .image: return "IMG"
        case .archive: return "ZIP"
        case .invite: return "ICS"
        case .audio: return "AUD"
        case .video: return "VID"
        case .other: return "FILE"
        }
    }

    /// Plain words for under the file name ("PDF document").
    public var description: String {
        switch self {
        case .pdf: return "PDF document"
        case .doc: return "Document"
        case .sheet: return "Spreadsheet"
        case .slides: return "Presentation"
        case .image: return "Image"
        case .archive: return "Compressed file"
        case .invite: return "Calendar invite"
        case .audio: return "Audio"
        case .video: return "Video"
        case .other: return "File"
        }
    }

    public static func of(filename: String, mimeType: String = "") -> FileKind {
        let ext = filename.lastIndex(of: ".").map { String(filename[filename.index(after: $0)...]).lowercased() } ?? ""
        switch ext {
        case "pdf": return .pdf
        case "doc", "docx", "pages", "rtf", "txt", "odt", "md": return .doc
        case "xls", "xlsx", "csv", "numbers", "ods", "tsv": return .sheet
        case "ppt", "pptx", "key", "odp": return .slides
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp", "svg": return .image
        case "zip", "rar", "7z", "gz", "tar", "tgz": return .archive
        case "ics", "vcs": return .invite
        case "mp3", "m4a", "wav", "aac", "flac", "ogg": return .audio
        case "mp4", "mov", "m4v", "avi", "webm", "mkv": return .video
        default: break
        }
        let mime = mimeType.lowercased()
        if mime == "application/pdf" { return .pdf }
        if mime.hasPrefix("image/") { return .image }
        if mime.hasPrefix("audio/") { return .audio }
        if mime.hasPrefix("video/") { return .video }
        if mime == "text/calendar" { return .invite }
        if mime.contains("spreadsheet") || mime.contains("excel") || mime == "text/csv" { return .sheet }
        if mime.contains("presentation") || mime.contains("powerpoint") { return .slides }
        if mime.contains("wordprocessing") || mime.contains("msword") || mime == "text/plain" { return .doc }
        if mime.contains("zip") || mime.contains("compressed") { return .archive }
        return .other
    }
}

extension AttachmentInfo {
    public var kind: FileKind { FileKind.of(filename: filename, mimeType: mimeType) }
}
