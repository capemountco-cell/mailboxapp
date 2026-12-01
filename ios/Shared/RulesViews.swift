import SwiftUI
import MailboxCore

/// Settings › Rules. Like BlackBerry's "E-Mail Rules": a list, run top to bottom, with how many emails each caught.
struct RulesView: View {
    @Environment(MailboxModel.self) private var model
    @State private var editing: MailRule?
    @State private var isNew = false

    var body: some View {
        List {
            Section {
                if model.rules.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No rules yet").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text("Make one here, or open any email and choose More › Make a rule.")
                            .font(.system(size: 14)).foregroundStyle(Palette.ink2)
                    }
                    .padding(.vertical, 8)
                } else {
                    ForEach(model.rules) { rule in
                        Button { isNew = false; editing = rule } label: { row(rule) }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { model.deleteRule(rule.id) } label: { Label("Delete", systemImage: "trash") }
                                Button { model.toggleRule(rule.id) } label: {
                                    Label(rule.enabled ? "Pause" : "Resume", systemImage: rule.enabled ? "pause" : "play")
                                }
                                .tint(Palette.ink2)
                            }
                            .contextMenu {
                                Button { model.toggleRule(rule.id) } label: {
                                    Label(rule.enabled ? "Pause" : "Resume", systemImage: rule.enabled ? "pause" : "play")
                                }
                                Button(role: .destructive) { model.deleteRule(rule.id) } label: { Label("Delete", systemImage: "trash") }
                            }
                    }
                    .onMove { model.moveRules(from: $0, to: $1) }
                }
            } header: {
                Text("Rules run on every new email, top to bottom. The number is how many emails each has caught.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink2)
                    .textCase(nil)
            } footer: {
                if !model.rules.isEmpty {
                    Text("Swipe a rule to pause or delete it. Press and hold to reorder.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.ink2)
                }
            }
        }
        .mailboxForm()
        .navigationTitle("Rules")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New rule") {
                    isNew = true
                    editing = MailRule(name: "")
                }
            }
        }
        .sheet(item: $editing) { rule in
            NavigationStack { RuleEditor(rule: rule, isNew: isNew) }
                .environment(model)
                .dismissOnOutsideClick()
        }
    }

    private func row(_ rule: MailRule) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(rule.enabled ? Color(hex: 0x1D8A4E) : .clear)
                .overlay(Circle().strokeBorder(rule.enabled ? .clear : Palette.ink3, lineWidth: 1.5))
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.name.isEmpty ? "Untitled rule" : rule.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(rule.enabled ? Palette.ink : Palette.ink2)
                Text(rule.enabled ? rule.summary : "Paused · \(rule.summary)")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Palette.ink2)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Text("\(rule.hits)")
                .font(.system(size: 14))
                .foregroundStyle(Palette.ink2)
                .accessibilityLabel("\(rule.hits) emails caught")
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// When… / Then… editor.
struct RuleEditor: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var rule: MailRule
    let isNew: Bool
    @State private var applyToExisting = true

    var body: some View {
        let existing = model.matchCount(rule)
        Form {
            Section {
                TextField("Name", text: $rule.name)
            }
            Section("When an email…") {
                LabeledContent("is from") {
                    TextField("Anyone", text: $rule.from)
                        .multilineTextAlignment(.trailing)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        #endif
                }
                LabeledContent("subject contains") {
                    TextField("Anything", text: $rule.subject)
                        .multilineTextAlignment(.trailing)
                }
                Picker("has an attachment", selection: $rule.attachment) {
                    Text("Doesn’t matter").tag(MailRule.Attachment.any)
                    Text("Yes").tag(MailRule.Attachment.with)
                    Text("No").tag(MailRule.Attachment.without)
                }
                Picker("arrives during", selection: $rule.during) {
                    Text("Any time").tag(String?.none)
                    Text("Any sale season").tag(String?.some("any"))
                    ForEach(SaleCalendar.seasons(for: SaleCalendar.region)) { s in
                        Text(s.title).tag(String?.some(s.id))
                    }
                }
            }
            Section("Then…") {
                Picker("Put it in", selection: $rule.place) {
                    Text("Where it lands").tag(MailRule.Place.keep)
                    Text("Inbox").tag(MailRule.Place.inbox)
                    Text("Newsletters").tag(MailRule.Place.newsletters)
                    Text("Noise").tag(MailRule.Place.noise)
                    Text("Archive").tag(MailRule.Place.archive)
                    Text("Trash").tag(MailRule.Place.trash)
                }
                Toggle("Mark as read", isOn: $rule.markRead)
                Picker("Notify me", selection: $rule.notify) {
                    Text("As usual").tag(MailRule.Notify.usual)
                    Text("Never").tag(MailRule.Notify.never)
                    Text("Always").tag(MailRule.Notify.always)
                }
                Toggle("Mark as important", isOn: $rule.important)
            }
            Section {
                Toggle("Stop other rules", isOn: $rule.stopOthers)
            } footer: {
                Text("When on, rules below this one are skipped for emails it catches.")
            }
            if existing > 0 {
                Section {
                    Toggle("Also apply to \(existing) email\(existing == 1 ? "" : "s") already here", isOn: $applyToExisting)
                }
            }
            if !isNew {
                Section {
                    Button("Delete rule", role: .destructive) {
                        model.deleteRule(rule.id)
                        dismiss()
                    }
                }
            }
        }
        .tint(Palette.ink)
        .mailboxForm()
        .navigationTitle(isNew ? "New rule" : "Edit rule")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if rule.name.trimmingCharacters(in: .whitespaces).isEmpty {
                        rule.name = rule.from.isEmpty ? (rule.subject.isEmpty ? "Rule" : rule.subject) : rule.from
                    }
                    model.saveRule(rule)
                    if applyToExisting && existing > 0 { model.applyRuleToExisting(rule) }
                    dismiss()
                }
                .fontWeight(.semibold)
                .disabled(!rule.hasCondition || !rule.hasAction)
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        .frame(width: 460, height: 560)
        #endif
    }
}

/// "Make a rule from this email" — base it on the sender, the subject or both (BlackBerry's "Base rule on…").
struct MakeRuleSheet: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let message: MailMessage
    @State private var basis: MailRule.Basis = .sender
    @State private var editing: MailRule?
    @State private var done: String?

    private var draft: MailRule { MailRule.from(message, basis: basis) }

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Make a rule from this email")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.ink)
                Text("Base it on…").font(.system(size: 14)).foregroundStyle(Palette.ink2)
            }
            VStack(spacing: 8) {
                choice(.sender, title: "The sender", detail: message.from.address)
                choice(.subject, title: "The subject", detail: "“\(message.subject)”")
                choice(.both, title: "Sender and subject", detail: "Only this kind of email from them")
            }
            Text("Quick choices").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink2)
            HStack(spacing: 8) {
                quick("To Noise") { var r = draft; r.place = .noise; r.notify = .never; return r }
                quick("Archive") { var r = draft; r.place = .archive; r.markRead = true; return r }
                quick("Silence") { var r = draft; r.notify = .never; return r }
            }
            Button { editing = draft } label: {
                Text("More options…")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let done {
                Text(done).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(20)
        .padding(.top, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppBackground())
        .sheetSize(640)
        #if os(macOS)
        .frame(width: 420)
        #endif
        .sheet(item: $editing) { rule in
            NavigationStack { RuleEditor(rule: rule, isNew: true) }
                .environment(model)
                .dismissOnOutsideClick()
                .onDisappear { dismiss() }
        }
    }

    private func choice(_ b: MailRule.Basis, title: String, detail: String) -> some View {
        let on = basis == b
        return Button { basis = b } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(detail).font(.system(size: 13.5)).lineLimit(1)
                    .foregroundStyle(on ? Color(hex: 0xC9C7CC) : Palette.ink2)
            }
            .foregroundStyle(on ? Palette.cream : Palette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(on ? Palette.ink : Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(on ? Color.clear : Palette.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func quick(_ title: String, make: @escaping () -> MailRule) -> some View {
        Button {
            let r = make()
            model.saveRule(r)
            let n = model.applyRuleToExisting(r)
            done = n > 0 ? "Saved. Applied to \(n) email\(n == 1 ? "" : "s")." : "Saved."
            Task { try? await Task.sleep(nanoseconds: 900_000_000); dismiss() }
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
