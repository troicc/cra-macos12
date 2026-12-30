import Foundation

/// Who signs in to a profile's proxy (Settings ▸ Profiles ▸ Proxy), and when Cra asks for the user name and password itself.
///
/// Chrome's own prompt takes them for the session and tells nobody. A proxy set as an address alone therefore brought that prompt
/// up at every launch and again in every incognito window, and nothing said that Cra could have kept the password (30 Dec 2026).
public enum ProxySignIn {
    public enum Plan: Equatable, Sendable {
        /// There is nothing to sign in to, or the proxy is known to let everybody in.
        case none
        /// Cra hands over what is saved, before the first page.
        case give
        /// Nothing is saved, or the proxy turned that away. Cra knocks, and asks the person if the proxy wants a password.
        case ask
    }

    public static func plan(proxy: ProxySetting, saved: Bool, account: String, memory: Memory) -> Plan {
        guard case .server(let server) = proxy, server.scheme.takesCredentials else { return .none }
        if saved, !memory.turnedAway.contains(account) { return .give }
        return memory.asks[server.credentialKey] == false ? .none : .ask
    }

    /// How long new pages wait for a sign-in. With a password at hand the proxy's own question is all it takes: 5 s through a chain
    /// of two across an ocean, and a page that went ahead after 3 had the same question to wait for on its own. One that isn't there
    /// says so at once. A page that comes before Cra has a password gets Chrome's prompt, so a proxy that is known to want one is
    /// waited for, however slow, and one Cra hasn't met yet a while, once.
    public static func patience(_ plan: Plan, server: String, memory: Memory) -> TimeInterval {
        switch plan {
        case .none: return 0
        case .give: return 10
        case .ask: return memory.asks[server] == true ? 30 : 10
        }
    }

    /// What a sign-in came to.
    public enum Outcome: Int, Equatable, Sendable {
        /// The proxy took the user name and password.
        case accepted
        /// It didn't, and asked again.
        case turnedAway
        /// It let the request through without asking.
        case notAsked
        /// The proxy or the network wasn't there: nothing is known.
        case unanswered
    }

    /// What Cra has seen of the proxies, in the data folder (proxy-sign-in.json). Never a user name or a password.
    public struct Memory: Codable, Equatable, Sendable {
        /// Whether a proxy ("host:port") asks for a password. One that isn't in here hasn't been met.
        public private(set) var asks: [String: Bool] = [:]
        /// The accounts ("<profile folder> host:port") whose saved password the proxy no longer takes.
        public private(set) var turnedAway: Set<String> = []
        /// The proxies that have asked since Cra started. One that lets Cra through after that has been given a password meanwhile,
        /// in Chrome's prompt: it still asks.
        private var askedNow: Set<String> = []

        private enum CodingKeys: String, CodingKey { case asks, turnedAway }

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            asks = try c.decodeIfPresent([String: Bool].self, forKey: .asks) ?? [:]
            turnedAway = try c.decodeIfPresent(Set<String>.self, forKey: .turnedAway) ?? []
        }

        public mutating func note(_ outcome: Outcome, server: String, account: String) {
            switch outcome {
            case .accepted:
                wasAsked(by: server)
                turnedAway.remove(account)
            case .turnedAway:
                wasAsked(by: server)
                turnedAway.insert(account)
            case .notAsked:
                if !askedNow.contains(server) { asks[server] = false }
            case .unanswered: break
            }
        }

        /// The proxy asked, whatever it did before: a page got its 407, or the person was shown the question.
        public mutating func wasAsked(by server: String) {
            asks[server] = true
            askedNow.insert(server)
        }

        /// Another password was typed for the account: whether the proxy takes that one isn't known.
        public mutating func passwordChanged(account: String) { turnedAway.remove(account) }
    }

    /// What people type or paste into the two fields. Providers hand out `user:password` in one piece, and a user name has no
    /// colon in it (RFC 7617). Nil without a user name.
    public static func credentials(user: String, password: String) -> ProxyCredentials? {
        let name = user.trimmingCharacters(in: .whitespacesAndNewlines)
        if password.isEmpty, let colon = name.firstIndex(of: ":") {
            let first = String(name[..<colon]), rest = String(name[name.index(after: colon)...])
            return first.isEmpty ? nil : ProxyCredentials(user: first, password: rest)
        }
        return name.isEmpty ? nil : ProxyCredentials(user: name, password: password)
    }
}
