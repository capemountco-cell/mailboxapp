import SwiftUI
import MailboxCore
#if os(iOS)
import UIKit
typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
typealias PlatformTextView = UITextView
#elseif os(macOS)
import AppKit
typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
typealias PlatformTextView = NSTextView
#endif

/// The typing area of New email, with bold, italic, underline, bullets and links.
/// `text` always holds the plain words; `rich` holds the formatting (nil when there is none).
@MainActor @Observable
final class RichTextController {
    @ObservationIgnored weak var textView: PlatformTextView?
    /// Called after a change made from the toolbar (typing reports itself).
    @ObservationIgnored var onEdit: (@MainActor () -> Void)?

    var bold = false
    var italic = false
    var underline = false
    var bullet = false
    var onLink = false
    var isFocused = false
    /// The selection when the link box opened (the box takes the focus away).
    @ObservationIgnored private var savedRange: NSRange?

    static let fontSize: CGFloat = 15.5

    // MARK: Fonts and attributes

    static func font(bold: Bool, italic: Bool) -> PlatformFont {
        let base = PlatformFont.systemFont(ofSize: fontSize)
        #if os(iOS)
        var traits: UIFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        guard !traits.isEmpty, let d = base.fontDescriptor.withSymbolicTraits(traits) else { return base }
        return UIFont(descriptor: d, size: fontSize)
        #else
        var traits: NSFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.bold) }
        if italic { traits.insert(.italic) }
        guard !traits.isEmpty else { return base }
        return NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(traits), size: fontSize) ?? base
        #endif
    }

    static func traits(_ font: PlatformFont?) -> (bold: Bool, italic: Bool) {
        guard let font else { return (false, false) }
        #if os(iOS)
        let t = font.fontDescriptor.symbolicTraits
        return (t.contains(.traitBold), t.contains(.traitItalic))
        #else
        let t = font.fontDescriptor.symbolicTraits
        return (t.contains(.bold), t.contains(.italic))
        #endif
    }

    static var baseAttributes: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        return [.font: font(bold: false, italic: false), .foregroundColor: PlatformColor(Palette.ink), .paragraphStyle: p]
    }

    static func attributed(_ runs: [RichRun]) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for r in runs {
            var a = baseAttributes
            a[.font] = font(bold: r.bold, italic: r.italic)
            if r.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if let link = r.link, let safe = RichText.safeLink(link), let url = URL(string: safe) { a[.link] = url }
            out.append(NSAttributedString(string: r.text, attributes: a))
        }
        return out
    }

    /// The formatting in the text, or nil when it's all plain.
    static func runs(_ s: NSAttributedString) -> [RichRun]? {
        var runs: [RichRun] = []
        let ns = s.string as NSString
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { attrs, range, _ in
            let t = traits(attrs[.font] as? PlatformFont)
            let underline = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
            let link: String? = (attrs[.link] as? URL)?.absoluteString ?? (attrs[.link] as? String)
            runs.append(RichRun(ns.substring(with: range), bold: t.bold, italic: t.italic, underline: underline, link: link))
        }
        let merged = RichText.merged(runs)
        return RichText.hasFormatting(merged) ? merged : nil
    }

    // MARK: State

    private var storage: NSTextStorage? { textView?.textStorage }

    private var selection: NSRange {
        get {
            #if os(iOS)
            return textView?.selectedRange ?? NSRange(location: 0, length: 0)
            #else
            return textView?.selectedRange() ?? NSRange(location: 0, length: 0)
            #endif
        }
        set {
            #if os(iOS)
            textView?.selectedRange = newValue
            #else
            textView?.setSelectedRange(newValue)
            #endif
        }
    }

    private var typing: [NSAttributedString.Key: Any] {
        get { textView?.typingAttributes ?? Self.baseAttributes }
        set { textView?.typingAttributes = newValue }
    }

    /// Updates the toolbar to match the cursor or selection.
    func refresh() {
        guard let storage else { return }
        let r = selection
        let attrs: [NSAttributedString.Key: Any]
        if r.length > 0, r.location < storage.length {
            attrs = storage.attributes(at: r.location, effectiveRange: nil)
        } else {
            attrs = typing
        }
        let t = Self.traits(attrs[.font] as? PlatformFont)
        bold = t.bold
        italic = t.italic
        underline = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
        onLink = attrs[.link] != nil
        bullet = currentLine().hasPrefix(RichText.bullet)
    }

    private func currentLine() -> String {
        guard let storage else { return "" }
        let ns = storage.string as NSString
        let r = selection
        guard r.location <= ns.length else { return "" }
        return ns.substring(with: ns.paragraphRange(for: NSRange(location: r.location, length: 0)))
    }

    // MARK: Toolbar actions

    enum Style { case bold, italic, underline }

    func toggle(_ style: Style) {
        guard let storage else { return }
        let r = selection
        if r.length == 0 {
            // Nothing selected: applies to what's typed next.
            var a = typing
            let t = Self.traits(a[.font] as? PlatformFont)
            switch style {
            case .bold: a[.font] = Self.font(bold: !t.bold, italic: t.italic)
            case .italic: a[.font] = Self.font(bold: t.bold, italic: !t.italic)
            case .underline:
                if ((a[.underlineStyle] as? Int) ?? 0) != 0 { a[.underlineStyle] = nil } else { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            }
            typing = a
            refresh()
            return
        }
        // Everything selected already has it → take it off; otherwise put it on.
        var allHave = true
        storage.enumerateAttributes(in: r) { attrs, _, _ in
            let t = Self.traits(attrs[.font] as? PlatformFont)
            switch style {
            case .bold: if !t.bold { allHave = false }
            case .italic: if !t.italic { allHave = false }
            case .underline: if ((attrs[.underlineStyle] as? Int) ?? 0) == 0 { allHave = false }
            }
        }
        storage.beginEditing()
        storage.enumerateAttributes(in: r) { attrs, sub, _ in
            let t = Self.traits(attrs[.font] as? PlatformFont)
            switch style {
            case .bold: storage.addAttribute(.font, value: Self.font(bold: !allHave, italic: t.italic), range: sub)
            case .italic: storage.addAttribute(.font, value: Self.font(bold: t.bold, italic: !allHave), range: sub)
            case .underline:
                if allHave { storage.removeAttribute(.underlineStyle, range: sub) }
                else { storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: sub) }
            }
        }
        storage.endEditing()
        selection = r
        changed()
    }

    /// Puts "• " at the start of the selected lines, or takes it off when they all have it.
    func toggleBullet() {
        guard let storage else { return }
        let ns = storage.string as NSString
        let r = selection
        let para = ns.paragraphRange(for: r)
        var starts: [Int] = []
        var i = para.location
        repeat {
            starts.append(i)
            let line = ns.paragraphRange(for: NSRange(location: i, length: 0))
            i = NSMaxRange(line)
        } while i < NSMaxRange(para)
        let marker = RichText.bullet as NSString
        let allHave = starts.allSatisfy { start in
            start + marker.length <= ns.length && ns.substring(with: NSRange(location: start, length: marker.length)) == RichText.bullet
        }
        storage.beginEditing()
        var shift = 0
        for start in starts.reversed() {
            if allHave {
                storage.deleteCharacters(in: NSRange(location: start, length: marker.length))
                shift -= marker.length
            } else if !(start + marker.length <= ns.length
                        && ns.substring(with: NSRange(location: start, length: marker.length)) == RichText.bullet) {
                storage.insert(NSAttributedString(string: RichText.bullet, attributes: Self.baseAttributes), at: start)
                shift += marker.length
            }
        }
        storage.endEditing()
        let location = max(para.location, r.location + (starts.count == 1 ? shift : 0))
        selection = NSRange(location: min(location, storage.length), length: starts.count == 1 ? r.length : 0)
        changed()
    }

    /// Return on a bulleted line: the next line gets a bullet too; on an empty bulleted line, the list ends.
    /// Returns false when it handled the key itself.
    func handleReturn() -> Bool {
        guard let storage else { return true }
        let line = currentLine().trimmingCharacters(in: .newlines)
        guard line.hasPrefix(RichText.bullet) else { return true }
        let ns = storage.string as NSString
        let r = selection
        let para = ns.paragraphRange(for: NSRange(location: r.location, length: 0))
        if line == RichText.bullet || line == RichText.bullet.trimmingCharacters(in: .whitespaces) {
            storage.deleteCharacters(in: NSRange(location: para.location, length: (line as NSString).length))
            selection = NSRange(location: para.location, length: 0)
        } else {
            storage.replaceCharacters(in: r, with: NSAttributedString(string: "\n" + RichText.bullet, attributes: Self.baseAttributes))
            selection = NSRange(location: r.location + 1 + (RichText.bullet as NSString).length, length: 0)
        }
        changed()
        return false
    }

    /// Remembers the selection before the link box opens.
    func prepareLink() -> String {
        savedRange = selection
        guard let storage, let r = savedRange, r.length > 0, NSMaxRange(r) <= storage.length else { return "" }
        if let url = storage.attribute(.link, at: r.location, effectiveRange: nil) {
            return (url as? URL)?.absoluteString ?? (url as? String) ?? ""
        }
        return ""
    }

    /// Links the selected words, or adds the address as a link when nothing is selected.
    /// An empty address takes the link off.
    func setLink(_ raw: String) {
        guard let storage else { return }
        var r = savedRange ?? selection
        r.location = min(r.location, storage.length)
        r.length = min(r.length, storage.length - r.location)
        let safe = RichText.safeLink(raw).flatMap(URL.init(string:))
        storage.beginEditing()
        if r.length == 0 {
            if let safe {
                var a = Self.baseAttributes
                a[.link] = safe
                let shown = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                storage.insert(NSAttributedString(string: shown, attributes: a), at: r.location)
                r = NSRange(location: r.location + (shown as NSString).length, length: 0)
            }
        } else if let safe {
            storage.addAttribute(.link, value: safe, range: r)
        } else {
            storage.removeAttribute(.link, range: r)
        }
        storage.endEditing()
        savedRange = nil
        selection = r
        // Typing after a link carries on as plain text.
        var t = typing
        t[.link] = nil
        typing = t
        changed()
        focus()
    }

    func focus() {
        guard let textView else { return }
        #if os(iOS)
        textView.becomeFirstResponder()
        #else
        textView.window?.makeFirstResponder(textView)
        #endif
    }

    private func changed() {
        refresh()
        onEdit?()
    }
}

// MARK: - The view

#if os(iOS)
struct RichTextEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var rich: [RichRun]?
    let controller: RichTextController

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.backgroundColor = .clear
        v.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        v.textContainer.lineFragmentPadding = 0
        v.typingAttributes = RichTextController.baseAttributes
        v.linkTextAttributes = [.foregroundColor: UIColor(Palette.blue), .underlineStyle: NSUnderlineStyle.single.rawValue]
        v.allowsEditingTextAttributes = true
        v.delegate = context.coordinator
        v.attributedText = context.coordinator.initial(text: text, rich: rich)
        v.typingAttributes = RichTextController.baseAttributes
        controller.textView = v
        controller.onEdit = { [weak coordinator = context.coordinator] in coordinator?.publish() }
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.parent = self
        if v.text != text { v.attributedText = context.coordinator.initial(text: text, rich: rich) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: RichTextEditor
        init(_ parent: RichTextEditor) { self.parent = parent }

        func initial(text: String, rich: [RichRun]?) -> NSAttributedString {
            if let rich, RichText.plainText(rich) == text { return RichTextController.attributed(rich) }
            return NSAttributedString(string: text, attributes: RichTextController.baseAttributes)
        }

        func publish() {
            guard let v = parent.controller.textView else { return }
            let runs = RichTextController.runs(v.attributedText)
            if parent.text != v.text { parent.text = v.text }
            if parent.rich != runs { parent.rich = runs }
        }

        func textViewDidChange(_ textView: UITextView) { publish(); parent.controller.refresh() }
        func textViewDidChangeSelection(_ textView: UITextView) { parent.controller.refresh() }
        func textViewDidBeginEditing(_ textView: UITextView) { parent.controller.isFocused = true }
        func textViewDidEndEditing(_ textView: UITextView) { parent.controller.isFocused = false }
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n" { return parent.controller.handleReturn() }
            return true
        }
    }
}
#elseif os(macOS)
struct RichTextEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var rich: [RichRun]?
    let controller: RichTextController

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        guard let v = scroll.documentView as? NSTextView else { return scroll }
        v.drawsBackground = false
        v.isRichText = true
        v.allowsUndo = true
        v.importsGraphics = false
        v.textContainerInset = NSSize(width: 0, height: 8)
        v.textContainer?.lineFragmentPadding = 0
        v.linkTextAttributes = [.foregroundColor: NSColor(Palette.blue), .underlineStyle: NSUnderlineStyle.single.rawValue,
                                .cursor: NSCursor.pointingHand]
        v.delegate = context.coordinator
        v.textStorage?.setAttributedString(context.coordinator.initial(text: text, rich: rich))
        v.typingAttributes = RichTextController.baseAttributes
        controller.textView = v
        controller.onEdit = { [weak coordinator = context.coordinator] in coordinator?.publish() }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let v = scroll.documentView as? NSTextView else { return }
        if v.string != text { v.textStorage?.setAttributedString(context.coordinator.initial(text: text, rich: rich)) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichTextEditor
        init(_ parent: RichTextEditor) { self.parent = parent }

        func initial(text: String, rich: [RichRun]?) -> NSAttributedString {
            if let rich, RichText.plainText(rich) == text { return RichTextController.attributed(rich) }
            return NSAttributedString(string: text, attributes: RichTextController.baseAttributes)
        }

        func publish() {
            guard let v = parent.controller.textView, let storage = v.textStorage else { return }
            let runs = RichTextController.runs(storage)
            if parent.text != v.string { parent.text = v.string }
            if parent.rich != runs { parent.rich = runs }
        }

        func textDidChange(_ notification: Notification) { publish(); parent.controller.refresh() }
        func textViewDidChangeSelection(_ notification: Notification) { parent.controller.refresh() }
        func textDidBeginEditing(_ notification: Notification) { parent.controller.isFocused = true }
        func textDidEndEditing(_ notification: Notification) { parent.controller.isFocused = false }
        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            if replacementString == "\n" { return parent.controller.handleReturn() }
            return true
        }
    }
}
#endif

// MARK: - Toolbar

/// B, I, U, bullets and link. Dark and floating on iPhone while typing; a light row on the Mac.
struct FormatBar: View {
    let controller: RichTextController
    var dark: Bool
    let onLink: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            button("bold", label: "Bold", on: controller.bold, key: "b") { controller.toggle(.bold) }
            button("italic", label: "Italic", on: controller.italic, key: "i") { controller.toggle(.italic) }
            button("underline", label: "Underline", on: controller.underline, key: "u") { controller.toggle(.underline) }
            Rectangle().fill(dark ? Color.white.opacity(0.18) : Palette.hairline).frame(width: 1, height: 18).padding(.horizontal, 4)
            button("list.bullet", label: "Bulleted list", on: controller.bullet, key: nil) { controller.toggleBullet() }
            button("link", label: "Add link", on: controller.onLink, key: "k", action: onLink)
        }
        .padding(.horizontal, dark ? 4 : 0)
        .frame(height: dark ? 42 : 34)
        .background {
            if dark {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(hex: 0x1E2223))
                    .shadow(color: .black.opacity(0.22), radius: 10, y: 5)
            }
        }
    }

    @ViewBuilder
    private func button(_ symbol: String, label: String, on: Bool, key: Character?, action: @escaping () -> Void) -> some View {
        let b = Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(dark ? Color.white : Palette.ink)
                .frame(width: 36, height: 32)
                .background(on ? (dark ? Color.white.opacity(0.18) : Palette.sunk) : .clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        if let key {
            b.keyboardShortcut(KeyEquivalent(key), modifiers: .command)
        } else {
            b
        }
    }
}

/// A file added to New email: name, size and a remove button.
struct AttachmentChip: View {
    let attachment: DraftAttachment
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "paperclip").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink2)
            Text(attachment.filename).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                .lineLimit(1).truncationMode(.middle)
            Text(attachment.sizeText).font(.system(size: 12)).foregroundStyle(Palette.ink3)
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.ink2)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(attachment.filename)")
        }
        .padding(.leading, 9)
        .padding(.trailing, 3)
        .frame(height: 32)
        .background(Palette.sunk.opacity(0.6), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.hairline))
    }
}
