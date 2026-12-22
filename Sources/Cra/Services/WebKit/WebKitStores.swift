import CryptoKit
import Foundation
import Network
import WebKit

/// WebKit's cookies, storage and cache, one persistent store per Cra profile (like Chromium's
/// profile folders) and one throwaway store per incognito session. Stores live under
/// ~/Library/WebKit/<bundle id>/WebsiteDataStore/<uuid>; the uuid is derived from the data
/// folder and the profile, so a test instance (CRA_DATA_DIR) never shares the daily one's.
/// A profile with a proxy of its own has its store go through it (WebKitRoute): from macOS 14 the store is told, before
/// that a store takes a proxy only as it is made, so the profile gets one made for its proxy.
@MainActor
enum WebKitStores {
    private static var persistent: [String: WKWebsiteDataStore] = [:]
    private static var incognito: WKWebsiteDataStore?
    /// The way each store above was last made to go; the incognito session's under "".
    private static var routes: [String: WebKitRoute] = [:]

    /// The proxy a profile's pages go through and its sign-in (NetworkPrivacy.install), none until then.
    static var proxyInUse: (_ profilePath: String?) -> ProxySetting = { _ in .system }
    static var proxySignIn: (_ profilePath: String?, _ server: ProxyServer) -> ProxyCredentials? = { _, _ in nil }
    /// macOS 12 and 13: makes a store that goes through a proxy, its cookies in the file or nowhere (CraMonterey); nil where
    /// WebKit has no such stores.
    static var makeProxied: ((_ proxy: [String: Any], _ cookies: URL?) -> WKWebsiteDataStore)?

    /// The way the profile's pages here go. An incognito page's profile is made from Default, with Default's proxy.
    static func route(profilePath: String?, incognito: Bool) -> WebKitRoute {
        let route = WebKitRoute(proxyInUse(incognito ? nil : profilePath))
        if #available(macOS 14.0, *) { return route }
        if case .server = route, makeProxied == nil { return .chromiumOnly }
        return route
    }

    static func store(profilePath: String?, incognito isIncognito: Bool) -> WKWebsiteDataStore {
        let key = isIncognito ? "" : profileKey(profilePath)
        let route = Self.route(profilePath: profilePath, incognito: isIncognito)
        let kept = isIncognito ? incognito : persistent[key]
        if let kept, (routes[key] ?? .asItComes) == route { return kept }
        let s: WKWebsiteDataStore
        if #available(macOS 14.0, *) {
            s = kept ?? (isIncognito ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: identifier(forProfileKey: key)))
            s.proxyConfigurations = configurations(for: route, profilePath: isIncognito ? nil : profilePath)
        } else if case .server(let server) = route, let makeProxied {
            s = proxied(by: server, key: isIncognito ? nil : key, make: makeProxied)
        } else {
            s = isIncognito ? .nonPersistent() : .default()
        }
        routes[key] = route
        if isIncognito { incognito = s } else { persistent[key] = s }
        return s
    }

    @available(macOS 14.0, *)
    private static func configurations(for route: WebKitRoute, profilePath: String?) -> [ProxyConfiguration] {
        guard case .server(let server) = route, let port = NWEndpoint.Port(rawValue: UInt16(clamping: server.port)) else { return [] }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(server.host), port: port)
        var proxy = server.scheme == .socks5 ? ProxyConfiguration(socksv5Proxy: endpoint) : ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
        if let c = proxySignIn(profilePath, server) { proxy.applyCredential(username: c.user, password: c.password) }
        proxy.allowFailover = false
        proxy.excludedDomains = ["localhost", "127.0.0.1"]
        return [proxy]
    }

    /// macOS 12 and 13. The cookies start as the plain store's, so sites stay signed in as the proxy comes on.
    private static func proxied(by server: ProxyServer, key: String?, make: ([String: Any], URL?) -> WKWebsiteDataStore) -> WKWebsiteDataStore {
        let file = key.map { cookieFile(ofProfileKey: $0) }
        let isNew = file.map { !FileManager.default.fileExists(atPath: $0.path) } ?? false
        if let file { try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true) }
        let made = make(WebKitRoute.connectionProxyDictionary(server), file)
        if isNew { for cookie in HTTPCookieStorage.shared.cookies ?? [] { made.httpCookieStore.setCookie(cookie) } }
        return made
    }

    private static func cookieFile(ofProfileKey key: String) -> URL {
        AppPaths.file("WebKitCookies").appendingPathComponent(key + ".binarycookies")
    }

    /// Cookies copied in from the same profile's Chromium (a page moving here for a protected
    /// video, signed in): into that profile's store, or the incognito session's throwaway one.
    static func add(_ cookies: [HTTPCookie], profilePath: String?, incognito isIncognito: Bool, done: @escaping @MainActor () -> Void) {
        guard !cookies.isEmpty else { return done() }
        let cookieStore = store(profilePath: isIncognito ? nil : profilePath, incognito: isIncognito).httpCookieStore
        var left = cookies.count
        for cookie in cookies {
            cookieStore.setCookie(cookie) {
                MainActor.assumeIsolated {
                    left -= 1
                    if left == 0 { done() }
                }
            }
        }
    }

    /// Chrome's Delete browsing data in a tab of this folder (a profile's or a container's, #1753): the same from its
    /// WebKit store. Site data is everything WebKit keeps for a site but its caches.
    static func clear(_ clear: BrowsingDataClear.WebKitClear, profilePath: String?, done: (@MainActor () -> Void)? = nil) {
        let all = WKWebsiteDataStore.allWebsiteDataTypes()
        let caches: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
        var types: Set<String> = []
        if clear.kinds.contains(.siteData) { types.formUnion(all.subtracting(caches)) }
        if clear.kinds.contains(.cache) { types.formUnion(all.intersection(caches)) }
        let key = profileKey(profilePath)
        var stores = [store(profilePath: profilePath, incognito: false)]
        if #available(macOS 14.0, *) {} else if clear.kinds.contains(.siteData) {
            // The profile's cookies are in the plain store as well as in the one for its proxy, whichever is in use.
            if stores[0] !== WKWebsiteDataStore.default() { stores.append(.default()) } else { try? FileManager.default.removeItem(at: cookieFile(ofProfileKey: key)) }
        }
        var left = stores.count
        for store in stores { store.removeData(ofTypes: types, modifiedSince: clear.since) {
            MainActor.assumeIsolated {
                left -= 1
                guard left == 0 else { return }
                CraLog.note("webkit data cleared: \(key) \(clear.kinds.contains(.siteData) ? "site data" : "")\(clear.kinds.count == 2 ? " and " : "")\(clear.kinds.contains(.cache) ? "cache" : "")")
                done?()
            }
        } }
    }

    /// The last incognito window closed (CraEngineRuntime.endIncognitoSession): the next incognito
    /// page starts with nothing.
    static func endIncognitoSession() {
        incognito = nil
        routes[""] = nil
    }

    /// A Cra profile was deleted with its Chromium folder (`name` "Profile <id>"): its WebKit data goes too.
    static func removeProfile(folderName name: String, done: (@MainActor () -> Void)? = nil) {
        let key = profileKey(AppPaths.chromiumCache.appendingPathComponent(name, isDirectory: true).path)
        persistent[key] = nil
        try? FileManager.default.removeItem(at: cookieFile(ofProfileKey: key))
        // At launch (ProfileCleanup) nothing has started WebKit yet, and remove(forIdentifier:)
        // doesn't: its reply goes to WebKit's main run loop, unset until WebKit's first object,
        // and crashed Cra (0.1.42–0.1.44). Any WebKit object sets it up.
        _ = WKWebsiteDataStore.nonPersistent()
        if #available(macOS 14.0, *) {
            WKWebsiteDataStore.remove(forIdentifier: identifier(forProfileKey: key)) { error in
                if let error { NSLog("Cra: removing WebKit data of %@ failed: %@", name, error.localizedDescription) }
                MainActor.assumeIsolated { done?() }
            }
        } else {
            done?()
        }
    }

    /// "Default", or the profile's folder name ("Profile <id>").
    static func profileKey(_ profilePath: String?) -> String {
        guard let p = profilePath, !p.isEmpty else { return "Default" }
        return URL(fileURLWithPath: p).lastPathComponent
    }

    /// A stable UUID (version 8, name-based) for the data folder plus the profile.
    static func identifier(forProfileKey key: String) -> UUID {
        let digest = SHA256.hash(data: Data("cra-webkit|\(AppPaths.supportDir.standardizedFileURL.path)|\(key)".utf8))
        var b = Array(digest.prefix(16))
        b[6] = (b[6] & 0x0F) | 0x80
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}
