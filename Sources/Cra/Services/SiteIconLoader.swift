import AppKit
import ImageIO

/// A site's icon for a row that shows none: sidebar tabs and favorites on screen, command-bar rows for
/// the user's tabs, archive and history, and Library ▸ Boosts. Its home page's declared icons, then
/// /favicon.ico (CraCore SiteIcon), fetched from the page's own origin without cookies, in the order
/// SiteIconQueue gives, kept in the favicon cache under the site's key unless an icon got there first.
/// For a profile with a proxy of its own, through that proxy (`route`).
/// A row reading a section's key ("docs.google.com/spreadsheets") gets that section's page's icon (#909).
@MainActor
final class SiteIconLoader {
    static let shared = SiteIconLoader()
    private var queue = SiteIconQueue()
    private var waiting: [String: [() -> Void]] = [:]
    private var pumpQueued = false
    private weak var cache: FaviconCache?
    /// How long one site may hold a fetch slot, all its requests together.
    private let deadline: Duration
    /// The session a profile's requests go by: this one, or one through its proxy (NetworkPrivacy.install, ProfileRoute).
    static var route: (URLSession, _ profilePath: String?) -> URLSession = { session, _ in session }
    /// Whether that session gets an answer. With a proxy of its own a profile answers only once something has it loaded.
    static var isUp: (_ profilePath: String?) -> Bool = { _ in true }

    /// What one response may download: a home page's head is near its top, and an icon is small.
    nonisolated static let pageLimit = 512 * 1024, iconLimit = 1024 * 1024
    /// How many of a page's declared icons are tried, best first.
    nonisolated static let candidateLimit = 4

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 10
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/156.0.0.0 Safari/537.36"]
        return URLSession(configuration: c)
    }()

    init(deadline: Duration = .seconds(30)) { self.deadline = deadline }

    /// Asks for the icon of the row's site when SiteIconQueue says it may, once a launch, rows on screen
    /// first. It only queues: the fetches start on the next turn of the main loop, so a view may call it
    /// while it reads the cache. `done` runs when that fetch ends, stored or not.
    func want(_ row: SiteIconQueue.Row, into cache: FaviconCache, done: (() -> Void)? = nil) {
        self.cache = cache
        // Already stored for what it would fetch: a tab whose own icon file is gone, on a host whose icon is here.
        if let key = SiteIconQueue.key(for: row), cache.storedImage(key) != nil { return }
        guard queue.want(row) else { return }
        if let done, let key = SiteIconQueue.key(for: row) { waiting[key, default: []].append(done) }
        guard !pumpQueued else { return }
        pumpQueued = true
        DispatchQueue.main.async { MainActor.assumeIsolated { self.pump() } }
    }

    private func pump() {
        pumpQueued = false
        while let fetch = queue.next() {
            // Asked now it fails, and its rows keep their globe until Cra's next launch.
            guard Self.isUp(fetch.profilePath) else {
                queue.putOff(fetch)
                lookAgain()
                continue
            }
            let session = Self.route(self.session, fetch.profilePath)
            // Through a proxy the proxy looks names up: asked here, this network's DNS would hear of every site.
            let way = Way(session: session, looksNamesUp: session === self.session)
            Task {
                let png = await Self.icon(at: fetch.origin, way: way, deadline: deadline)
                queue.finished(fetch.host)
                // The engine's icon, or another source's, that arrived meanwhile stays.
                if let png, let image = NSImage(data: png), let cache, cache.storedImage(fetch.host) == nil {
                    cache.store(image, forKey: fetch.host)
                    CraLog.note("site icon for \(fetch.host) stored")
                }
                waiting.removeValue(forKey: fetch.host)?.forEach { $0() }
                pump()
            }
        }
    }

    /// A profile has loaded: the sites that waited for it are asked now.
    func profileCameUp() {
        guard queue.hasPutOff else { return }
        queue.askAgain()
        pump()
    }

    /// Default says nothing as it comes up, right after launch: a few looks, a second apart, then only profileCameUp.
    private func lookAgain() {
        guard looks > 0, !looking else { return }
        looks -= 1
        looking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            looking = false
            profileCameUp()
        }
    }
    private var looks = 20, looking = false

    /// How a site is asked.
    private struct Way: Sendable {
        let session: URLSession
        /// Whether each name is looked up on this Mac first, to keep a public page out of the local network (mayConnect).
        let looksNamesUp: Bool
    }

    /// The site's icon as a PNG at most 64 px on its long side, or nil once `deadline` has passed.
    private nonisolated static func icon(at origin: URL, way: Way, deadline: Duration) async -> Data? {
        await withTaskGroup(of: Data?.self) { group in
            group.addTask { await firstIcon(at: origin, way: way) }
            group.addTask { try? await Task.sleep(for: deadline); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// The first of the home page's best icons that is `isIcon` and FaviconCache.png reads, which refuses one
    /// claiming too many pixels before decoding it. A page that answers with an error still has
    /// /favicon.ico; a site that can't be reached is not asked again. Every request and redirect
    /// passes SiteIcon.mayFetch by name and mayConnect by address, so a public page's icons don't reach
    /// the local network.
    private nonisolated static func firstIcon(at origin: URL, way: Way) async -> Data? {
        let page: (data: Data, url: URL)?
        do { page = try await get(origin, for: origin, limit: pageLimit, way: way) } catch { return nil }
        let html = page.map { String(decoding: $0.data.prefix(pageLimit), as: UTF8.self) } ?? ""
        let candidates = SiteIcon.candidates(html: html, base: page?.url ?? origin).filter { SiteIcon.mayFetch($0, for: origin) }
        for url in candidates.prefix(candidateLimit) {
            guard !Task.isCancelled else { return nil }
            guard let data = try? await get(url, for: origin, limit: iconLimit, way: way)?.data, data.count <= iconLimit,
                  isIcon(data), let png = FaviconCache.png(data) else { continue }
            return png
        }
        return nil
    }

    /// Whether a site's bytes may be read as an icon (SiteIcon.isIcon), by the type ImageIO sniffs from
    /// their header: a favicon format, or SVG text. Not a PDF, camera RAW or another format ImageIO or
    /// AppKit would parse.
    nonisolated static func isIcon(_ data: Data) -> Bool {
        let type = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType)
        return SiteIcon.isIcon(imageType: type as String?, data: data)
    }

    /// A 2xx response's body, cut off past `limit` bytes, and the address it came from after redirects;
    /// nil for another status or a redirect `origin`'s site may not follow. Throws when the site can't be
    /// reached or `url` may not be fetched.
    private nonisolated static func get(_ url: URL, for origin: URL, limit: Int, way: Way) async throws -> (data: Data, url: URL)? {
        guard SiteIcon.mayFetch(url, for: origin) else { throw URLError(.cancelled) }
        if way.looksNamesUp {
            let reachable = await withCheckedContinuation { done in
                DispatchQueue.global(qos: .utility).async { done.resume(returning: mayConnect(url, for: origin)) }
            }
            guard reachable else { throw URLError(.cancelled) }
        }
        let body = Body(origin: origin, limit: limit, looksNamesUp: way.looksNamesUp)
        let task = way.session.dataTask(with: url)
        task.delegate = body
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { body.start(task, $0) }
        } onCancel: { task.cancel() }
    }

    /// Whether `url`'s host resolves only to addresses `origin`'s site may reach (SiteIcon.mayConnect), so a
    /// public-looking name that points into the local network is never asked. URLSession resolves the name
    /// again as it connects: a name that changes its answer in between still gets through, as it would for
    /// any request outside the engine. A name that doesn't resolve is left to URLSession to fail. Blocks on
    /// the resolver, so it runs off the main thread and off Swift's cooperative pool.
    nonisolated static func mayConnect(_ url: URL, for origin: URL) -> Bool {
        guard let host = url.host else { return false }
        return SiteIcon.mayConnect(to: addresses(of: host), for: origin)
    }

    /// The numeric addresses `host` resolves to ("192.168.1.1", "fe80::1%en0").
    nonisolated static func addresses(of host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list else { return [] }
        defer { freeaddrinfo(first) }
        return sequence(first: first) { $0.pointee.ai_next }.compactMap { a in
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a.pointee.ai_addr, a.pointee.ai_addrlen, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
            return String(cString: name)
        }
    }

    /// A response's body, collected in the chunks URLSession delivers; the download stops past `limit` bytes,
    /// and a redirect is followed only where `origin`'s site may fetch.
    private final class Body: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let origin: URL
        private let limit: Int
        private let looksNamesUp: Bool
        private let lock = NSLock()
        private var data = Data()
        private var full = false
        private var done: CheckedContinuation<(data: Data, url: URL)?, Error>?

        init(origin: URL, limit: Int, looksNamesUp: Bool) {
            self.origin = origin
            self.limit = limit
            self.looksNamesUp = looksNamesUp
        }

        func start(_ task: URLSessionDataTask, _ done: CheckedContinuation<(data: Data, url: URL)?, Error>) {
            lock.withLock { self.done = done }
            task.resume()
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            // Refused, the redirect itself is the response, and it is no 2xx.
            guard let to = request.url, SiteIcon.mayFetch(to, for: origin) else { completionHandler(nil); return }
            guard looksNamesUp else { completionHandler(request); return }
            let origin = origin
            DispatchQueue.global(qos: .utility).async { completionHandler(SiteIconLoader.mayConnect(to, for: origin) ? request : nil) }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            let over = lock.withLock {
                data.append(chunk)
                full = data.count > limit
                return full
            }
            if over { dataTask.cancel() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let (done, body, full) = lock.withLock { () -> (CheckedContinuation<(data: Data, url: URL)?, Error>?, Data, Bool) in
                defer { self.done = nil }
                return (self.done, self.data, self.full)
            }
            guard let http = task.response as? HTTPURLResponse, error == nil || full else {
                done?.resume(throwing: error ?? URLError(.badServerResponse))
                return
            }
            let url = http.url ?? task.originalRequest?.url
            guard (200..<300).contains(http.statusCode), let url else { done?.resume(returning: nil); return }
            done?.resume(returning: (body, url))
        }
    }
}
