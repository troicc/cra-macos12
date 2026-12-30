import Foundation

/// The address websites see a profile come from, and where that address is (Privacy ▸ "Show the
/// exit IP in the menu bar", not in Arc). Cra asks a lookup service through the profile itself,
/// proxy and all, so the answer is the one a page would get. Only that service sees the request,
/// and it sees the exit address, which every site sees anyway.
public struct ExitIPInfo: Equatable, Codable, Sendable {
    public var ip: String
    /// ISO 3166-1 alpha-2, upper case.
    public var countryCode: String?
    public var region: String?
    public var city: String?
    /// The network: "AS2516 KDDI CORPORATION".
    public var organization: String?
    /// An IANA name Foundation knows: "Asia/Tokyo".
    public var timeZone: String?
    public var latitude: Double?
    public var longitude: Double?

    public init(ip: String, countryCode: String? = nil, region: String? = nil, city: String? = nil, organization: String? = nil,
                timeZone: String? = nil, latitude: Double? = nil, longitude: Double? = nil) {
        self.ip = ip
        self.countryCode = countryCode
        self.region = region
        self.city = city
        self.organization = organization
        self.timeZone = timeZone
        self.latitude = latitude
        self.longitude = longitude
    }

    /// A lookup service's answer. Reads the JSON of ipinfo.io, ipapi.co, ip-api.com, ipwho.is and
    /// ifconfig.co, or a bare address (api.ipify.org, icanhazip.com). Nil for anything without a
    /// valid address in it, or an answer that says the lookup failed.
    public static func parse(_ body: String) -> ExitIPInfo? {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if isIPAddress(text) { return ExitIPInfo(ip: text) }
        guard let data = text.data(using: .utf8),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if let status = dict["status"] as? String, status != "success" { return nil }  // ip-api.com
        if let success = dict["success"] as? Bool, !success { return nil }  // ipwho.is
        if dict["error"] != nil, dict["ip"] == nil { return nil }
        func string(_ keys: String...) -> String? {
            for key in keys {
                if let s = dict[key] as? String, !s.trimmingCharacters(in: .whitespaces).isEmpty { return s.trimmingCharacters(in: .whitespaces) }
            }
            return nil
        }
        func number(_ keys: String...) -> Double? {
            for key in keys {
                if let n = dict[key] as? NSNumber { return n.doubleValue }
                if let s = dict[key] as? String, let d = Double(s) { return d }
            }
            return nil
        }
        guard let ip = string("ip", "query"), isIPAddress(ip) else { return nil }
        var info = ExitIPInfo(ip: ip)
        let code = string("country_code", "countryCode", "country_iso") ?? string("country").flatMap { $0.count == 2 ? $0 : nil }
        info.countryCode = code.flatMap { c in c.count == 2 && c.allSatisfy { $0.isASCII && $0.isLetter } ? c.uppercased() : nil }
        info.region = string("region", "regionName", "region_name")
        info.city = string("city")
        let connection = dict["connection"] as? [String: Any]
        let asn = string("asn", "as") ?? (connection?["asn"] as? NSNumber).map { "AS\($0.intValue)" }
        let org = string("org", "asn_org", "isp") ?? (connection?["org"] as? String) ?? (connection?["isp"] as? String)
        if let asn = asn, let org = org, !org.hasPrefix("AS"), asn.hasPrefix("AS"), !asn.contains(" ") { info.organization = asn + " " + org }
        else { info.organization = org ?? asn }
        let zone = string("timezone", "time_zone") ?? ((dict["timezone"] as? [String: Any])?["id"] as? String)
        info.timeZone = zone.flatMap { TimeZone(identifier: $0) != nil ? $0 : nil }
        if let loc = string("loc") {
            let parts = loc.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 2 { info.latitude = parts[0]; info.longitude = parts[1] }
        } else {
            info.latitude = number("latitude", "lat")
            info.longitude = number("longitude", "lon")
        }
        if let lat = info.latitude, let lon = info.longitude, !((-90...90).contains(lat) && (-180...180).contains(lon)) {
            info.latitude = nil
            info.longitude = nil
        }
        return info
    }

    /// The country's flag, from its two letters. Empty without a country.
    public var flag: String {
        guard let code = countryCode, code.count == 2 else { return "" }
        let base: UInt32 = 0x1F1E6 - 65
        return String(String.UnicodeScalarView(code.unicodeScalars.compactMap { Unicode.Scalar(base + $0.value) }))
    }

    /// The country's English name (Cra's interface is English, #34), else its code.
    public var countryName: String? {
        guard let code = countryCode else { return nil }
        return Locale(identifier: "en_US").localizedString(forRegionCode: code) ?? code
    }

    /// "Tokyo, Tokyo, Japan" without the repeat: "Tokyo, Japan".
    public var place: String {
        var parts: [String] = []
        for p in [city, region, countryName].compactMap({ $0 }) where !parts.contains(p) { parts.append(p) }
        return parts.joined(separator: ", ")
    }

    /// The menu bar's title: "🇯🇵 203.0.113.7".
    public var menuTitle: String { flag.isEmpty ? ip : flag + " " + ip }

    public static func isIPAddress(_ s: String) -> Bool {
        if s.contains(":") {
            let allowed = s.allSatisfy { $0.isHexDigit || $0 == ":" || $0 == "." }
            return allowed && s.count <= 45 && s.filter({ $0 == ":" }).count >= 2
        }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { p in
            !p.isEmpty && p.count <= 3 && p.allSatisfy { $0.isASCII && $0.isNumber } && Int(p).map { $0 <= 255 } == true
        }
    }
}

/// Where Cra asks for the exit address, and how often.
public enum ExitIPLookup {
    public static let defaultURL = "https://ipinfo.io/json"
    /// Services that need no key, for the Privacy pane's menu. All answer with the address, the
    /// country and the time zone except ipify, which has only the address.
    public static let services: [(name: String, url: String)] = [
        ("ipinfo.io", "https://ipinfo.io/json"),
        ("ipapi.co", "https://ipapi.co/json/"),
        ("ipwho.is", "https://ipwho.is/"),
        ("ifconfig.co", "https://ifconfig.co/json"),
        ("ipify (address only)", "https://api.ipify.org"),
    ]
    /// How often Cra looks whether a check is due (ExitIPSchedule says when one is).
    public static let interval: TimeInterval = 60
    /// How long an answer is waited for. A distant proxy takes a few seconds.
    public static let patience: TimeInterval = 30
    /// Failures in a row before the menu says the profile is offline rather than just slow.
    public static let failuresBeforeOffline = 2

    /// A lookup address people can set: http or https with a host. Nil for anything else.
    public static func url(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}

/// The way a profile's pages leave. Profiles that leave the same way have the same exit address, so Cra asks once for all of them.
public enum ExitRoute: Hashable, Sendable {
    /// macOS's own settings (Surge, Clash), or none.
    case system
    /// No proxy, even when macOS has one.
    case direct
    /// A server, and who signs in to it: with many providers the user name picks the exit.
    case server(String, user: String?)
    /// What an extension or a script decides, which only the profile's own Chromium can tell.
    case own(profile: String)

    public init(proxy: ProxySetting, user: String?, profile: String) {
        switch proxy {
        case .system: self = .system
        case .direct: self = .direct
        case .server(let s): self = .server(s.chromiumServer, user: user)
        case .other: self = .own(profile: profile)
        }
    }
}

/// When the address of each way out is asked for again. Until 30 Dec 2026 every loaded profile asked every minute, answered or not:
/// three of them used up ipinfo.io's free day before noon, and Cra went on asking 180 times an hour while it was told 429.
public struct ExitIPSchedule: Sendable {
    /// The menu bar shows the address: 288 checks a day, where the services that need no key allow about a thousand.
    public static let shown: TimeInterval = 5 * 60
    /// Only the time zone goes by it.
    public static let unshown: TimeInterval = 15 * 60
    /// After a first failure, a slow answer or a network that blinked; each further one doubles it.
    public static let firstRetry: TimeInterval = 60
    /// The service said it was asked too often: it won't answer in a minute either.
    public static let firstRetryTurnedDown: TimeInterval = 15 * 60
    public static let longestWait: TimeInterval = 60 * 60

    private var next: [ExitRoute: Date] = [:]
    private var failures: [ExitRoute: Int] = [:]

    public init() {}

    /// The routes to ask now, each once, in the order given: those never asked, and those whose time has come.
    public func due(_ routes: [ExitRoute], now: Date) -> [ExitRoute] {
        var seen: Set<ExitRoute> = []
        return routes.filter { seen.insert($0).inserted && (next[$0] ?? now) <= now }
    }

    /// The service answered with an address, or it didn't: `status` is what HTTP said, 0 without an answer. How long until the
    /// next check.
    @discardableResult
    public mutating func asked(_ route: ExitRoute, found: Bool, status: Int, shown: Bool, now: Date) -> TimeInterval {
        failures[route] = found ? 0 : failuresInARow(route) + 1
        let wait = Self.wait(failuresInARow: failuresInARow(route), status: status, shown: shown)
        next[route] = now.addingTimeInterval(wait)
        return wait
    }

    public func failuresInARow(_ route: ExitRoute) -> Int { failures[route] ?? 0 }

    /// The menu bar shows the address now, or no longer: a check that was going well comes sooner then. One the service turned
    /// down keeps its time.
    public mutating func shownChanged(_ shown: Bool, now: Date) {
        guard shown else { return }
        for (route, date) in next where failuresInARow(route) == 0 { next[route] = min(date, now.addingTimeInterval(Self.shown)) }
    }

    /// A proxy, the network or the service changed: everything is asked again at once.
    public mutating func startOver() {
        next = [:]
        failures = [:]
    }

    static func wait(failuresInARow: Int, status: Int, shown: Bool) -> TimeInterval {
        guard failuresInARow > 0 else { return shown ? Self.shown : unshown }
        let first = isTurnedDown(status) ? firstRetryTurnedDown : firstRetry
        return min(longestWait, first * pow(2, Double(min(failuresInARow, 10) - 1)))
    }

    /// 429, and what services without a key say instead (402, 403).
    public static func isTurnedDown(_ status: Int) -> Bool { [402, 403, 429].contains(status) }
}

/// One profile's exit address as the menu bar shows it.
public enum ExitIPState: Equatable, Sendable {
    case unknown
    case checking
    case known(ExitIPInfo)
    /// The lookup failed (the proxy is down, or no network); the last address Cra saw, if any.
    case failed(last: ExitIPInfo?)

    /// The state after a lookup. A first failure keeps the address (a slow answer), the second
    /// in a row says the profile is offline. Not when the service `answered`, without an address (429, an error of its own):
    /// the way out works then, and the last address stands.
    public static func after(_ previous: ExitIPState, result: ExitIPInfo?, failuresInARow: Int, answered: Bool = false) -> ExitIPState {
        if let result = result { return .known(result) }
        let last: ExitIPInfo?
        switch previous {
        case .known(let info): last = info
        case .failed(let info): last = info
        case .unknown, .checking: last = nil
        }
        if answered || failuresInARow < ExitIPLookup.failuresBeforeOffline, let last = last { return .known(last) }
        return .failed(last: last)
    }

    /// What to tell people when the address moves: the old and the new one. Nil for the first
    /// address, the same address, or a failure.
    public static func change(from old: ExitIPInfo?, to new: ExitIPInfo?) -> String? {
        guard let old = old, let new = new, old.ip != new.ip else { return nil }
        if new.place.isEmpty { return L10n.tr("Exit IP changed from \(old.ip) to \(new.ip).") }
        return L10n.tr("Exit IP changed from \(old.ip) to \(new.ip) (\(new.place)).")
    }
}

/// Privacy ▸ "Match the time zone to the exit IP": the time zone a profile's pages see
/// (Emulation.setTimezoneOverride), so a page behind a Tokyo proxy doesn't read a Shanghai clock.
public enum ExitTimeZone {
    /// The zone to give pages, or nil for the Mac's own.
    public static func override(enabled: Bool, info: ExitIPInfo?) -> String? {
        guard enabled, let zone = info?.timeZone, TimeZone(identifier: zone) != nil else { return nil }
        return zone
    }

    /// The zone all of Chromium's processes take for the Mac's, nil for the Mac's own. A page's override reaches its own frames
    /// and their workers; a frame from another site and a service worker run in processes of their own, where a script read
    /// the Mac's clock. There is one such zone for all profiles, so it is set only while every loaded one wants the same.
    public static func forEveryProcess(_ overrides: [String?]) -> String? {
        guard let first = overrides.first, let zone = first, overrides.allSatisfy({ $0 == zone }) else { return nil }
        return zone
    }
}
