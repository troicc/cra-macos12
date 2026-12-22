import CraEngine
import Foundation

/// The app's own requests for a site on behalf of a profile: its icon, a link's picture, a link card, the search engine's
/// suggestions. They go by URLSession, which follows macOS's proxy and knows nothing of the profile's own, so the site or
/// its network saw this Mac's address beside the proxy's. For a profile with a proxy of its own they are answered by its
/// Chromium instead (CraEngineRuntime.requestURL): through the proxy and never around it, with the user agent and languages
/// its pages have, and no cookies. Callers keep their URLSession with its limits, redirects and cancelling.
@MainActor
enum ProfileRoute {
    private struct Key: Hashable {
        let session: URLSession
        let profile: String
    }

    private static var routed: [Key: URLSession] = [:]

    /// `session` itself for a profile without a proxy of its own, else one like it that goes through the profile, kept with it
    /// for as long as Cra runs.
    static func session(_ session: URLSession, profilePath: String?) -> URLSession {
        guard NetworkPrivacy.shared.hasOwnProxy(profilePath: profilePath) else { return session }
        let key = Key(session: session, profile: profilePath ?? "")
        if let made = routed[key] { return made }
        let made = URLSession(configuration: configuration(session.configuration, profilePath: profilePath))
        routed[key] = made
        return made
    }

    /// The same for a session still to be made.
    static func configuration(_ base: URLSessionConfiguration, profilePath: String?) -> URLSessionConfiguration {
        guard NetworkPrivacy.shared.hasOwnProxy(profilePath: profilePath), let through = base.copy() as? URLSessionConfiguration else { return base }
        through.protocolClasses = [ProfileRequest.self]
        var headers: [AnyHashable: Any] = [ProfileRequest.profileHeader: profilePath.flatMap { $0.isEmpty ? nil : $0 } ?? ProfileRequest.defaultProfile]
        headers["Accept"] = base.httpAdditionalHeaders?["Accept"]
        through.httpAdditionalHeaders = headers
        return through
    }
}

/// One URLSession request answered by a profile's Chromium (ProfileRoute).
final class ProfileRequest: URLProtocol, @unchecked Sendable {
    /// Whose request it is: the one thing a session's configuration can tell its protocols. It stays in Cra.
    static let profileHeader = "X-Cra-Profile"
    static let defaultProfile = "Default"

    private let lock = NSLock()
    private var end: (() -> Void)?
    private var over = false
    /// The run loop URLSession started this on, where it wants to be told.
    private var loop: CFRunLoop?

    override class func canInit(with request: URLRequest) -> Bool { ["http", "https"].contains(request.url?.scheme?.lowercased() ?? "") }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        loop = CFRunLoopGetCurrent()
        guard let url = request.url, let profile = request.value(forHTTPHeaderField: Self.profileHeader) else { return fail(.cannotLoadFromNetwork) }
        // What the caller wants back. A page's other headers are Chromium's own.
        let headers = request.value(forHTTPHeaderField: "Accept").map { ["Accept": $0] }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.begin(url, headers: headers, profilePath: profile == Self.defaultProfile ? nil : profile) }
        }
    }

    override func stopLoading() {
        let end: (() -> Void)? = lock.withLock {
            over = true
            defer { self.end = nil }
            return self.end
        }
        if let end { DispatchQueue.main.async(execute: end) }
    }

    @MainActor
    private func begin(_ url: URL, headers: [String: String]?, profilePath: String?) {
        guard !lock.withLock({ over }) else { return }
        let end = CraEngineRuntime.requestURL(url.absoluteString, headers: headers, profilePath: profilePath, response: { status, headers in
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
            if (300..<400).contains(status), let to = headers.first(where: { $0.key.lowercased() == "location" })?.value,
               let next = URL(string: to, relativeTo: url)?.absoluteURL {
                // URLSession asks its delegate and starts another of these; this one has said all it has to say.
                var request = self.request
                request.url = next
                self.tell { $0.urlProtocol($1, wasRedirectedTo: request, redirectResponse: response) }
                self.fail(.cancelled)
            } else {
                self.tell { $0.urlProtocol($1, didReceive: response, cacheStoragePolicy: .notAllowed) }
            }
        }, data: { data in
            self.tell { $0.urlProtocol($1, didLoad: data) }
        }, done: { error in
            if error == 0 { self.tell { $0.urlProtocolDidFinishLoading($1) } } else { self.fail(.cannotConnectToHost) }
        })
        let late: Bool = lock.withLock {
            if !over { self.end = end }
            return over
        }
        if late { end() }
    }

    private func fail(_ code: URLError.Code) {
        tell { $0.urlProtocol($1, didFailWithError: URLError(code)) }
    }

    private func tell(_ what: @escaping (URLProtocolClient, URLProtocol) -> Void) {
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [self] in
            guard let client, !lock.withLock({ over }) else { return }
            what(client, self)
        }
        CFRunLoopWakeUp(loop)
    }
}
