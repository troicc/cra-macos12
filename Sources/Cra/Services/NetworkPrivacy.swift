import AppKit
import CFNetwork
import CraEngine
import Network
import Perception
import Security
import WebKit

/// Settings ▸ Profiles ▸ Proxy's user names and passwords, in the login Keychain (service
/// "Cra Proxy", account "<profile folder> <host>:<port>"), never in a pref or settings.json.
/// Chromium asks from its IO thread, so this keeps a copy in memory behind a lock and reads the
/// Keychain once, before Chromium starts: a Keychain prompt (an ad-hoc signed build asks after
/// each update) must not hold up the network.
final class ProxyCredentialStore: @unchecked Sendable {
    static let shared = ProxyCredentialStore()
    static let service = "Cra Proxy"

    private let lock = NSLock()
    private var cache: [String: ProxyCredentials] = [:]
    /// The folders that go through another profile's proxy (ProxyOwner), each with that profile's.
    private var owners: [String: String] = [:]

    func setOwner(_ owner: String, ofFolder folder: String) {
        lock.lock()
        owners[folder] = owner
        lock.unlock()
    }

    private static func folder(_ profilePath: String?) -> String {
        profilePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ProxyOwner.defaultFolder
    }

    private static func account(folder: String, server: String) -> String { folder + " " + server }

    /// What CraEngineRuntime.setProxyCredentialsHandler takes: made here, outside the main actor,
    /// because Chromium calls it from its IO thread.
    static func chromiumHandler() -> (String?, String, Int) -> [String]? {
        { path, host, port in
            ProxyCredentialStore.shared.credentials(profilePath: path, host: host, port: port).map { [$0.user, $0.password] }
        }
    }

    func credentials(profilePath: String?, host: String, port: Int) -> ProxyCredentials? {
        let folder = Self.folder(profilePath)
        lock.lock()
        defer { lock.unlock() }
        return cache[Self.account(folder: owners[folder] ?? folder, server: "\(host.lowercased()):\(port)")]
    }

    /// The account a profile's password for `server` is kept under. A container's and an agent's is their profile's.
    func account(profilePath: String?, server: ProxyServer) -> String {
        let folder = Self.folder(profilePath)
        lock.lock()
        defer { lock.unlock() }
        return Self.account(folder: owners[folder] ?? folder, server: server.credentialKey)
    }

    /// Nil removes them. `persist: false` keeps them in memory only (cra://debug in a test copy). False when the Keychain
    /// didn't take them: they work until Cra quits, and Settings says so.
    @discardableResult
    func save(_ credentials: ProxyCredentials?, profilePath: String?, server: ProxyServer, persist: Bool = true) -> Bool {
        let account = account(profilePath: profilePath, server: server)
        lock.lock()
        cache[account] = credentials
        lock.unlock()
        guard persist, !Self.isScripted else { return true }
        let match = Self.item(account)
        SecItemDelete(match as CFDictionary)
        guard let credentials, let data = try? JSONEncoder().encode([credentials.user, credentials.password]) else { return true }
        let value: [String: Any] = [kSecValueData as String: data, kSecAttrLabel as String: "Cra proxy \(server.credentialKey)"]
        var status = SecItemAdd(match.merging(value) { $1 } as CFDictionary, nil)
        // The old one stayed: another build of Cra made it, and macOS guards it for that one.
        if status == errSecDuplicateItem { status = SecItemUpdate(match as CFDictionary, value as CFDictionary) }
        if status != errSecSuccess { CraLog.note("proxy: Keychain refused the password (\(status))") }
        return status == errSecSuccess
    }

    /// The Keychain's copy for an address set again after another one, when there is one (loadAll read only those in use). Asks
    /// the Keychain, so on the main thread alone.
    func recall(profilePath: String?, server: ProxyServer) -> ProxyCredentials? {
        if let known = credentials(profilePath: profilePath, host: server.host, port: server.port) { return known }
        guard !Self.isScripted else { return nil }
        let account = account(profilePath: profilePath, server: server)
        guard let found = Self.read(account) else { return nil }
        lock.lock()
        cache[account] = found
        lock.unlock()
        return found
    }

    private static func item(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    private static func read(_ account: String) -> ProxyCredentials? {
        var data: CFTypeRef?
        let one = item(account).merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        let status = SecItemCopyMatching(one as CFDictionary, &data)
        guard status == errSecSuccess, let d = data as? Data, let pair = try? JSONDecoder().decode([String].self, from: d), pair.count == 2 else {
            if status != errSecItemNotFound { CraLog.note("proxy: Keychain didn't hand the password out (\(status))") }
            return nil
        }
        return ProxyCredentials(user: pair[0], password: pair[1])
    }

    /// A scripted copy of Cra (scenarios) keeps out of the Keychain, where the passwords are the person's own.
    private static let isScripted = ProcessInfo.processInfo.environment["CRA_COMMAND_FILE"] != nil

    /// The saved items of the proxies in use, read into memory. Called once from main.swift before Chromium starts. A scripted copy has the one
    /// its CRA_TEST_PROXY_SIGN_IN names: "<profile folder> http://<host>:<port> <user>:<password>".
    func loadAll() {
        if Self.isScripted {
            let parts = (ProcessInfo.processInfo.environment["CRA_TEST_PROXY_SIGN_IN"] ?? "").split(separator: " ").map(String.init)
            guard parts.count == 3, case .server(let server, _) = ProxySetting.parse(parts[1]), let colon = parts[2].firstIndex(of: ":") else { return }
            lock.lock()
            cache[Self.account(folder: parts[0], server: server.credentialKey)] = ProxyCredentials(
                user: String(parts[2][..<colon]), password: String(parts[2][parts[2].index(after: colon)...]))
            lock.unlock()
            return
        }
        let list: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service,
                                   kSecMatchLimit as String: kSecMatchLimitAll, kSecReturnAttributes as String: true]
        var result: CFTypeRef?
        guard SecItemCopyMatching(list as CFDictionary, &result) == errSecSuccess, let items = result as? [[String: Any]] else { return }
        var loaded: [String: ProxyCredentials] = [:]
        for account in items.compactMap({ $0[kSecAttrAccount as String] as? String }) {
            // "Profile 6AA6… 203.0.113.7:7277": the folder's name can have a space, the proxy's address can't.
            guard let space = account.lastIndex(of: " ") else { continue }
            guard Self.isInUse(server: String(account[account.index(after: space)...]), folder: String(account[..<space])) else { continue }
            loaded[account] = Self.read(account)
        }
        lock.lock()
        cache.merge(loaded) { current, _ in current }
        lock.unlock()
    }

    /// Whether the profile's own files name this proxy. After an update of Cra macOS asks the person before it hands an item
    /// out, and about a proxy left behind months ago nobody would know why.
    private static func isInUse(server: String, folder: String) -> Bool {
        let folder = AppPaths.chromiumCache.appendingPathComponent(folder, isDirectory: true)
        let files = ProxySetting.preferencesFiles.compactMap { try? Data(contentsOf: folder.appendingPathComponent($0)) }
        guard case .server(let now) = ProxySetting(preferencesFiles: files) else { return false }
        return now.credentialKey == server
    }
}

/// The network side of Settings ▸ Profiles ▸ Proxy and Settings ▸ Privacy ▸ "Exit IP" (not in Arc):
/// each profile's proxy, the WebRTC policy that follows it, the exit address in the menu bar and
/// the time zone pages see. The decisions are CraCore's (ProxySetting, WebRTCIPHandling, ExitIPInfo,
/// ExitTimeZone); this wires them to Chromium and macOS.
@MainActor
@Perceptible
final class NetworkPrivacy {
    static let shared = NetworkPrivacy()

    /// Whether macOS sends web traffic through a proxy (System Settings, or Clash and the like).
    private(set) var systemProxyOn = false
    /// Each checked profile's exit address, by profile path ("" is Default).
    private(set) var states: [String: ExitIPState] = [:]
    /// The last "Exit IP changed from … to …" per profile, with when.
    private(set) var lastChange: [String: (text: String, at: Date)] = [:]
    /// Bumped when a profile's proxy, WebRTC policy or time zone changes, so Settings reads them again.
    private(set) var proxyGeneration = 0

    @PerceptionIgnored private weak var store: SidebarStore?
    @PerceptionIgnored private var started = false
    @PerceptionIgnored private var clock: Scheduler = LiveScheduler.shared
    @PerceptionIgnored private var checkTimer: ScheduledWork?
    @PerceptionIgnored private var systemProxyTimer: ScheduledWork?
    /// The lookup service turned Cra down, or has trouble of its own, for these profiles: what it said, and when Cra asks again.
    private(set) var turnedDown: [String: (status: Int, next: Date)] = [:]
    /// When each way out is asked about again.
    @PerceptionIgnored private var schedule = ExitIPSchedule()
    /// The lookup under way for each way out, by number: an answer that comes after its time isn't that one's.
    @PerceptionIgnored private var inFlight: [ExitRoute: Int] = [:]
    @PerceptionIgnored private var lookups = 0
    /// Who else waits for a lookup under way (the privacy check).
    @PerceptionIgnored private var waiting: [ExitRoute: [(ExitIPInfo?) -> Void]] = [:]
    /// What Cra has seen of the proxies: which of them want a password, and which password they no longer take.
    @PerceptionIgnored private lazy var signIns = Self.signInFile.load { ProxySignIn.Memory() }
    /// Passwords typed since Cra started, by account: one that is turned away is a typing error, not an old password.
    @PerceptionIgnored private var typed: Set<String> = []
    /// The accounts the person said Not Now for. Left alone until Cra starts again or the proxy or its password is set anew.
    @PerceptionIgnored private var declined: Set<String> = []
    /// The accounts whose password the Keychain didn't take: it is gone when Cra quits.
    private(set) var unsaved: Set<String> = []
    /// Loads the pages again that stand at the proxy's "sign in first" (AppDelegate).
    @PerceptionIgnored var reloadTurnedAway: (_ profilePath: String?, _ incognito: Bool) -> Void = { _, _ in }
    /// The proxies of profiles Chromium hasn't loaded, from their files.
    @PerceptionIgnored private var saved: [String: ProxySetting] = [:]
    /// The paths of the folders that go with a profile (ProxyOwner), as Chromium came to load them.
    @PerceptionIgnored private var followers: Set<String> = []
    @PerceptionIgnored private let network = NWPathMonitor()
    @PerceptionIgnored private var isOnline = true
    @PerceptionIgnored private var menuItem: ExitIPMenuItem?
    /// The profile of the space in front (nil is Default); set by AppDelegate.
    @PerceptionIgnored var frontProfile: () -> String? = { nil }
    @PerceptionIgnored var openPrivacySettings: () -> Void = {}

    private init() {}

    private static func key(_ path: String?) -> String { path ?? "" }

    /// From main.swift, before Chromium starts: the WebRTC policy and proxy sign-in must be in place
    /// before the first profile loads and its first page asks for anything.
    func install(store: SidebarStore) {
        self.store = store
        ProxyCredentialStore.shared.loadAll()
        systemProxyOn = Self.readSystemProxy()
        CraEngineRuntime.setWebRTCPolicyResolver { json in
            MainActor.assumeIsolated { NetworkPrivacy.shared.webRTCPolicy(proxyJSON: json) }
        }
        CraEngineRuntime.setProxyCredentialsHandler(ProxyCredentialStore.chromiumHandler())
        CraEngineRuntime.setFollowedProxyResolver { path in
            MainActor.assumeIsolated { NetworkPrivacy.shared.followedProxy(path: path) }
        }
        CraEngineRuntime.setProxySignInResolver { json, path in
            MainActor.assumeIsolated { NetworkPrivacy.shared.signInPlan(proxyJSON: json, profilePath: path) }
        }
        CraEngineRuntime.setProxySignInAsker { path, incognito, json, attempt, answer in
            MainActor.assumeIsolated { NetworkPrivacy.shared.askForPassword(profilePath: path, proxyJSON: json, attempt: attempt, answer: answer) }
        }
        CraEngineRuntime.setProxySignInOutcomeHandler { path, incognito, json, outcome in
            MainActor.assumeIsolated { NetworkPrivacy.shared.signedIn(profilePath: path, incognito: incognito, proxyJSON: json, outcome: outcome) }
        }
        CraEngineRuntime.setProcessTimeZoneResolver {
            MainActor.assumeIsolated { NetworkPrivacy.shared.processTimeZone() }
        }
        for (key, info) in Self.cachedInfos() { states[key] = .known(info) }
        // The first page loads before start(clock:).
        applyTimeZones()
        wireRoutes()
    }

    /// Whatever else draws a site's pages or asks a site for something goes the way the profile's Chromium pages go. Each has
    /// a seam for it, and without a proxy of the profile's own goes as it always did.
    private func wireRoutes() {
        WebKitStores.proxyInUse = { NetworkPrivacy.shared.proxyInUse(profilePath: $0) }
        WebKitStores.proxySignIn = { ProxyCredentialStore.shared.credentials(profilePath: $0, host: $1.host, port: $1.port) }
        if CraMonterey.websiteDataStoresTakeProxies {
            WebKitStores.makeProxied = { CraMonterey.websiteDataStore(withProxy: $0, cookieFile: $1) as! WKWebsiteDataStore }
        }
        PageEngines.webKitGoes = { WebKitStores.route(profilePath: $0, incognito: $1) != .chromiumOnly }
        SiteIconLoader.route = { ProfileRoute.session($0, profilePath: $1) }
        SiteIconLoader.isUp = { CraEngineRuntime.loadState(ofProfile: $0) == 2 || !NetworkPrivacy.shared.hasOwnProxy(profilePath: $0) }
        ProfileLoads.add { _ in
            SiteIconLoader.shared.profileCameUp()
            NetworkPrivacy.shared.profileCameUp()
        }
        BrowserManager.proxyTurnedPageAway = { NetworkPrivacy.shared.pageTurnedAway(profilePath: $0) }
        SearchSuggestions.route = { ProfileRoute.session($0, profilePath: $1) }
        LinkSummaryImageFetch.route = { ProfileRoute.configuration($0, profilePath: $1) }
        BrowserManager.browsingDataCleared = { NetworkPrivacy.shared.signInAgainAfterClearing() }
    }

    /// From AppDelegate's bootstrap: settings, macOS's proxy and the exit address, live.
    func start(clock: Scheduler) {
        guard !started, let store else { return }
        started = true
        self.clock = clock
        observeChanges(of: { [store] in store.settings.webRTCAlwaysProxied }) { [weak self] _ in
            CraEngineRuntime.refreshWebRTCPolicy()
            self?.proxyGeneration += 1
        }
        observeChanges(of: { [store] in store.settings.exitIPInMenuBar }) { [weak self] on in
            self?.showMenuItem(on)
            self?.schedule.shownChanged(on, now: clock.now)
        }
        observeChanges(of: { [store] in [store.settings.exitIPInMenuBar, store.settings.matchTimeZoneToExitIP] }) { [weak self] _ in
            self?.restartChecks()
        }
        observeChanges(of: { [store] in store.settings.exitIPLookupURL }) { [weak self] _ in self?.checkAll() }
        CraEngineRuntime.setProxyChangeHandler {
            MainActor.assumeIsolated {
                NetworkPrivacy.shared.proxyGeneration += 1
                NetworkPrivacy.shared.identity = nil
                WebKitBrowser.leaveOldRoutes()
                NetworkPrivacy.shared.forgetLookups()
                NetworkPrivacy.shared.checkAll()
            }
        }
        // CFNetwork has no change notification: macOS's proxy is read every few seconds, which costs
        // a dictionary copy.
        systemProxyTimer = clock.every(3) { NetworkPrivacy.shared.pollSystemProxy() }
        network.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            MainActor.assumeIsolated { NetworkPrivacy.shared.networkChanged(online: online) }
        }
        network.start(queue: .main)
    }

    // MARK: WebRTC

    func webRTCPolicy(proxyJSON: String?) -> String {
        WebRTCIPHandling.policy(proxy: ProxySetting(prefJSON: proxyJSON), systemProxyOn: systemProxyOn,
                                alwaysProxied: store?.settings.webRTCAlwaysProxied ?? false)
    }

    /// Whether pages in Safari's engine may make peer connections. WebKit's go around any proxy (WebKitBrowser), so not for a
    /// profile with one of its own, nor with "Keep WebRTC behind the proxy" on. macOS's proxy alone leaves them as they were.
    func allowsPeerConnectionsInWebKit(profilePath: String?) -> Bool {
        WebRTCIPHandling.policy(proxy: proxyInUse(profilePath: profilePath), systemProxyOn: false,
                                alwaysProxied: store?.settings.webRTCAlwaysProxied ?? false) != WebRTCIPHandling.proxiedOnly
    }

    static func readSystemProxy() -> Bool {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else { return false }
        return SystemProxy.isOn(settings)
    }

    private func pollSystemProxy() {
        let on = Self.readSystemProxy()
        guard on != systemProxyOn else { return }
        systemProxyOn = on
        CraLog.note("proxy: macOS proxy \(on ? "on" : "off")")
        CraEngineRuntime.refreshWebRTCPolicy()
        forgetLookups()
        checkAll()
    }

    // MARK: Proxy

    /// A profile's proxy as Chromium holds it now (nil profilePath is Default). .system until it loads.
    func proxy(profilePath: String?) -> ProxySetting {
        _ = proxyGeneration
        return ProxySetting(prefJSON: CraEngineRuntime.preference(ProxySetting.pref, forProfile: profilePath))
    }

    /// The folder of the profile whose proxy `profilePath`'s pages go through, nil when that is its own.
    private func owner(of profilePath: String?) -> String? {
        guard let profilePath, let store else { return nil }
        let folder = URL(fileURLWithPath: profilePath).lastPathComponent
        guard let owner = ProxyOwner.owner(ofFolder: folder, containers: store.tabContainers, profiles: store.profiles) else { return nil }
        // The proxy's password with it, also for a page in Safari's engine, which is there without Chromium loading the folder.
        ProxyCredentialStore.shared.setOwner(owner, ofFolder: folder)
        return owner
    }

    private static func path(ofFolder folder: String) -> String? {
        folder == ProxyOwner.defaultFolder ? nil : AppPaths.chromiumCache.appendingPathComponent(folder, isDirectory: true).path
    }

    /// The proxy the profile's pages go through, also before Chromium has loaded it, when its files say.
    func proxyInUse(profilePath: String?) -> ProxySetting {
        let path: String? = owner(of: profilePath).map { Self.path(ofFolder: $0) } ?? profilePath
        if CraEngineRuntime.loadState(ofProfile: path) == 2 { return proxy(profilePath: path) }
        let key = Self.key(path)
        if let known = saved[key] { return known }
        let folder = path.map { URL(fileURLWithPath: $0) } ?? AppPaths.chromiumCache.appendingPathComponent(ProxyOwner.defaultFolder)
        let setting = ProxySetting(preferencesFiles: ProxySetting.preferencesFiles.compactMap { try? Data(contentsOf: folder.appendingPathComponent($0)) })
        saved[key] = setting
        return setting
    }

    /// Whether the profile has a proxy of its own: then nothing asked for its pages may go by this Mac's own route.
    func hasOwnProxy(profilePath: String?) -> Bool { proxyInUse(profilePath: profilePath).isProxied == true }

    /// CraEngineRuntime.setFollowedProxyResolver: the owner's `proxy`, for a folder that goes with a profile. Its password
    /// (owner(of:)) and time zone come along, in time for the folder's first page.
    private func followedProxy(path: String) -> String? {
        guard let owner = owner(of: path) else { return nil }
        followers.insert(path)
        applyTimeZone(path: path)
        let ownerPath = Self.path(ofFolder: owner)
        if let live = CraEngineRuntime.preference(ProxySetting.pref, forProfile: ownerPath) { return live }
        let saved = proxyInUse(profilePath: ownerPath)
        // An extension's proxy, a script or rules: only the profile's own Chromium can tell them. The folder went straight out.
        if case .other = saved, let ownerPath {
            DispatchQueue.main.async { CraEngineRuntime.loadProfile(ownerPath) }
            return ""
        }
        return saved.prefJSON ?? #"{"mode":"system"}"#
    }

    /// Writes the profile's `proxy` pref, and the password for a server (nil credentials remove any).
    /// False when Chromium refused it: the profile hasn't loaded, or a policy holds the pref.
    @discardableResult
    func setProxy(_ setting: ProxySetting, credentials: ProxyCredentials?, profilePath: String?, persistCredentials: Bool = true) -> Bool {
        if case .server(let server) = setting {
            declined.remove(ProxyCredentialStore.shared.account(profilePath: profilePath, server: server))
            keep(credentials, profilePath: profilePath, server: server, persist: persistCredentials)
        }
        let before = CraEngineRuntime.preference(ProxySetting.pref, forProfile: profilePath)
        let ok: Bool
        if let json = setting.prefJSON {
            ok = CraEngineRuntime.setPreference(ProxySetting.pref, json: json, forProfile: profilePath)
        } else {
            ok = CraEngineRuntime.resetPreference(ProxySetting.pref, forProfile: profilePath)
        }
        CraLog.note("proxy: \(ok ? "set" : "refused") \(Self.logSummary(setting))\(credentials == nil ? "" : " with a password")")
        proxyGeneration += 1
        // The same proxy with another password: no pref changed, so nothing else hears of it.
        if CraEngineRuntime.preference(ProxySetting.pref, forProfile: profilePath) == before { CraEngineRuntime.signInToProxies(holdingPages: true) }
        return ok
    }

    /// The log names the kind of proxy, never its address.
    private static func logSummary(_ setting: ProxySetting) -> String {
        switch setting {
        case .system: return "system"
        case .direct: return "direct"
        case .server(let s): return s.scheme.rawValue
        case .other: return "other"
        }
    }

    /// Cra started before the network was up (a login item): the profiles' sign-in had no proxy to go to, and nobody answered
    /// where the address is.
    private func networkChanged(online: Bool) {
        if online, !isOnline {
            CraEngineRuntime.signInToProxies(holdingPages: false)
            checkAll()
        }
        isOnline = online
    }

    /// Chromium has loaded a profile: Settings can read and change its proxy, and its exit address is known or asked for.
    private func profileCameUp() {
        proxyGeneration += 1
        checkDue()
    }

    /// Settings ▸ Profiles shows this profile's proxy, which only its loaded Chromium knows and changes. A new profile had to open
    /// a page for that, by the way out it was about to be taken off.
    func load(profilePath: String?) {
        guard let profilePath, CraEngineRuntime.loadState(ofProfile: profilePath) == 0 else { return }
        CraEngineRuntime.loadProfile(profilePath)
    }

    // MARK: Signing in to a proxy

    private static let signInFile = JSONStore<ProxySignIn.Memory>("proxy-sign-in.json")

    /// CraEngineRuntime.setProxySignInResolver, by ProxySignIn.plan.
    private func signInPlan(proxyJSON: String?, profilePath: String?) -> [String: Any]? {
        let proxy = ProxySetting(prefJSON: proxyJSON)
        guard case .server(let server) = proxy else { return nil }
        let account = ProxyCredentialStore.shared.account(profilePath: profilePath, server: server)
        let saved = ProxyCredentialStore.shared.credentials(profilePath: profilePath, host: server.host, port: server.port)
        let plan = ProxySignIn.plan(proxy: proxy, saved: saved != nil, account: account, memory: signIns)
        let patience = ProxySignIn.patience(plan, server: server.credentialKey, memory: signIns)
        switch plan {
        case .none: return nil
        case .give:
            guard let saved else { return nil }
            return ["identity": [server.credentialKey, saved.user, saved.password].joined(separator: "\n"), "patience": patience]
        case .ask: return declined.contains(account) ? nil : ["asks": true, "patience": patience]
        }
    }

    /// CraEngineRuntime.setProxySignInAsker: the proxy wants a password, and Cra has none it takes. Pages wait for the answer.
    private func askForPassword(profilePath: String?, proxyJSON: String, attempt: Int, answer: @escaping ([String]?) -> Void) -> (() -> Void)? {
        guard case .server(let server) = ProxySetting(prefJSON: proxyJSON) else { answer(nil); return nil }
        let account = ProxyCredentialStore.shared.account(profilePath: profilePath, server: server)
        let reason: ProxyPasswordPrompt.Reason = attempt > 1 || signIns.turnedAway.contains(account) && typed.contains(account) ? .notTaken
            : signIns.turnedAway.contains(account) ? .noLongerTaken : .wanted
        return ask(account, server: server, profilePath: profilePath, reason: reason) { [self] credentials in
            guard let credentials else {
                declined.insert(account)
                // What the proxy has just turned away isn't kept.
                if attempt > 1 { keep(nil, profilePath: profilePath, server: server) }
                return answer(nil)
            }
            keep(credentials, profilePath: profilePath, server: server)
            answer([credentials.user, credentials.password])
        }
    }

    /// Settings ▸ Profiles ▸ Proxy's Add… and Change…. The proxy says whether it takes them (signedIn).
    func typePassword(profilePath: String?) {
        guard case .server(let server) = proxy(profilePath: profilePath) else { return }
        let account = ProxyCredentialStore.shared.account(profilePath: profilePath, server: server)
        ask(account, server: server, profilePath: profilePath, reason: .change) { [self] credentials in
            guard let credentials else { return }
            keep(credentials, profilePath: profilePath, server: server)
            CraEngineRuntime.signInToProxies(holdingPages: true)
        }
    }

    /// Remove beside it: Chromium forgets the sign-in, and Cra doesn't ask for another at once.
    func removePassword(profilePath: String?) {
        guard case .server(let server) = proxy(profilePath: profilePath) else { return }
        keep(nil, profilePath: profilePath, server: server)
        declined.insert(ProxyCredentialStore.shared.account(profilePath: profilePath, server: server))
        CraLog.note("proxy: password removed")
        CraEngineRuntime.signInToProxies(holdingPages: false)
    }

    @discardableResult
    private func ask(_ account: String, server: ProxyServer, profilePath: String?, reason: ProxyPasswordPrompt.Reason,
                     then: @escaping (ProxyCredentials?) -> Void) -> () -> Void {
        let user = ProxyCredentialStore.shared.credentials(profilePath: profilePath, host: server.host, port: server.port)?.user
        let owner = owner(of: profilePath) ?? profilePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ProxyOwner.defaultFolder
        return ProxyPasswordPrompt.shared.ask(.init(account: account, server: server, profile: profileName(ofFolder: owner), reason: reason,
                                                    user: user ?? ""), then: then)
    }

    private func profileName(ofFolder folder: String) -> String {
        guard let store else { return folder }
        return store.profileName(store.profiles.first { $0.directoryName == folder }?.id)
    }

    /// A password for the profile's proxy, or none any more: kept, and whether the proxy takes it isn't known.
    private func keep(_ credentials: ProxyCredentials?, profilePath: String?, server: ProxyServer, persist: Bool = true) {
        let account = ProxyCredentialStore.shared.account(profilePath: profilePath, server: server)
        let saved = ProxyCredentialStore.shared.save(credentials, profilePath: profilePath, server: server, persist: persist)
        if saved { unsaved.remove(account) } else { unsaved.insert(account) }
        if credentials == nil { typed.remove(account) } else { typed.insert(account) }
        if credentials != nil { declined.remove(account) }
        signIns.passwordChanged(account: account)
        saveSignIns()
        proxyGeneration += 1
    }

    /// CraEngineRuntime.setProxySignInOutcomeHandler.
    private func signedIn(profilePath: String?, incognito: Bool, proxyJSON: String, outcome: CraProxySignInOutcome) {
        guard case .server(let server) = ProxySetting(prefJSON: proxyJSON) else { return }
        let account = ProxyCredentialStore.shared.account(profilePath: profilePath, server: server)
        let name = incognito ? "incognito" : profilePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Default"
        guard let known = ProxySignIn.Outcome(rawValue: outcome.rawValue) else {
            CraLog.note("proxy sign-in \(name): not now")
            return
        }
        CraLog.note("proxy sign-in \(name): \(known)")
        signIns.note(known, server: server.credentialKey, account: account)
        saveSignIns()
        proxyGeneration += 1
        switch known {
        case .accepted:
            reloadTurnedAway(profilePath, incognito)
            // Its lookups met the proxy's 407 until now.
            if case .known = states[Self.key(profilePath)] {} else { checkAll() }
        case .turnedAway:
            // The next one asks (ProxySignIn.plan). On the next turn: this one is still being put away.
            DispatchQueue.main.async { CraEngineRuntime.signInToProxies(holdingPages: true) }
        case .notAsked, .unanswered: break
        }
    }

    /// BrowserManager: a page stands at the proxy's 407, under Chrome's prompt.
    private func pageTurnedAway(profilePath: String?) {
        guard case .server(let server) = proxyInUse(profilePath: profilePath), signIns.asks[server.credentialKey] != true else { return }
        signIns.pageWasAsked(server: server.credentialKey)
        saveSignIns()
        proxyGeneration += 1
    }

    private func saveSignIns() { Self.signInFile.saveNow(signIns) }

    /// What the Proxy card says about the password.
    enum PasswordState: Equatable {
        case saved(user: String), turnedAway(user: String), onlyUntilQuit(user: String), wanted, none

        /// For the log, which names nobody.
        var word: String {
            switch self {
            case .saved: return "saved"
            case .turnedAway: return "turned away"
            case .onlyUntilQuit: return "only until quit"
            case .wanted: return "wanted"
            case .none: return "none"
            }
        }
    }

    func passwordState(profilePath: String?, server: ProxyServer) -> PasswordState {
        _ = proxyGeneration
        let account = ProxyCredentialStore.shared.account(profilePath: profilePath, server: server)
        guard let saved = ProxyCredentialStore.shared.credentials(profilePath: profilePath, host: server.host, port: server.port) else {
            return signIns.asks[server.credentialKey] == true ? .wanted : .none
        }
        if signIns.turnedAway.contains(account) { return .turnedAway(user: saved.user) }
        return unsaved.contains(account) ? .onlyUntilQuit(user: saved.user) : .saved(user: saved.user)
    }

    /// Chrome's Delete browsing data was pressed: it says neither what it does to the proxy's sign-in nor when it is done.
    func signInAgainAfterClearing() {
        for delay in [1.0, 5, 20] { clock.after(delay) { CraEngineRuntime.signInToProxies(holdingPages: false) } }
    }

    // MARK: Exit IP

    private var checking: Bool {
        guard let s = store?.settings else { return false }
        return s.exitIPInMenuBar || s.matchTimeZoneToExitIP
    }

    private func restartChecks() {
        checkTimer?.cancel()
        checkTimer = nil
        applyTimeZones()
        guard checking else { return }
        checkTimer = clock.every(ExitIPLookup.interval) { NetworkPrivacy.shared.checkDue() }
        checkDue()
    }

    /// The tab containers and agents' clean profiles Chromium has loaded.
    private var loadedFollowers: [String] { followers.filter { CraEngineRuntime.loadState(ofProfile: $0) == 2 } }

    /// Default and every profile Chromium has loaded.
    private var loadedProfiles: [String?] {
        guard let store else { return [nil] }
        let others = store.profiles.compactMap { store.profilePath(profile: $0.id) }.filter { CraEngineRuntime.loadState(ofProfile: $0) == 2 }
        return [nil] + others
    }

    /// The proxy, the network or the service changed: every way out is asked about now.
    func checkAll() {
        schedule.startOver()
        checkDue()
    }

    /// The menu's Check Now, and a space whose address isn't known yet.
    func check(_ path: String?) {
        if checking { lookUp(path) }
    }

    /// Asks about each way out whose time has come, once, however many profiles go by it (ExitIPSchedule).
    private func checkDue() {
        guard checking else { return }
        let ways = loadedProfiles.map { (path: $0, route: route($0)) }
        for due in schedule.due(ways.map(\.route), now: clock.now) {
            if let first = ways.first(where: { $0.route == due }) { lookUp(first.path) }
        }
        // A profile that has come up since takes what the others on its way know.
        for way in ways where states[Self.key(way.path)] == nil {
            guard let known = ways.lazy.compactMap({ $0.route == way.route ? self.knownInfo(Self.key($0.path)) : nil }).first else { continue }
            states[Self.key(way.path)] = .known(known)
            Self.cache(known, key: Self.key(way.path))
        }
        applyTimeZones()
    }

    /// How the profile's pages leave.
    private func route(_ path: String?) -> ExitRoute {
        let proxy = proxyInUse(profilePath: path)
        var user: String?
        if case .server(let s) = proxy { user = ProxyCredentialStore.shared.credentials(profilePath: path, host: s.host, port: s.port)?.user }
        return ExitRoute(proxy: proxy, user: user, profile: Self.key(path))
    }

    private func lookUp(_ path: String?, then: ((ExitIPInfo?) -> Void)? = nil) {
        guard let store, let url = ExitIPLookup.url(store.settings.exitIPLookupURL) else { then?(nil); return }
        let route = route(path)
        if let then { waiting[route, default: []].append(then) }
        guard inFlight[route] == nil else { return }
        lookups += 1
        let lookup = lookups
        inFlight[route] = lookup
        if states[Self.key(path)] == nil { states[Self.key(path)] = .checking }
        menuItem?.update()
        CraEngineRuntime.fetchURL(url.absoluteString, headers: ["Accept": "application/json"], profilePath: path) { status, _, _, body in
            MainActor.assumeIsolated { NetworkPrivacy.shared.finish(lookup, route: route, path: path, status: status, body: body) }
        }
        // Once connected Chromium waits for an answer without end: the address and the check's button stood still with it.
        clock.after(ExitIPLookup.patience) { NetworkPrivacy.shared.finish(lookup, route: route, path: path, status: 0, body: "") }
    }

    /// The way out has changed: what is still asked went the old way, and its answer would stand for the new one until the next
    /// check, the old address's time zone with it. A proxy that doesn't answer keeps one waiting longest.
    private func forgetLookups() {
        inFlight = [:]
        waiting = [:]
        turnedDown = [:]
        if identity?.isRunning == true { identity = nil }
    }

    private func finish(_ lookup: Int, route: ExitRoute, path: String?, status: Int, body: String) {
        guard inFlight[route] == lookup else { return }
        inFlight[route] = nil
        let info = (200..<300).contains(status) ? ExitIPInfo.parse(body) : nil
        let wait = schedule.asked(route, found: info != nil, status: status, shown: store?.settings.exitIPInMenuBar ?? false, now: clock.now)
        let failures = schedule.failuresInARow(route)
        // The proxy's own 407 is no word from the service.
        let answered = status > 0 && status != 407
        let name = path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Default"
        if info == nil { CraLog.note("exit ip \(name): no address (HTTP \(status)), \(failures) in a row, again in \(Int(wait)) s") }
        // Everyone who goes that way has this address.
        for sharer in Set(loadedProfiles.filter { self.route($0) == route }.map(Self.key) + [Self.key(path)]) {
            let old = knownInfo(sharer)
            let next = ExitIPState.after(states[sharer] ?? .unknown, result: info, failuresInARow: failures, answered: answered)
            if next != states[sharer] { states[sharer] = next }
            turnedDown[sharer] = info == nil && answered ? (status: status, next: clock.now.addingTimeInterval(wait)) : nil
            guard let info else { continue }
            if let change = ExitIPState.change(from: old, to: info) {
                lastChange[sharer] = (change, clock.now)
                CraLog.note("exit ip \(sharer.isEmpty ? "Default" : URL(fileURLWithPath: sharer).lastPathComponent): changed")
            }
            Self.cache(info, key: sharer)
        }
        applyTimeZones()
        menuItem?.update()
        waiting.removeValue(forKey: route)?.forEach { $0(info) }
    }

    /// cra://debug?exitIPLookups=<label>: how many were made since Cra started, and for how many ways out.
    var lookupsReadout: String { "\(lookups) for \(Set(loadedProfiles.map(route)).count) ways out of \(loadedProfiles.count) profiles" }

    func knownInfo(_ key: String) -> ExitIPInfo? {
        switch states[key] {
        case .known(let info): return info
        case .failed(let last): return last
        default: return nil
        }
    }

    // MARK: Privacy check

    /// Settings ▸ Privacy ▸ "Privacy check": whose pages were looked at, and what the lookup answered, nil when nothing did.
    struct Identity: Equatable {
        var profilePath: String?
        var isRunning: Bool
        var exit: ExitIPInfo?
    }

    private(set) var identity: Identity?

    /// Its button: the front space's profile looks its address up once, whether or not Cra keeps an eye on it by itself.
    func checkIdentity() {
        guard identity?.isRunning != true else { return }
        let path = frontProfile()
        identity = Identity(profilePath: path, isRunning: true, exit: nil)
        lookUp(path) { [weak self] info in self?.identity = Identity(profilePath: path, isRunning: false, exit: info) }
    }

    /// The last check's rows, the rest read as it is now, so what a row's button did shows at once.
    var identityRows: [IdentityCheck.Row] {
        guard let identity, !identity.isRunning else { return [] }
        let path = identity.profilePath
        let proxyJSON = CraEngineRuntime.preference(ProxySetting.pref, forProfile: path)
        let policy = CraEngineRuntime.preference(WebRTCIPHandling.pref, forProfile: path)
        let languages = CraEngineRuntime.preference(BrowserLanguages.pref, forProfile: path)
        return IdentityCheck.rows(IdentityCheck.Facts(
            exit: identity.exit, proxy: proxy(profilePath: path), systemProxyOn: systemProxyOn, bypassed: ProxySetting.bypassed(prefJSON: proxyJSON),
            pageTimeZone: CraEngineRuntime.timeZoneOverride(forProfile: path) ?? TimeZone.current.identifier,
            frameTimeZone: processTimeZone() ?? TimeZone.current.identifier,
            languages: languages.map { BrowserLanguages.codes($0) } ?? [],
            webRTCPolicy: policy?.trimmingCharacters(in: CharacterSet(charactersIn: "\"")), secureDNS: SecureDNSSetting.shared.inEffect))
    }

    /// The front space's profile, for the menu bar.
    var frontState: ExitIPState { states[Self.key(frontProfile())] ?? .unknown }

    // MARK: Time zone

    private func applyTimeZones() {
        var paths = Set(loadedProfiles.map(Self.key))
        paths.formUnion(states.keys)
        paths.formUnion(loadedFollowers)
        for key in paths { applyTimeZone(path: key.isEmpty ? nil : key) }
    }

    /// The zone every one of Chromium's processes takes for the Mac's (ExitTimeZone.forEveryProcess).
    private func processTimeZone() -> String? {
        let paths: [String?] = loadedProfiles + loadedFollowers.map { $0 }
        return ExitTimeZone.forEveryProcess(paths.map { CraEngineRuntime.timeZoneOverride(forProfile: $0) })
    }

    private func applyTimeZone(path: String?) {
        // A container's address is its profile's: they share the proxy.
        let from: String? = owner(of: path).map { Self.path(ofFolder: $0) } ?? path
        let zone = ExitTimeZone.override(enabled: store?.settings.matchTimeZoneToExitIP ?? false, info: knownInfo(Self.key(from)))
        if CraEngineRuntime.timeZoneOverride(forProfile: path) != zone {
            CraEngineRuntime.setTimeZoneOverride(zone, forProfile: path)
            proxyGeneration += 1
            CraLog.note("time zone \(path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Default"): \(zone ?? "the Mac's")")
        }
    }

    // MARK: Last known addresses

    /// The last address of each profile, so the time zone is right for the pages restored at launch, before the first check
    /// answers. In the data folder, whose profiles they are: in the app's defaults, where builds up to 21 Nov 2026 had them,
    /// a copy with a folder of its own overwrote the daily Cra's.
    private static let lastKnown = JSONStore<[String: ExitIPInfo]>("exit-ip.json")

    private static func cachedInfos() -> [String: ExitIPInfo] {
        lastKnown.load {
            guard AppPaths.supportDir == AppPaths.defaultSupportDir, let data = UserDefaults.standard.data(forKey: "exitIPLastKnown") else { return [:] }
            return (try? JSONDecoder().decode([String: ExitIPInfo].self, from: data)) ?? [:]
        }
    }

    private static func cache(_ info: ExitIPInfo, key: String) {
        var all = cachedInfos()
        guard all[key] != info else { return }
        all[key] = info
        lastKnown.saveNow(all)
    }

    // MARK: Menu bar

    private func showMenuItem(_ on: Bool) {
        if on, menuItem == nil { menuItem = ExitIPMenuItem(privacy: self) }
        if !on { menuItem?.remove(); menuItem = nil }
        menuItem?.update()
    }

    /// Called when the front space changes.
    func frontChanged() {
        if case .unknown = frontState { check(frontProfile()) }
        menuItem?.update()
    }

    /// cra://debug?exitIP=show: what the menu would say, address included.
    func debugDescription(profilePath: String?) -> String {
        let key = Self.key(profilePath)
        let state: String
        switch states[key] ?? .unknown {
        case .unknown: state = "unknown"
        case .checking: state = "checking"
        case .known(let i): state = "known \(i.ip) \(i.countryCode ?? "-") \(i.timeZone ?? "-")"
        case .failed(let last): state = "failed last=\(last?.ip ?? "-")"
        }
        let zone = CraEngineRuntime.timeZoneOverride(forProfile: profilePath) ?? "-"
        return "exit ip \(key.isEmpty ? "Default" : URL(fileURLWithPath: key).lastPathComponent): \(state) tz=\(zone) systemProxy=\(systemProxyOn ? 1 : 0)"
    }
}

/// Privacy ▸ "Show the exit IP in the menu bar": the front space's exit address with its country's
/// flag, and a menu with where it is, its network, the profile's proxy and WebRTC policy.
@MainActor
final class ExitIPMenuItem: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private unowned let privacy: NetworkPrivacy

    init(privacy: NetworkPrivacy) {
        self.privacy = privacy
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.button?.setAccessibilityLabel(L10n.tr("Exit IP"))
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func remove() { NSStatusBar.system.removeStatusItem(item) }

    func update() {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let title: String
        var color: NSColor?
        switch privacy.frontState {
        case .unknown, .checking: title = L10n.tr("Exit IP…")
        case .known(let info): title = info.menuTitle
        case .failed(let last):
            title = "⚠︎ " + (last?.ip ?? L10n.tr("Offline"))
            color = .systemRed
        }
        var attributes: [NSAttributedString.Key: Any] = [.font: font]
        if let color { attributes[.foregroundColor] = color }
        item.button?.attributedTitle = NSAttributedString(string: title, attributes: attributes)
        item.button?.toolTip = L10n.tr("The address websites see this space come from")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let path = privacy.frontProfile()
        let info = privacy.knownInfo(path ?? "")
        func line(_ text: String) {
            let i = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            i.isEnabled = false
            menu.addItem(i)
        }
        switch privacy.frontState {
        case .failed: line(L10n.tr("Can’t reach the lookup service: the proxy or the network is down."))
        case .unknown, .checking: line(L10n.tr("Checking…"))
        case .known: break
        }
        if let told = privacy.turnedDown[path ?? ""] {
            line(L10n.tr("The lookup service gave no answer (HTTP \(told.status)). Cra asks again at \(told.next.formatted(date: .omitted, time: .shortened))."))
        }
        if let info {
            menu.addItem(BlockMenuItem(title: L10n.tr("Copy \(info.ip)")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(info.ip, forType: .string)
            })
            if !info.place.isEmpty { line(L10n.tr("Location: \(info.place)")) }
            if let org = info.organization { line(L10n.tr("Network: \(org)")) }
            if let zone = info.timeZone {
                let matched = CraEngineRuntime.timeZoneOverride(forProfile: path) == zone
                line(matched ? L10n.tr("Time zone: \(zone) (pages use it)") : L10n.tr("Time zone: \(zone)"))
            }
        }
        if let change = privacy.lastChange[path ?? ""] {
            line(change.text + " (" + change.at.formatted(date: .omitted, time: .shortened) + ")")
        }
        menu.addItem(.separator())
        let proxy = privacy.proxy(profilePath: path)
        if proxy == .system {
            line(privacy.systemProxyOn ? L10n.tr("Proxy: macOS’s settings (on)") : L10n.tr("Proxy: macOS’s settings (none set)"))
        } else {
            line(L10n.tr("Proxy: \(proxy.summary)"))
        }
        let policy = privacy.webRTCPolicy(proxyJSON: CraEngineRuntime.preference(ProxySetting.pref, forProfile: path))
        line(policy == WebRTCIPHandling.proxiedOnly ? L10n.tr("WebRTC: kept behind the proxy") : L10n.tr("WebRTC: local address hidden"))
        menu.addItem(.separator())
        menu.addItem(BlockMenuItem(title: L10n.tr("Check Now")) { [privacy] in privacy.check(path) })
        menu.addItem(BlockMenuItem(title: L10n.tr("Privacy Settings…")) { [privacy] in privacy.openPrivacySettings() })
    }
}
