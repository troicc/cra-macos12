import AppKit
import CraEngine

/// The macOS 12 build's own `cra://debug?` commands: the proxy, exit IP and time zone features
/// (Tests/Scenarios/proxy-exit-ip.scenario) and the title band's readout.
extension AppDelegate {
    /// The front space's profile, or with profile=<name> that one, which no space need show.
    private func privacyProfile(_ dict: [String: String]) -> String? {
        if let name = dict["profile"], let profile = store.profiles.first(where: { $0.name == name }) { return store.profilePath(profile: profile.id) }
        return store.profilePath(space: main.focusedSpaceID)
    }

    func debugURLPrivacy(_ dict: [String: String]) -> Bool {
        // Settings ▸ Profiles ▸ Proxy for the front space's profile, as its Apply button sets it:
        // proxy=system|direct|<address>[&proxyUser=<user>:<password>] (a password stays in memory, never the Keychain).
        // This and the next ones take &profile=<name> for another profile than that.
        if let v = dict["proxy"] {
            let path = privacyProfile(dict)
            let setting: ProxySetting
            var credentials: ProxyCredentials?
            switch v {
            case "system": setting = .system
            case "direct": setting = .direct
            default:
                switch ProxySetting.parse(v) {
                case .invalid(let why): CraLog.note("proxy refused: \(why)"); return true
                case .server(let server, let c): setting = .server(server); credentials = c
                }
                // proxyUser=<user>:<password> beside it, for an address that can't carry them (${ORIGIN}).
                if let pair = dict["proxyUser"]?.split(separator: ":", maxSplits: 1), pair.count == 2 {
                    credentials = ProxyCredentials(user: String(pair[0]), password: String(pair[1]))
                }
            }
            let ok = NetworkPrivacy.shared.setProxy(setting, credentials: credentials, profilePath: path, persistCredentials: false)
            CraLog.note("proxy now: \(ok ? NetworkPrivacy.shared.proxy(profilePath: path).summary : "unchanged")")
            return true
        }
        // proxyAsk=<label>: Cra's question for the proxy's password, if one is up. proxyAnswer=<user>:<password> or cancel
        // answers it, proxyAdd=1 presses Settings' Add… for the front space's profile, proxyPassword=<label> is what the card says.
        if let label = dict["proxyAsk"] { CraLog.note("proxy ask \(label): \(ProxyPasswordPrompt.shared.readout)"); return true }
        if let text = dict["proxyAnswer"] { CraLog.note("proxy answered: \(ProxyPasswordPrompt.shared.debugAnswer(text) ? 1 : 0)"); return true }
        // proxyRemove=1 presses Remove.
        if dict["proxyAdd"] != nil { NetworkPrivacy.shared.typePassword(profilePath: privacyProfile(dict)); return true }
        if dict["proxyRemove"] != nil { NetworkPrivacy.shared.removePassword(profilePath: privacyProfile(dict)); return true }
        if let label = dict["proxyPassword"] {
            let path = privacyProfile(dict)
            if case .server(let server) = NetworkPrivacy.shared.proxy(profilePath: path) {
                CraLog.note("proxy password \(label): \(NetworkPrivacy.shared.passwordState(profilePath: path, server: server).word)")
            } else { CraLog.note("proxy password \(label): no server") }
            return true
        }
        // loadProfile=<name>: Settings ▸ Profiles showing that profile's proxy, which loads it; profileLoaded=<name> says 0, 1 or 2.
        if let name = dict["loadProfile"] ?? dict["profileLoaded"], let profile = store.profiles.first(where: { $0.name == name }) {
            let path = store.profilePath(profile: profile.id)
            if dict["loadProfile"] != nil { NetworkPrivacy.shared.load(profilePath: path) }
            CraLog.note("profile \(name) loaded: \(CraEngineRuntime.loadState(ofProfile: path))")
            return true
        }
        // pref=<name>: a pref of the front space's profile as Chromium holds it (webrtc.ip_handling_policy, proxy).
        if let name = dict["pref"] {
            let path = privacyProfile(dict)
            CraLog.note("pref \(name): \(CraEngineRuntime.preference(name, forProfile: path) ?? "none")")
            return true
        }
        // Settings ▸ Privacy ▸ Exit IP: exitIP=check|show, exitIPMenu=on|off, exitIPURL=<address>,
        // matchTimeZone=on|off, webRTCProxied=on|off.
        if let v = dict["exitIP"] {
            let path = privacyProfile(dict)
            if v == "check" { NetworkPrivacy.shared.check(path) } else { CraLog.note(NetworkPrivacy.shared.debugDescription(profilePath: path)) }
            return true
        }
        // exitIPLookups=<label>: how many lookups Cra made, for how many ways out of how many profiles.
        if let label = dict["exitIPLookups"] { CraLog.note("exit ip lookups \(label): \(NetworkPrivacy.shared.lookupsReadout)"); return true }
        if let v = dict["exitIPMenu"] { store.settings.exitIPInMenuBar = v == "on"; return true }
        if let v = dict["exitIPURL"] { store.settings.exitIPLookupURL = v; return true }
        if let v = dict["matchTimeZone"] { store.settings.matchTimeZoneToExitIP = v == "on"; return true }
        if let v = dict["webRTCProxied"] { store.settings.webRTCAlwaysProxied = v == "on"; return true }
        // routes=<label>: how Cra's own requests for the space in front go, "profile" (its Chromium, and so its proxy) or "macOS".
        if let label = dict["routes"] {
            let path = NetworkPrivacy.shared.frontProfile(), session = URLSession.shared, configuration = URLSessionConfiguration.ephemeral
            func way(_ same: Bool) -> String { same ? "macOS" : "profile" }
            CraLog.note("routes \(label): suggestions=\(way(SearchSuggestions.route(session, path) === session)) "
                        + "icons=\(way(SiteIconLoader.route(session, path) === session)) "
                        + "pictures=\(way(LinkSummaryImageFetch.route(configuration, path) === configuration))")
            return true
        }
        // Settings ▸ Privacy ▸ Privacy check: identity=check presses its button, identity=<label> logs each row's verdict and
        // button, identityFix=<row> presses that row's.
        if let v = dict["identity"] {
            if v == "check" { NetworkPrivacy.shared.checkIdentity(); return true }
            let rows = NetworkPrivacy.shared.identityRows.map { "\($0.kind.rawValue)=\($0.verdict.rawValue)\($0.fix.map { "(\($0.rawValue))" } ?? "")" }
            CraLog.note("privacy check \(v): \(rows.isEmpty ? "no rows" : rows.joined(separator: " "))")
            return true
        }
        if let v = dict["identityFix"] {
            if let fix = NetworkPrivacy.shared.identityRows.first(where: { $0.kind.rawValue == v })?.fix { PrivacyCheckRows.turnOn(fix, store: store) }
            return true
        }
        // titleBand=<label>: every button in the top 28 pt of the front window, and whether a press anywhere on that part of
        // it moves the window instead (by the shape macOS was given). On macOS 12 it did (CraMonterey).
        if let label = dict["titleBand"] {
            CraLog.note("title band \(label): \(titleBandReadout(main.window))")
            return true
        }
        return false
    }

    private func titleBandReadout(_ window: NSWindow?) -> String {
        guard let window, let root = window.contentView else { return "no window" }
        let top = window.frame.height
        // The bars the buttons are in stand in for the title bar (titlebarZoomTargets): a press on their empty part is to move
        // the window, by the shape macOS has on some versions and by the bar's own drag on others.
        let bars: [AnyClass] = [PaneToolbarView.self, SidebarTopBarView.self]
        var reached = 0
        var lost: [String] = []
        func walk(_ view: NSView) {
            guard !view.isHidden, view.alphaValue > 0 else { return }
            let frame = view.convert(view.bounds, to: nil)
            if frame.maxY > window.contentLayoutRect.maxY, frame.height > 0, frame.height < 60, !view.mouseDownCanMoveWindow,
               !(view is NSImageView), !(view is NSTextField), !bars.contains(where: { view.isKind(of: $0) }) {
                // The part that is in the band: its middle, and its corners from 1 pt inside.
                let band = NSRect(x: frame.minX, y: max(frame.minY, window.contentLayoutRect.maxY), width: frame.width,
                                  height: min(frame.maxY, top) - max(frame.minY, window.contentLayoutRect.maxY)).insetBy(dx: 1, dy: 1)
                guard !band.isEmpty else { view.subviews.forEach(walk); return }
                let points = [NSPoint(x: band.midX, y: band.midY), NSPoint(x: band.minX, y: band.minY), NSPoint(x: band.maxX, y: band.minY),
                              NSPoint(x: band.minX, y: band.maxY), NSPoint(x: band.maxX, y: band.maxY)]
                if let hit = root.hitTest(root.superview?.convert(points[0], from: nil) ?? points[0]), hit === view || hit.isDescendant(of: view) {
                    if points.contains(where: { CraMonterey.dragsWindow(window, at: $0) }) { lost.append(String(describing: type(of: view))) }
                    else { reached += 1 }
                }
            }
            view.subviews.forEach(walk)
        }
        walk(root)
        return "reached \(reached) lost \(lost.count)\(lost.isEmpty ? "" : " (" + Set(lost).sorted().joined(separator: ", ") + ")")"
    }
}
