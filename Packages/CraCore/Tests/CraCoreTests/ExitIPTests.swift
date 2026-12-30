import CraCore
import Foundation
import Testing

/// Privacy ▸ "Show the exit IP in the menu bar" and "Match the time zone to the exit IP" (not in Arc).
struct ExitIPTests {
    @Test func readsEachLookupService() throws {
        let ipinfo = try #require(ExitIPInfo.parse(#"{"ip":"203.0.113.7","city":"Tokyo","region":"Tokyo","country":"JP","loc":"35.6895,139.6917","org":"AS2516 KDDI CORPORATION","timezone":"Asia/Tokyo"}"#))
        #expect(ipinfo == ExitIPInfo(ip: "203.0.113.7", countryCode: "JP", region: "Tokyo", city: "Tokyo", organization: "AS2516 KDDI CORPORATION",
                                     timeZone: "Asia/Tokyo", latitude: 35.6895, longitude: 139.6917))
        let ipapi = try #require(ExitIPInfo.parse(#"{"ip":"198.51.100.4","city":"Frankfurt am Main","region":"Hesse","country":"DE","country_code":"DE","latitude":50.11,"longitude":8.68,"timezone":"Europe/Berlin","asn":"AS24940","org":"Hetzner Online GmbH"}"#))
        #expect(ipapi.countryCode == "DE" && ipapi.timeZone == "Europe/Berlin" && ipapi.organization == "AS24940 Hetzner Online GmbH")
        #expect(ipapi.latitude == 50.11 && ipapi.longitude == 8.68)
        let ipAPI = try #require(ExitIPInfo.parse(#"{"status":"success","query":"192.0.2.9","countryCode":"US","regionName":"California","city":"Los Angeles","lat":34.05,"lon":-118.24,"timezone":"America/Los_Angeles","isp":"Example ISP","org":"Example Org","as":"AS64500 Example"}"#))
        #expect(ipAPI.ip == "192.0.2.9" && ipAPI.region == "California" && ipAPI.timeZone == "America/Los_Angeles" && ipAPI.longitude == -118.24)
        let ipwho = try #require(ExitIPInfo.parse(#"{"ip":"2001:db8::7","success":true,"country":"Singapore","country_code":"SG","city":"Singapore","latitude":1.29,"longitude":103.85,"connection":{"asn":64501,"org":"Example SG"},"timezone":{"id":"Asia/Singapore"}}"#))
        #expect(ipwho.countryCode == "SG" && ipwho.timeZone == "Asia/Singapore" && ipwho.organization == "AS64501 Example SG")
        let ifconfig = try #require(ExitIPInfo.parse(#"{"ip":"192.0.2.33","country":"Japan","country_iso":"JP","region_name":"Osaka","city":"Osaka","time_zone":"Asia/Tokyo","asn":"AS2516","asn_org":"KDDI"}"#))
        #expect(ifconfig.countryCode == "JP" && ifconfig.region == "Osaka" && ifconfig.timeZone == "Asia/Tokyo" && ifconfig.organization == "AS2516 KDDI")
        // api.ipify.org and icanhazip.com answer with the address alone.
        #expect(ExitIPInfo.parse("203.0.113.7\n") == ExitIPInfo(ip: "203.0.113.7"))
    }

    @Test func refusesAnswersWithoutAnAddress() {
        #expect(ExitIPInfo.parse("") == nil)
        #expect(ExitIPInfo.parse("<html>blocked</html>") == nil)
        #expect(ExitIPInfo.parse(#"{"status":"fail","message":"reserved range","query":"10.0.0.1"}"#) == nil)
        #expect(ExitIPInfo.parse(#"{"success":false,"ip":"1.2.3.4"}"#) == nil)
        #expect(ExitIPInfo.parse(#"{"error":{"title":"Rate limit"}}"#) == nil)
        #expect(ExitIPInfo.parse(#"{"ip":"999.1.1.1"}"#) == nil)
        #expect(ExitIPInfo.parse("1.2.3") == nil)
    }

    @Test func dropsFieldsThatDontHold() throws {
        let info = try #require(ExitIPInfo.parse(#"{"ip":"203.0.113.7","country":"Japan","timezone":"Mars/Olympus","latitude":200,"longitude":5}"#))
        #expect(info.countryCode == nil && info.timeZone == nil && info.latitude == nil && info.longitude == nil)
    }

    @Test func showsTheAddressWithItsCountry() {
        let info = ExitIPInfo(ip: "203.0.113.7", countryCode: "JP", region: "Tokyo", city: "Tokyo")
        #expect(info.flag == "🇯🇵")
        #expect(info.menuTitle == "🇯🇵 203.0.113.7")
        #expect(info.place == "Tokyo, Japan")
        #expect(ExitIPInfo(ip: "203.0.113.7").menuTitle == "203.0.113.7")
        #expect(ExitIPInfo(ip: "203.0.113.7").place == "")
    }

    @Test func takesOnlyWebLookupAddresses() {
        #expect(ExitIPLookup.url("https://ipinfo.io/json")?.host == "ipinfo.io")
        #expect(ExitIPLookup.url(" http://127.0.0.1:8080/exit-ip.json ") != nil)
        #expect(ExitIPLookup.url("file:///etc/hosts") == nil)
        #expect(ExitIPLookup.url("ipinfo.io") == nil)
        #expect(ExitIPLookup.services.allSatisfy { ExitIPLookup.url($0.url) != nil })
        #expect(ExitIPLookup.url(ExitIPLookup.defaultURL) != nil)
    }

    /// A slow answer doesn't flip the menu to offline; two failures in a row do, and keep the last address.
    @Test func saysOfflineAfterTwoFailures() {
        let a = ExitIPInfo(ip: "203.0.113.7")
        #expect(ExitIPState.after(.unknown, result: a, failuresInARow: 0) == .known(a))
        #expect(ExitIPState.after(.known(a), result: nil, failuresInARow: 1) == .known(a))
        #expect(ExitIPState.after(.known(a), result: nil, failuresInARow: 2) == .failed(last: a))
        #expect(ExitIPState.after(.failed(last: a), result: nil, failuresInARow: 3) == .failed(last: a))
        #expect(ExitIPState.after(.checking, result: nil, failuresInARow: 1) == .failed(last: nil))
    }

    /// "Asked too often" isn't "the proxy is down": the menu bar turned red for hours while every page loaded.
    @Test func anAnswerWithoutAnAddressIsNotOffline() {
        let a = ExitIPInfo(ip: "203.0.113.7")
        #expect(ExitIPState.after(.known(a), result: nil, failuresInARow: 7, answered: true) == .known(a))
        #expect(ExitIPState.after(.failed(last: a), result: nil, failuresInARow: 7, answered: true) == .known(a))
        #expect(ExitIPState.after(.checking, result: nil, failuresInARow: 1, answered: true) == .failed(last: nil))
    }

    // MARK: When the address is asked for

    private let noon = Date(timeIntervalSince1970: 1_798_000_000)

    /// Asks as the app does, once a minute for `hours`, and counts what goes out to the service.
    private func lookups(_ routes: [ExitRoute], hours: Double, shown: Bool = false, status: (Int) -> Int = { _ in 200 }) -> Int {
        var schedule = ExitIPSchedule()
        var count = 0
        for minute in 0..<Int(hours * 60) {
            let now = noon.addingTimeInterval(Double(minute) * ExitIPLookup.interval)
            for route in schedule.due(routes, now: now) {
                count += 1
                schedule.asked(route, found: status(count) == 200, status: status(count), shown: shown, now: now)
            }
        }
        return count
    }

    /// Profiles that leave the same way have one address: asking for each of them brought the same answer three times over.
    @Test func profilesOnOneRouteAreAskedForOnce() {
        let server = ProxySetting.server(ProxyServer(scheme: .http, host: "203.0.113.9", port: 7277))
        let a = ExitRoute(proxy: .system, user: nil, profile: "Profile A"), b = ExitRoute(proxy: .system, user: nil, profile: "Profile B")
        #expect(a == b)
        #expect(ExitIPSchedule().due([a, b, ExitRoute(proxy: server, user: "u", profile: "")], now: noon) == [a, .server("http://203.0.113.9:7277", user: "u")])
        // One gateway, two user names: many providers pick the exit by them.
        #expect(ExitRoute(proxy: server, user: "u-us", profile: "") != ExitRoute(proxy: server, user: "u-jp", profile: ""))
        // An extension's or a script's choice is each profile's own.
        #expect(ExitRoute(proxy: .other("PAC script"), user: nil, profile: "A") != ExitRoute(proxy: .other("PAC script"), user: nil, profile: "B"))
        #expect(ExitRoute(proxy: .direct, user: nil, profile: "") != .system)
    }

    /// The services that need no key allow about a thousand a day. Three profiles took 4320.
    @Test func staysWellInsideAFreeDay() {
        #expect(lookups([.system, .system, .system], hours: 24) == 96)
        #expect(lookups([.system], hours: 24, shown: true) == 288)
    }

    /// Told 429, Cra asked on every minute: 180 times an hour for half a day.
    @Test func backsOffWhenTurnedDown() {
        let day = lookups([.system], hours: 24, status: { _ in 429 })
        #expect(day <= 26)
        var schedule = ExitIPSchedule()
        let waits = (0..<4).map { _ in schedule.asked(.system, found: false, status: 429, shown: true, now: noon) }
        #expect(waits == [900, 1800, 3600, 3600])
        // One good answer, and it is back to normal.
        #expect(schedule.asked(.system, found: true, status: 200, shown: true, now: noon) == ExitIPSchedule.shown)
        #expect(schedule.failuresInARow(.system) == 0)
    }

    /// A network that blinked is asked again soon, a proxy that stays away less and less often.
    @Test func triesAgainSoonThenLessOften() {
        var schedule = ExitIPSchedule()
        let waits = (0..<9).map { _ in schedule.asked(.direct, found: false, status: 0, shown: false, now: noon) }
        #expect(waits == [60, 120, 240, 480, 960, 1920, 3600, 3600, 3600])
        #expect(schedule.due([.direct], now: noon.addingTimeInterval(3599)).isEmpty)
        #expect(schedule.due([.direct], now: noon.addingTimeInterval(3600)) == [.direct])
        // Another proxy or network: at once, and from the start.
        schedule.startOver()
        #expect(schedule.due([.direct], now: noon) == [.direct])
        #expect(schedule.asked(.direct, found: false, status: 0, shown: false, now: noon) == 60)
    }

    @Test func theMenuBarBringsTheNextCheckForward() {
        var schedule = ExitIPSchedule()
        schedule.asked(.system, found: true, status: 200, shown: false, now: noon)
        schedule.asked(.direct, found: false, status: 429, shown: false, now: noon)
        schedule.shownChanged(true, now: noon)
        #expect(schedule.due([.system, .direct], now: noon.addingTimeInterval(299)).isEmpty)
        #expect(schedule.due([.system, .direct], now: noon.addingTimeInterval(300)) == [.system])
        schedule.shownChanged(false, now: noon)
        #expect(schedule.due([.system], now: noon.addingTimeInterval(300)) == [.system])
    }

    @Test func tellsWhenTheAddressMoves() {
        let a = ExitIPInfo(ip: "203.0.113.7")
        let b = ExitIPInfo(ip: "198.51.100.4", countryCode: "DE", city: "Frankfurt")
        #expect(ExitIPState.change(from: a, to: b) == "Exit IP changed from 203.0.113.7 to 198.51.100.4 (Frankfurt, Germany).")
        #expect(ExitIPState.change(from: nil, to: b) == nil)
        #expect(ExitIPState.change(from: a, to: a) == nil)
        #expect(ExitIPState.change(from: a, to: nil) == nil)
    }

    @Test func givesPagesTheExitTimeZone() {
        let tokyo = ExitIPInfo(ip: "203.0.113.7", timeZone: "Asia/Tokyo")
        #expect(ExitTimeZone.override(enabled: true, info: tokyo) == "Asia/Tokyo")
        #expect(ExitTimeZone.override(enabled: false, info: tokyo) == nil)
        #expect(ExitTimeZone.override(enabled: true, info: ExitIPInfo(ip: "203.0.113.7")) == nil)
        #expect(ExitTimeZone.override(enabled: true, info: nil) == nil)
    }

    /// Frames from other sites and service workers run in processes a page's override doesn't reach: Chromium takes the exit's
    /// zone for the Mac's in all of them, when every loaded profile wants the same one.
    @Test func givesEveryProcessTheExitTimeZone() {
        #expect(ExitTimeZone.forEveryProcess(["Asia/Tokyo"]) == "Asia/Tokyo")
        #expect(ExitTimeZone.forEveryProcess(["Asia/Tokyo", "Asia/Tokyo"]) == "Asia/Tokyo")
        #expect(ExitTimeZone.forEveryProcess(["Asia/Tokyo", nil]) == nil)
        #expect(ExitTimeZone.forEveryProcess([nil, "Asia/Tokyo"]) == nil)
        #expect(ExitTimeZone.forEveryProcess(["Asia/Tokyo", "Europe/Berlin"]) == nil)
        #expect(ExitTimeZone.forEveryProcess([nil]) == nil)
        #expect(ExitTimeZone.forEveryProcess([]) == nil)
    }

    @Test func newSettingsAreNamedInUsageStatsLists() {
        for key in ["webRTCAlwaysProxied", "exitIPInMenuBar", "matchTimeZoneToExitIP"] { #expect(UsageStats.reportedSettings.contains(key)) }
        #expect(UsageStats.unreportedSettings.contains("exitIPLookupURL"))
        let s = AppSettings()
        #expect(!s.webRTCAlwaysProxied && !s.exitIPInMenuBar && !s.matchTimeZoneToExitIP && s.exitIPLookupURL == ExitIPLookup.defaultURL)
        let decoded = try? JSONDecoder().decode(AppSettings.self, from: Data(#"{"exitIPInMenuBar": true, "exitIPLookupURL": "https://ipwho.is/"}"#.utf8))
        #expect(decoded?.exitIPInMenuBar == true && decoded?.exitIPLookupURL == "https://ipwho.is/")
    }
}
