import Foundation
import Security

/// Stores app passwords in the system Keychain, never in files.
///
/// Mac: the app isn't signed with a paid Apple certificate, so every update looks like a different app to
/// macOS and the Keychain asked for the login password again on each launch. Passwords are kept in their own
/// Mac entry that Mailbox can read after updates without that prompt, and read only once per launch.
enum Keychain {
    #if os(macOS)
    private static let service = "co.capemount.mailbox.accounts.mac"
    /// Where passwords were kept before (read once to move them, then left alone).
    private static let oldService = "co.capemount.mailbox.accounts"
    #else
    private static let service = "co.capemount.mailbox.accounts"
    #endif

    /// Passwords already read this launch: the Keychain is asked once per account, not on every check.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: String] = [:]

    static func save(_ secret: String, for account: String) {
        write(secret, for: account, service: service)
        lock.lock(); cache[account] = secret; lock.unlock()
    }

    static func read(_ account: String) -> String? {
        lock.lock()
        if let hit = cache[account] { lock.unlock(); return hit }
        lock.unlock()
        var found = copy(account, service: service)
        #if os(macOS)
        if found == nil, let old = copy(account, service: oldService) {
            // Moved once into the entry that updates can read without asking.
            write(old, for: account, service: service)
            found = old
        }
        #endif
        if let found { lock.lock(); cache[account] = found; lock.unlock() }
        return found
    }

    static func delete(_ account: String) {
        lock.lock(); cache[account] = nil; lock.unlock()
        remove(account, service: service)
        #if os(macOS)
        remove(account, service: oldService)
        #endif
    }

    // MARK: Keychain calls

    private static func base(_ account: String, service: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func write(_ secret: String, for account: String, service: String) {
        let base = base(account, service: service)
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(secret.utf8)
        #if os(macOS)
        if let access = readableAfterUpdates() { add[kSecAttrAccess as String] = access }
        #else
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        #endif
        var status = SecItemAdd(add as CFDictionary, nil)
        #if os(macOS)
        if status != errSecSuccess && status != errSecDuplicateItem && add[kSecAttrAccess as String] != nil {
            // Kept even if the open entry can't be made: a password that asks after an update beats none.
            add[kSecAttrAccess as String] = nil
            status = SecItemAdd(add as CFDictionary, nil)
        }
        #endif
        if status == errSecDuplicateItem {
            // The old entry couldn't be deleted first: change it in place, or the old password would come back
            // on the next launch.
            let change: [String: Any] = [kSecValueData as String: Data(secret.utf8)]
            SecItemUpdate(base as CFDictionary, change as CFDictionary)
        }
    }

    private static func copy(_ account: String, service: String) -> String? {
        var query = base(account, service: service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func remove(_ account: String, service: String) {
        SecItemDelete(base(account, service: service) as CFDictionary)
    }

    #if os(macOS)
    /// An entry the next version of Mailbox can read without the "enter your login keychain password" prompt.
    /// (An app signed with a paid Developer ID certificate wouldn't need this: macOS would recognise each update.)
    private static func readableAfterUpdates() -> SecAccess? {
        var access: SecAccess?
        guard SecAccessCreate("Mailbox email account" as CFString, [] as CFArray, &access) == errSecSuccess,
              let access else { return nil }
        if let acls = SecAccessCopyMatchingACLList(access, kSecACLAuthorizationDecrypt) as? [SecACL] {
            for acl in acls {
                // No application list: reading doesn't depend on this exact copy of the app.
                SecACLSetContents(acl, nil, "Mailbox email account" as CFString, [])
            }
        }
        return access
    }
    #endif
}
