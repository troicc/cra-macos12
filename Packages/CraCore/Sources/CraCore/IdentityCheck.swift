import Foundation

/// Settings ▸ Privacy ▸ "Privacy check" (not in Arc): what a site can tell about the profile in front from its network side,
/// a row for each thing, and whether the rows tell one story. When the button is pressed the app looks the exit address up
/// (ExitIPLookup) and reads the rest from Chromium (NetworkPrivacy.identityFacts); what fits is decided here.
public enum IdentityCheck {
    /// What was found, for one profile.
    public struct Facts: Equatable, Sendable {
        /// What the lookup service answered through the profile; nil when no answer came.
        public var exit: ExitIPInfo?
        public var proxy: ProxySetting
        /// macOS's own proxy, which a profile without one of its own follows.
        public var systemProxyOn: Bool
        /// Sites sent around the profile's server (ProxySetting.bypassed).
        public var bypassed: [String]
        /// The time zone pages read: the exit address's when it is matched, else the Mac's.
        public var pageTimeZone: String
        /// The one that frames from other sites and service workers read (ExitTimeZone.forEveryProcess), nil when it is the pages'.
        public var frameTimeZone: String?
        /// The languages sites are asked for, most wanted first (BrowserLanguages).
        public var languages: [String]
        /// `webrtc.ip_handling_policy` as Chromium holds it.
        public var webRTCPolicy: String?
        public var secureDNS: SecureDNS?

        public init(exit: ExitIPInfo?, proxy: ProxySetting, systemProxyOn: Bool = false, bypassed: [String] = [], pageTimeZone: String,
                    frameTimeZone: String? = nil, languages: [String] = [], webRTCPolicy: String? = nil, secureDNS: SecureDNS? = nil) {
            self.exit = exit
            self.proxy = proxy
            self.systemProxyOn = systemProxyOn
            self.bypassed = bypassed
            self.pageTimeZone = pageTimeZone
            self.frameTimeZone = frameTimeZone
            self.languages = languages
            self.webRTCPolicy = webRTCPolicy
            self.secureDNS = secureDNS
        }

        /// Whether pages go through any proxy Cra knows of.
        var isProxied: Bool { proxy.isProxied ?? systemProxyOn }
    }

    public enum Verdict: String, Equatable, Sendable {
        case fits
        /// Worth knowing, and nothing wrong by itself.
        case hint
        /// Gives this Mac away, or contradicts the address.
        case mismatch
        /// The check couldn't tell.
        case unknown
    }

    /// What a row's button does about it.
    public enum Fix: String, Equatable, Sendable {
        /// Turns "Match the time zone to the exit IP" on.
        case matchTimeZone
        /// Turns "Keep WebRTC behind the proxy" on.
        case keepWebRTC
        /// Opens the profile's languages (chrome://settings/languages).
        case languages
        /// Opens the profile's proxy (Settings ▸ Profiles).
        case proxy
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public enum Kind: String, CaseIterable, Sendable { case address, proxy, timeZone, language, webRTC, dns }
        public var kind: Kind
        public var verdict: Verdict
        /// What a site sees, in a few words.
        public var value: String
        public var detail: String
        public var fix: Fix?
        public var id: Kind { kind }

        public init(_ kind: Kind, _ verdict: Verdict, _ value: String, _ detail: String, fix: Fix? = nil) {
            self.kind = kind
            self.verdict = verdict
            self.value = value
            self.detail = detail
            self.fix = fix
        }

        public var title: String {
            switch kind {
            case .address: return L10n.tr("Address")
            case .proxy: return L10n.tr("Proxy")
            case .timeZone: return L10n.tr("Time zone")
            case .language: return L10n.tr("Language")
            case .webRTC: return "WebRTC"
            case .dns: return "DNS"
            }
        }
    }

    public static func rows(_ facts: Facts, now: Date = Date()) -> [Row] {
        [address(facts), proxy(facts), timeZone(facts, now: now), language(facts), webRTC(facts), dns(facts)]
    }

    /// The line above the rows.
    public static func summary(_ rows: [Row]) -> String {
        let wrong = rows.filter { $0.verdict == .mismatch }
        if !wrong.isEmpty { return L10n.tr("Doesn’t fit: \(wrong.map(\.title).joined(separator: ", ")).") }
        if rows.contains(where: { $0.kind == .address && $0.verdict == .unknown }) { return L10n.tr("No answer from the lookup service.") }
        return L10n.tr("Everything fits together.")
    }

    // MARK: Rows

    static func address(_ f: Facts) -> Row {
        guard let exit = f.exit else {
            return Row(.address, .unknown, L10n.tr("No answer"),
                       f.isProxied ? L10n.tr("The proxy or the lookup service doesn’t answer.") : L10n.tr("The lookup service doesn’t answer."))
        }
        let known = [exit.place, exit.organization ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return Row(.address, .fits, exit.menuTitle, known.isEmpty ? L10n.tr("The lookup service didn’t say where it is.") : known)
    }

    static func proxy(_ f: Facts) -> Row {
        switch f.proxy {
        case .server(let server):
            if !f.bypassed.isEmpty {
                let shown = f.bypassed.prefix(3).joined(separator: ", ") + (f.bypassed.count > 3 ? "…" : "")
                return Row(.proxy, .mismatch, L10n.tr("Not for every site"),
                           L10n.tr("An extension or Chromium’s settings send these around it: \(shown)."), fix: .proxy)
            }
            guard f.exit != nil else {
                return Row(.proxy, .unknown, server.scheme.label, L10n.tr("No answer came through it. While it is down pages fail, and none goes around it."),
                           fix: .proxy)
            }
            return Row(.proxy, .fits, L10n.tr("Used"), L10n.tr("Pages go through this profile’s \(server.scheme.label) proxy, and none goes around it."))
        case .other(let what):
            return Row(.proxy, .hint, L10n.tr("Set elsewhere"),
                       L10n.tr("An extension or Chromium’s settings decide which sites go through a proxy (\(what))."), fix: .proxy)
        case .system where f.systemProxyOn:
            return Row(.proxy, .fits, L10n.tr("macOS’s proxy"), L10n.tr("Pages follow System Settings. If that proxy goes off, they connect directly."))
        case .system, .direct:
            return Row(.proxy, .hint, L10n.tr("None"), L10n.tr("Sites see the address of the network this Mac is on."), fix: .proxy)
        }
    }

    static func timeZone(_ f: Facts, now: Date) -> Row {
        guard let there = f.exit?.timeZone.flatMap(TimeZone.init(identifier:)), let here = TimeZone(identifier: f.pageTimeZone) else {
            return Row(.timeZone, .unknown, f.pageTimeZone, f.exit == nil ? L10n.tr("There is no address to compare it with.")
                                                                         : L10n.tr("The lookup service didn’t say which time zone the address is in."))
        }
        guard sameClock(here, there, now: now) else {
            return Row(.timeZone, .mismatch, f.pageTimeZone, L10n.tr("The address is in \(there.identifier), and pages read this Mac’s clock."), fix: .matchTimeZone)
        }
        if let frames = f.frameTimeZone.flatMap(TimeZone.init(identifier:)), !sameClock(frames, there, now: now) {
            return Row(.timeZone, .mismatch, f.pageTimeZone, L10n.tr("Frames from other sites read this Mac’s clock, because another profile that is open goes by a different one."))
        }
        return Row(.timeZone, .fits, f.pageTimeZone, L10n.tr("The clock pages read is the address’s."))
    }

    /// Two zones a page can't tell apart by the clock, in summer or in winter ("Europe/Paris" and "Europe/Berlin").
    static func sameClock(_ a: TimeZone, _ b: TimeZone, now: Date) -> Bool {
        [0, 91, 182, 273].allSatisfy { days in
            let date = now.addingTimeInterval(Double(days) * 86400)
            return a.secondsFromGMT(for: date) == b.secondsFromGMT(for: date)
        }
    }

    static func language(_ f: Facts) -> Row {
        guard let first = f.languages.first else { return Row(.language, .unknown, "—", L10n.tr("Chromium didn’t say which languages it asks for.")) }
        let name = BrowserLanguages.name(first)
        guard let code = f.exit?.countryCode, let country = f.exit?.countryName else {
            return Row(.language, .unknown, name, L10n.tr("There is no country to compare it with."))
        }
        if isCommon(first, in: code) { return Row(.language, .fits, name, L10n.tr("Common in \(country).")) }
        return Row(.language, .hint, name, L10n.tr("Not common in \(country). Travellers look like this too, so it is only a hint."), fix: .languages)
    }

    /// Whether macOS has a locale for the language in that country ("ja_JP", "es_US", "en_IN"), or the language names the country itself.
    static func isCommon(_ language: String, in country: String, locales: Set<String> = knownLocales) -> Bool {
        let parts = Locale.components(fromIdentifier: language)
        let country = country.uppercased()
        if parts[NSLocale.Key.countryCode.rawValue] == country { return true }
        guard let code = parts[NSLocale.Key.languageCode.rawValue] else { return false }
        return locales.contains((code == "no" ? "nb" : code) + "_" + country)
    }

    /// "ja_JP" for each locale macOS has, without scripts and variants.
    static let knownLocales: Set<String> = Set(Locale.availableIdentifiers.compactMap { id in
        let parts = Locale.components(fromIdentifier: id)
        guard let language = parts[NSLocale.Key.languageCode.rawValue], let country = parts[NSLocale.Key.countryCode.rawValue] else { return nil }
        return language + "_" + country
    })

    static func webRTC(_ f: Facts) -> Row {
        switch f.webRTCPolicy {
        case WebRTCIPHandling.proxiedOnly?:
            return Row(.webRTC, .fits, L10n.tr("Behind the proxy"), L10n.tr("Calls and peer connections can’t show this Mac’s own address."))
        case nil:
            return Row(.webRTC, .unknown, "—", L10n.tr("Chromium didn’t say how it handles peer connections."))
        case _ where f.isProxied:
            return Row(.webRTC, .mismatch, L10n.tr("Around the proxy"), L10n.tr("A page can learn this Mac’s own address."), fix: .keepWebRTC)
        case WebRTCIPHandling.publicInterfaceOnly?:
            return Row(.webRTC, .fits, L10n.tr("Local address hidden"), L10n.tr("A page learns the address above and nothing about your network."))
        default:
            return Row(.webRTC, .mismatch, L10n.tr("Shows your network"), L10n.tr("A page can learn this Mac’s address on your own network."), fix: .keepWebRTC)
        }
    }

    static func dns(_ f: Facts) -> Row {
        switch f.proxy {
        case .server(let server) where server.scheme == .socks4:
            return Row(.dns, .mismatch, L10n.tr("By this Mac"),
                       L10n.tr("A SOCKS4 proxy can’t look site names up, so your network’s DNS sees them. Set it as SOCKS5 or HTTP."), fix: .proxy)
        case .server:
            return Row(.dns, .fits, L10n.tr("By the proxy"), L10n.tr("Your network’s DNS doesn’t see the sites you open."))
        case .other:
            return Row(.dns, .unknown, L10n.tr("Set elsewhere"), L10n.tr("Whoever set the proxy decides who looks site names up."))
        case .system where f.systemProxyOn:
            return Row(.dns, .fits, L10n.tr("By macOS’s proxy"), L10n.tr("Your network’s DNS doesn’t see the sites you open."))
        case .system, .direct:
            guard let dns = f.secureDNS, dns.mode == "secure" else {
                return Row(.dns, .hint, L10n.tr("By this Mac"), L10n.tr("Your network may see which sites you open. “DNS over HTTPS” above hides their names."))
            }
            return Row(.dns, .fits, dns.servers.first ?? L10n.tr("Encrypted"), L10n.tr("Lookups are encrypted, so your network doesn’t see them."))
        }
    }
}
