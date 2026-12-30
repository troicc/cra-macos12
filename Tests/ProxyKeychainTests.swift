import Foundation
import Security

/// ProxyKeychain as two builds of Cra see it, which macOS takes for two programs: scripts/test-proxy-keychain.sh signs this file
/// twice, and the two take turns on a keychain of their own. Nothing may ask the person: interaction is off throughout.
struct ProxyCredentials: Equatable {
    var user: String
    var password: String
}

@main
enum ProxyKeychainTests {
    static func main() {
        let arguments = CommandLine.arguments
        SecKeychainSetUserInteractionAllowed(false)
        var keychain: SecKeychain?
        SecKeychainOpen(arguments[1], &keychain)
        SecKeychainUnlock(keychain, 4, "test", true)
        let store = ProxyKeychain(keychain: keychain)
        let account = arguments[3]
        switch arguments[2] {
        case "save":
            let status = store.save(ProxyCredentials(user: "u", password: arguments[4]), for: account)
            print(status == errSecSuccess ? "saved" : "not saved \(status)")
        case "read": print(store.read(account, asking: false).credentials?.password ?? "nothing")
        case "remove": print(store.save(nil, for: account) == errSecSuccess ? "removed" : "not removed")
        case "accounts": print(store.accounts().sorted().joined(separator: ", "))
        default: exit(2)
        }
    }
}
