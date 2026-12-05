import SwiftUI
import MailboxCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// An email's text, set for reading: comfortable line length and spacing, clear paragraphs,
/// small headings, tidy links, and one-time codes shown large with a Copy button.
struct ReadableBody: View {
    let text: String
    @State private var copied: String?

    var body: some View {
        let blocks = ReadableText.blocks(from: text)
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder private func view(for block: ReadableText.Block) -> some View {
        switch block {
        case .heading(let s):
            Text(s)
                .font(.system(size: 17, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(Palette.ink)
                .padding(.top, 6)
        case .paragraph(let runs):
            if runs.count == 1, let url = runs[0].url {
                linkButton(runs[0].text, url: url)
            } else {
                paragraph(runs)
            }
        case .list(let items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, runs in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("•").foregroundStyle(Palette.ink3)
                        paragraph(runs)
                    }
                }
            }
        case .code(let code):
            HStack(spacing: 12) {
                Text(code)
                    .font(.system(size: 26, weight: .semibold, design: .monospaced))
                    .tracking(4)
                    .foregroundStyle(Palette.ink)
                Button { copy(code) } label: {
                    Label(copied == code ? "Copied" : "Copy", systemImage: copied == code ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(copied == code ? Color.white : Palette.ink2)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(copied == code ? Palette.moneyInk : Palette.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy code \(code)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline))
        case .divider:
            Rectangle().fill(Palette.ink.opacity(0.08)).frame(height: 1)
        case .footer(let lines):
            // Small print: read-only in feel — small, quiet grey, links not underlined.
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, runs in footerLine(runs) }
            }
            .padding(.top, 14)
            .overlay(alignment: .top) { Rectangle().fill(Palette.ink.opacity(0.07)).frame(height: 1) }
            .padding(.top, 8)
        }
    }

    private func paragraph(_ runs: [ReadableText.Run]) -> some View {
        var s = AttributedString()
        for r in runs {
            var piece = AttributedString(r.text)
            if let url = r.url {
                piece.link = url
                piece.foregroundColor = Palette.blue
                piece.underlineStyle = .single
            }
            s += piece
        }
        return Text(s)
            .font(.system(size: 16))
            .lineSpacing(6)
            .tracking(0.1)
            .foregroundStyle(Color(hex: 0x1F2729))
            .tint(Palette.blue)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A link on its own line ("Reset Password", "Confirm email") shows as a button.
    private func linkButton(_ title: String, url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 6) {
                Text(title).multilineTextAlignment(.leading)
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold))
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Palette.blue, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(url.absoluteString)
        .accessibilityLabel("\(title), opens \(url.host ?? "the link")")
    }

    private func footerLine(_ runs: [ReadableText.Run]) -> some View {
        var s = AttributedString()
        for r in runs {
            var piece = AttributedString(r.text)
            if let url = r.url {
                piece.link = url
                piece.underlineStyle = .single
            }
            s += piece
        }
        return Text(s)
            .font(.system(size: 11.5))
            .lineSpacing(2)
            .foregroundStyle(Palette.ink3)
            .tint(Palette.ink3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func copy(_ code: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = code
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        #endif
        withAnimation(.snappy) { copied = code }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation(.snappy) { if copied == code { copied = nil } }
        }
    }
}
