import Foundation

/// How pages in Safari's engine (WebKitBrowser, docs/protected-media.md) reach the network for a profile. WebKit follows
/// macOS's proxy settings by itself and knows nothing of Chromium's `proxy` pref, so a page there went straight around the
/// profile's proxy, with the sign-in Cra copies over for a protected video.
public enum WebKitRoute: Equatable, Sendable {
    /// The profile has no proxy of its own: WebKit as it comes.
    case asItComes
    /// Through the profile's server.
    case server(ProxyServer)
    /// WebKit can't use what the profile has (a script, rules, SOCKS4, a proxy spoken to over TLS): the page stays in
    /// Chromium, behind the proxy, where a protected video may not play.
    case chromiumOnly

    public init(_ proxy: ProxySetting) {
        switch proxy {
        case .system, .direct: self = .asItComes
        case .server(let s) where s.scheme == .http || s.scheme == .socks5: self = .server(s)
        case .server, .other: self = .chromiumOnly
        }
    }

    /// The server as CFNetwork takes one (CFProxySupport.h). This Mac's own addresses go around it, as they do in Chromium.
    public static func connectionProxyDictionary(_ server: ProxyServer) -> [String: Any] {
        var d: [String: Any] = ["ExceptionsList": ["localhost", "*.localhost", "127.0.0.1/8", "::1", "169.254/16"]]
        for name in server.scheme == .socks5 ? ["SOCKS"] : ["HTTP", "HTTPS"] {
            d[name + "Enable"] = 1
            d[name + "Proxy"] = server.host
            d[name + "Port"] = server.port
        }
        return d
    }
}
