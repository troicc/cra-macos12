import CraCore
import Foundation
import Testing

/// A proxy that wants a user name and password (Settings ▸ Profiles ▸ Proxy, not in Arc): Cra asks once and keeps them, where
/// Chrome's prompt came back at every launch and in every incognito window.
struct ProxySignInTests {
    private let http = ProxySetting.server(ProxyServer(scheme: .http, host: "Proxy.Example", port: 7277))
    private let key = "proxy.example:7277"
    private let account = "Default proxy.example:7277"

    private func plan(_ proxy: ProxySetting? = nil, saved: Bool = false, _ memory: ProxySignIn.Memory = .init()) -> ProxySignIn.Plan {
        ProxySignIn.plan(proxy: proxy ?? http, saved: saved, account: account, memory: memory)
    }

    private func memory(_ outcomes: ProxySignIn.Outcome...) -> ProxySignIn.Memory {
        var m = ProxySignIn.Memory()
        for o in outcomes { m.note(o, server: key, account: account) }
        return m
    }

    /// The report: an address without a password. Nothing happened before the first page, so Chrome asked, each time.
    @Test func aProxyWithoutASavedPasswordIsKnockedAt() {
        #expect(plan() == .ask)
        #expect(plan(nil, saved: true) == .give)
        #expect(plan(nil, memory(.accepted)) == .ask)
    }

    @Test func nothingToSignInTo() {
        #expect(plan(.system) == .none && plan(.direct) == .none && plan(.other("PAC script")) == .none)
        // Chromium can't sign in to SOCKS.
        #expect(plan(.server(ProxyServer(scheme: .socks5, host: "proxy.example", port: 7277))) == .none)
        #expect(plan(.server(ProxyServer(scheme: .https, host: "proxy.example", port: 443))) == .ask)
    }

    /// A proxy on this Mac (Clash, Surge) lets everybody in: it is knocked at once, and pages never wait for it again.
    @Test func aProxyThatLetsEverybodyInIsLeftAlone() {
        #expect(plan(nil, memory(.notAsked)) == .none)
        // Not there is not the same as not asking.
        #expect(plan(nil, memory(.unanswered)) == .ask)
        // It changed its mind: a page met its 407.
        var m = memory(.notAsked)
        m.wasAsked(by: key)
        #expect(plan(nil, m) == .ask)
    }

    /// Not Now, and the password typed into Chrome's prompt: Chromium sends it along then, and the proxy has no reason to ask Cra.
    /// Taken for a proxy that lets everybody in, it brought Chrome's prompt back at the next launch.
    @Test func aProxyThatAskedOnceIsNotOpenBecauseItLetsCraThrough() throws {
        var m = memory(.unanswered)
        m.wasAsked(by: key)
        m.note(.notAsked, server: key, account: account)
        #expect(plan(nil, m) == .ask)
        // At the next launch it says so again, or it doesn't ask any more.
        var next = try JSONDecoder().decode(ProxySignIn.Memory.self, from: JSONEncoder().encode(m))
        #expect(next.asks == [key: true])
        next.note(.notAsked, server: key, account: account)
        #expect(plan(nil, next) == .none)
    }

    /// A provider's new password: the saved one is turned away, and handing it over again would bring Chrome's prompt each time.
    @Test func aPasswordTurnedAwayIsAskedForAgain() {
        var m = memory(.accepted, .turnedAway)
        #expect(plan(nil, saved: true, m) == .ask)
        m.passwordChanged(account: account)
        #expect(plan(nil, saved: true, m) == .give)
        #expect(plan(nil, saved: true, memory(.turnedAway, .accepted)) == .give)
        // Another profile's password for the same proxy is its own matter.
        #expect(ProxySignIn.plan(proxy: http, saved: true, account: "Profile A \(key)", memory: memory(.turnedAway)) == .give)
    }

    @Test func pagesWaitAsLongAsTheAnswerIsWorth() {
        #expect(ProxySignIn.patience(.none, server: key, memory: .init()) == 0)
        // Longer than the slowest proxy seen took to ask (5 s).
        #expect(ProxySignIn.patience(.give, server: key, memory: .init()) == 10)
        #expect(ProxySignIn.patience(.ask, server: key, memory: .init()) == 10)
        #expect(ProxySignIn.patience(.ask, server: key, memory: memory(.accepted)) == 30)
    }

    /// The file outlives versions of Cra, and it names proxies, never who signs in.
    @Test func keepsWhatItSawAndNoSecrets() throws {
        let m = memory(.accepted, .turnedAway)
        let data = try JSONEncoder().encode(m)
        let back = try JSONDecoder().decode(ProxySignIn.Memory.self, from: data)
        #expect(back.asks == m.asks && back.turnedAway == m.turnedAway)
        #expect(try JSONDecoder().decode(ProxySignIn.Memory.self, from: Data("{}".utf8)) == ProxySignIn.Memory())
        #expect(try JSONDecoder().decode(ProxySignIn.Memory.self, from: Data(#"{"asks":{"a:1":true},"later":1}"#.utf8)).asks == ["a:1": true])
    }

    @Test func takesWhatProvidersHandOut() {
        #expect(ProxySignIn.credentials(user: " abc ", password: "p w") == ProxyCredentials(user: "abc", password: "p w"))
        #expect(ProxySignIn.credentials(user: "abc:s3:cret", password: "") == ProxyCredentials(user: "abc", password: "s3:cret"))
        #expect(ProxySignIn.credentials(user: "abc", password: "") == ProxyCredentials(user: "abc", password: ""))
        #expect(ProxySignIn.credentials(user: "  ", password: "x") == nil)
        #expect(ProxySignIn.credentials(user: ":x", password: "") == nil)
    }
}
