import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// One-line summaries written by Apple's own model, on the device. Nothing leaves the iPhone or Mac.
/// Works on devices with Apple Intelligence turned on (iPhone 15 Pro and newer, Macs with Apple silicon,
/// on iOS / macOS 26 or later); elsewhere it quietly does nothing.
enum OnDeviceWriter {
    static let key = "onDeviceSummaries"
    /// Settings › Smart sorting › "Summaries on this device". On unless turned off.
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    static func summary(subject: String, from: String, text: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            let session = LanguageModelSession(instructions: """
            You write a one-sentence summary of an email for its reader: what it asks them to do, \
            or the one thing it tells them. Under 20 words. Plain, friendly words. \
            No greeting, no quotation marks, no mention of "the email".
            """)
            let prompt = "From: \(from)\nSubject: \(subject)\n\n\(String(text.prefix(2500)))"
            do {
                let reply = try await session.respond(to: prompt)
                let line = reply.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
                return line.isEmpty ? nil : String(line.prefix(220))
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}
