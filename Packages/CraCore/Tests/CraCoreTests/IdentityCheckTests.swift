import CraCore
import Foundation
import Testing

/// Settings ▸ Privacy ▸ "Privacy check" (not in Arc): each row's verdict and the one switch it offers.
struct IdentityCheckTests {
    private static let http = ProxySetting.server(ProxyServer(scheme: .http, host: "203.0.113.7", port: 8080))
    private static let tokyo = ExitIPInfo(ip: "203.0.113.7", countryCode: "JP", region: "Tokyo", city: "Tokyo", organization: "AS64500 Example",
                                          timeZone: "Asia/Tokyo")

    /// A profile behind an HTTP proxy in Tokyo, everything matched.
    private func matched() -> IdentityCheck.Facts {
        IdentityCheck.Facts(exit: Self.tokyo, proxy: Self.http, pageTimeZone: "Asia/Tokyo", languages: ["ja", "en-US", "en"],
                            webRTCPolicy: WebRTCIPHandling.proxiedOnly, secureDNS: SecureDNS(mode: "automatic", templates: ""))
    }

    private func row(_ kind: IdentityCheck.Row.Kind, _ facts: IdentityCheck.Facts) throws -> IdentityCheck.Row {
        try #require(IdentityCheck.rows(facts).first { $0.kind == kind })
    }

    @Test func everyThingHasARowAndAMatchedProfileFits() throws {
        let rows = IdentityCheck.rows(matched())
        #expect(rows.map(\.kind) == IdentityCheck.Row.Kind.allCases)
        #expect(rows.allSatisfy { $0.verdict == .fits && $0.fix == nil })
        #expect(rows.allSatisfy { !$0.title.isEmpty && !$0.value.isEmpty && !$0.detail.isEmpty })
        #expect(IdentityCheck.summary(rows) == "Everything fits together.")
        let address = try row(.address, matched())
        #expect(address.value == "🇯🇵 203.0.113.7" && address.detail == "Tokyo, Japan · AS64500 Example")
    }

    @Test func saysWhenNothingAnswered() throws {
        var f = matched()
        f.exit = nil
        #expect(try row(.address, f).verdict == .unknown)
        #expect(try row(.address, f).detail.contains("proxy"))
        #expect(try row(.proxy, f).verdict == .unknown)
        #expect(try row(.timeZone, f).verdict == .unknown)
        #expect(try row(.language, f).verdict == .unknown)
        // What Chromium holds is known either way.
        #expect(try row(.webRTC, f).verdict == .fits)
        #expect(IdentityCheck.summary(IdentityCheck.rows(f)) == "No answer from the lookup service.")
        f.proxy = .direct
        #expect(try !row(.address, f).detail.contains("proxy"))
        // An address without a country (ipify answers with nothing else).
        f.exit = ExitIPInfo(ip: "203.0.113.7")
        #expect(try row(.address, f).verdict == .fits)
        #expect(try row(.timeZone, f).verdict == .unknown)
        #expect(try row(.language, f).verdict == .unknown)
    }

    @Test func saysWhoCarriesThePages() throws {
        var f = matched()
        // An extension's exceptions: those sites see this Mac.
        f.bypassed = ["a.example", "b.example", "c.example", "d.example"]
        #expect(try row(.proxy, f).verdict == .mismatch)
        #expect(try row(.proxy, f).detail.contains("a.example, b.example, c.example…"))
        f = matched()
        f.proxy = .other("PAC script")
        #expect(try row(.proxy, f).verdict == .hint)
        f.proxy = .system
        #expect(try row(.proxy, f).verdict == .hint && row(.proxy, f).fix == .proxy)
        f.systemProxyOn = true
        #expect(try row(.proxy, f).verdict == .fits)
        // "No proxy" goes around macOS's too.
        f.proxy = .direct
        #expect(try row(.proxy, f).verdict == .hint)
    }

    @Test func comparesTheClockPagesRead() throws {
        var f = matched()
        f.pageTimeZone = "Asia/Shanghai"
        let wrong = try row(.timeZone, f)
        #expect(wrong.verdict == .mismatch && wrong.fix == .matchTimeZone && wrong.detail.contains("Asia/Tokyo"))
        #expect(IdentityCheck.summary(IdentityCheck.rows(f)) == "Doesn’t fit: Time zone.")
        // Another name for the same clock, summer and winter.
        f.exit?.timeZone = "Europe/Berlin"
        f.pageTimeZone = "Europe/Paris"
        #expect(try row(.timeZone, f).verdict == .fits)
        // The same clock in January only.
        let winter = Date(timeIntervalSince1970: 1_768_478_400)  // 15 Jan 2026
        f.exit?.timeZone = "America/Denver"
        f.pageTimeZone = "America/Phoenix"
        #expect(IdentityCheck.rows(f, now: winter).first { $0.kind == .timeZone }?.verdict == .mismatch)
        // Two open profiles in two zones: a page has its own, a frame from another site the Mac's. No switch puts that right.
        f = matched()
        f.frameTimeZone = "Asia/Shanghai"
        #expect(try row(.timeZone, f).verdict == .mismatch && row(.timeZone, f).fix == nil && row(.timeZone, f).detail.contains("Frames"))
    }

    /// A language that isn't the country's is a hint, never an error: people travel.
    @Test func hintsAtALanguageFromElsewhere() throws {
        var f = matched()
        f.languages = ["da", "en-US"]
        let hint = try row(.language, f)
        #expect(hint.verdict == .hint && hint.fix == .languages && hint.value == "Danish" && hint.detail.contains("Japan"))
        #expect(IdentityCheck.summary(IdentityCheck.rows(f)) == "Everything fits together.")
        f.exit?.countryCode = "US"
        f.languages = ["en-US", "en"]
        #expect(try row(.language, f).verdict == .fits)
        f.languages = ["es"]
        #expect(try row(.language, f).verdict == .fits)
        // Chromium's code for Norwegian, and a language that names the country itself.
        f.exit?.countryCode = "NO"
        f.languages = ["no"]
        #expect(try row(.language, f).verdict == .fits)
        f.exit?.countryCode = "KR"
        f.languages = ["en-KR"]
        #expect(try row(.language, f).verdict == .fits)
        f.languages = []
        #expect(try row(.language, f).verdict == .unknown)
    }

    @Test func catchesWebRTCAroundTheProxy() throws {
        var f = matched()
        f.webRTCPolicy = WebRTCIPHandling.publicInterfaceOnly
        #expect(try row(.webRTC, f).verdict == .mismatch && row(.webRTC, f).fix == .keepWebRTC)
        // The same policy is right without a proxy: the address it shows is the one pages see.
        f.proxy = .direct
        #expect(try row(.webRTC, f).verdict == .fits)
        f.proxy = .system
        f.systemProxyOn = true
        #expect(try row(.webRTC, f).verdict == .mismatch)
        f.systemProxyOn = false
        f.webRTCPolicy = "default"
        #expect(try row(.webRTC, f).verdict == .mismatch)
        f.webRTCPolicy = nil
        #expect(try row(.webRTC, f).verdict == .unknown)
    }

    @Test func saysWhoLooksNamesUp() throws {
        var f = matched()
        for scheme in [ProxyServer.Scheme.https, .socks5] {
            f.proxy = .server(ProxyServer(scheme: scheme, host: "203.0.113.7", port: 1080))
            #expect(try row(.dns, f).verdict == .fits)
        }
        // SOCKS4 takes addresses only, so Chromium asks this network's DNS for every site.
        f.proxy = .server(ProxyServer(scheme: .socks4, host: "203.0.113.7", port: 1080))
        #expect(try row(.dns, f).verdict == .mismatch && row(.dns, f).fix == .proxy)
        f.proxy = .other("Auto-detect")
        #expect(try row(.dns, f).verdict == .unknown)
        f.proxy = .system
        #expect(try row(.dns, f).verdict == .hint)
        f.secureDNS = SecureDNS(mode: "secure", templates: "https://dns.example/dns-query{?dns}")
        #expect(try row(.dns, f).verdict == .fits && row(.dns, f).value == "dns.example")
        f.systemProxyOn = true
        #expect(try row(.dns, f).verdict == .fits)
    }
}
