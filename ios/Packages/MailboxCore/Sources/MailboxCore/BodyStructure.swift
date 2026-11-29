import Foundation

/// Reads IMAP BODYSTRUCTURE so we know every attachment's name, type, size and part number
/// without downloading the files.
public enum BodyStructure {
    public static func attachments(_ value: IMAPValue) -> [AttachmentInfo] {
        var out: [AttachmentInfo] = []
        walk(value, section: "", isRoot: true, into: &out)
        return out
    }

    private static func walk(_ value: IMAPValue, section: String, isRoot: Bool, into out: inout [AttachmentInfo]) {
        guard let items = value.list, !items.isEmpty else { return }
        if items.first?.list != nil {
            // Multipart: children are the leading lists, numbered 1, 2, 3...
            var index = 0
            for item in items {
                guard item.list != nil else { break }
                index += 1
                let child = section.isEmpty ? "\(index)" : "\(section).\(index)"
                walk(item, section: child, isRoot: false, into: &out)
            }
            return
        }
        // Single part.
        let partSection = section.isEmpty ? "1" : section
        let type = (items[0].text ?? "application").lowercased()
        let subtype = (items.count > 1 ? items[1].text ?? "octet-stream" : "octet-stream").lowercased()
        let params = items.count > 2 ? keyValues(items[2]) : [:]
        let encoding = items.count > 5 ? items[5].text?.lowercased() : nil
        let size = items.count > 6 ? Int(items[6].text ?? "") ?? 0 : 0

        // A forwarded email (message/rfc822) carries its own structure; look inside it too.
        if type == "message" && subtype == "rfc822", items.count > 8, items[8].list != nil {
            walk(items[8], section: partSection, isRoot: false, into: &out)
        }

        var dispositionType = ""
        var dispositionParams: [String: String] = [:]
        for item in items.dropFirst(7) {
            guard let l = item.list, l.count >= 1, let kind = l[0].text?.uppercased(),
                  kind == "ATTACHMENT" || kind == "INLINE" else { continue }
            dispositionType = kind
            if l.count > 1 { dispositionParams = keyValues(l[1]) }
            break
        }
        let rawName = dispositionParams["filename"] ?? dispositionParams["filename*"] ?? params["name"] ?? params["name*"]
        let isBodyText = (type == "text" && (subtype == "plain" || subtype == "html")) && rawName == nil
        let isAttachment = dispositionType == "ATTACHMENT" || (rawName != nil && !isBodyText)
            || (!isBodyText && type != "multipart" && type != "message" && !isRoot && dispositionType != "INLINE" && type != "text")
        guard isAttachment, !(type == "message" && subtype == "rfc822" && rawName == nil) else { return }
        let name = rawName.map(decodeName) ?? "Attachment.\(subtype)"
        out.append(AttachmentInfo(filename: name, mimeType: "\(type)/\(subtype)", size: estimatedSize(size, encoding: encoding),
                                  section: partSection, encoding: encoding))
    }

    private static func keyValues(_ value: IMAPValue) -> [String: String] {
        guard let l = value.list else { return [:] }
        var out: [String: String] = [:]
        var i = 0
        while i + 1 < l.count {
            if let k = l[i].text?.lowercased(), let v = l[i + 1].text { out[k] = v }
            i += 2
        }
        return out
    }

    private static func decodeName(_ raw: String) -> String {
        // RFC 2231 (utf-8''name) and RFC 2047 (=?utf-8?...?=) forms.
        if let quote = raw.range(of: "''") {
            let encoded = String(raw[quote.upperBound...])
            return encoded.removingPercentEncoding ?? encoded
        }
        return EncodedWord.decode(raw)
    }

    /// Base64 makes parts about a third bigger on the wire; report the real file size.
    private static func estimatedSize(_ size: Int, encoding: String?) -> Int {
        encoding == "base64" ? size * 3 / 4 : size
    }

    /// Decodes a downloaded part into the file's bytes.
    public static func decode(_ data: Data, encoding: String?) -> Data {
        switch (encoding ?? "").lowercased() {
        case "base64": return TransferEncoding.decodeBase64(String(decoding: data, as: UTF8.self))
        case "quoted-printable": return TransferEncoding.decodeQuotedPrintable(String(decoding: data, as: UTF8.self))
        default: return data
        }
    }
}
