import CraCore
import Foundation
import Security

/// The user names and passwords of profiles' proxies in the login Keychain: service "Cra Proxy", account "<profile folder>
/// <host>:<port>" (ProxyCredentialStore).
///
/// macOS ties an item to the program that made it. A build of Cra that no developer signed is another program after every update:
/// it may write into the old build's item, and neither reads it without macOS asking the person nor deletes it. Saving the
/// password again ended in "already exists", which only the log said, and it was gone when Cra quit (30 Dec 2026). So a build that
/// can't read what is there makes an item of its own beside it, and keeps the old one's value the same for the way back.
struct ProxyKeychain {
    static let service = "Cra Proxy"
    /// What a removed password that isn't this build's to delete says of itself.
    private static let removed = "removed"

    /// Nil is the person's own; a test has one to itself.
    var keychain: SecKeychain?

    init(keychain: SecKeychain? = nil) { self.keychain = keychain }

    private struct Item {
        /// As it is stored: `base`, or "<base> #<something>" for a later build's.
        var account: String
        var base: String
        var changed: Date
        var isRemoved: Bool
    }

    /// The accounts something is saved for. Asks nobody.
    func accounts() -> Set<String> { Set(items().filter { !$0.isRemoved }.map(\.base)) }

    /// The latest password this build can read. With `asking`, macOS may ask the person for one an earlier build saved; what
    /// comes of that is kept as this build's own, so that it is asked once and not at every launch.
    func read(_ base: String, asking: Bool) -> (credentials: ProxyCredentials?, status: OSStatus) {
        let found = items().filter { $0.base == base && !$0.isRemoved }
        guard let newest = found.first else { return (nil, errSecItemNotFound) }
        for item in found {
            if let credentials = quietly({ value(of: item) }).credentials { return (credentials, errSecSuccess) }
        }
        guard asking else { return (nil, errSecInteractionNotAllowed) }
        let answer = value(of: newest)
        if let credentials = answer.credentials, quietly({ value(of: newest) }).credentials == nil { add(credentials, base: base, beside: found) }
        return answer
    }

    /// Nil removes it.
    @discardableResult
    func save(_ credentials: ProxyCredentials?, for base: String) -> OSStatus {
        let there = items().filter { $0.base == base }
        guard let credentials = credentials else {
            var status = errSecSuccess
            for item in there where SecItemDelete(query(item.account) as CFDictionary) != errSecSuccess {
                let empty: [String: Any] = [kSecValueData as String: Data("[]".utf8), kSecAttrComment as String: Self.removed]
                status = SecItemUpdate(query(item.account) as CFDictionary, empty as CFDictionary)
            }
            return status
        }
        let mine = there.first { item in quietly { value(of: item).status == errSecSuccess } }
        var status = errSecItemNotFound
        for item in there {
            let written = SecItemUpdate(query(item.account) as CFDictionary, contents(credentials, base: base) as CFDictionary)
            if item.account == mine?.account { status = written }
        }
        return status == errSecSuccess ? status : add(credentials, base: base, beside: there)
    }

    // MARK: Items

    @discardableResult
    private func add(_ credentials: ProxyCredentials, base: String, beside others: [Item]) -> OSStatus {
        let account = others.contains { $0.account == base } ? "\(base) #\(UUID().uuidString.prefix(8))" : base
        var new = contents(credentials, base: base)
        new[kSecClass as String] = kSecClassGenericPassword
        new[kSecAttrService as String] = Self.service
        new[kSecAttrAccount as String] = account
        if let keychain = keychain { new[kSecUseKeychain as String] = keychain }
        return SecItemAdd(new as CFDictionary, nil)
    }

    private func contents(_ credentials: ProxyCredentials, base: String) -> [String: Any] {
        let data = (try? JSONEncoder().encode([credentials.user, credentials.password])) ?? Data()
        return [kSecValueData as String: data, kSecAttrComment as String: "",
                kSecAttrLabel as String: "Cra proxy \(base.split(separator: " ").last ?? "")"]
    }

    /// Every item of the service, the latest first.
    private func items() -> [Item] {
        var list = query(nil)
        list[kSecMatchLimit as String] = kSecMatchLimitAll
        list[kSecReturnAttributes as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(list as CFDictionary, &found) == errSecSuccess, let rows = found as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard let account = row[kSecAttrAccount as String] as? String else { return nil }
            return Item(account: account, base: account.range(of: " #").map { String(account[..<$0.lowerBound]) } ?? account,
                        changed: row[kSecAttrModificationDate as String] as? Date ?? .distantPast,
                        isRemoved: row[kSecAttrComment as String] as? String == Self.removed)
        }
        .sorted { $0.changed > $1.changed }
    }

    private func value(of item: Item) -> (credentials: ProxyCredentials?, status: OSStatus) {
        var one = query(item.account)
        one[kSecMatchLimit as String] = kSecMatchLimitOne
        one[kSecReturnData as String] = true
        var data: CFTypeRef?
        let status = SecItemCopyMatching(one as CFDictionary, &data)
        guard status == errSecSuccess, let data = data as? Data, let pair = try? JSONDecoder().decode([String].self, from: data),
              pair.count == 2 else { return (nil, status) }
        return (ProxyCredentials(user: pair[0], password: pair[1]), status)
    }

    private func query(_ account: String?) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service]
        if let account = account { q[kSecAttrAccount as String] = account }
        if let keychain = keychain { q[kSecMatchSearchList as String] = [keychain] }
        return q
    }

    /// Without macOS asking the person: what it would have to ask for fails.
    private func quietly<T>(_ work: () -> T) -> T {
        var before: DarwinBoolean = true
        SecKeychainGetUserInteractionAllowed(&before)
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(before.boolValue) }
        return work()
    }
}
