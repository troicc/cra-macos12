import CraCore
import Foundation
import Testing

/// Pages in Safari's engine go the way the profile's Chromium pages go. They went straight around its proxy.
struct WebKitRouteTests {
    private func server(_ scheme: ProxyServer.Scheme) -> ProxyServer { ProxyServer(scheme: scheme, host: "203.0.113.7", port: 8080) }

    @Test func leavesAProfileWithoutAProxyAsItWas() {
        #expect(WebKitRoute(.system) == .asItComes)
        #expect(WebKitRoute(.direct) == .asItComes)
    }

    @Test func goesThroughTheProxiesWebKitKnows() {
        #expect(WebKitRoute(.server(server(.http))) == .server(server(.http)))
        #expect(WebKitRoute(.server(server(.socks5))) == .server(server(.socks5)))
    }

    /// Nothing goes around a proxy WebKit can't use: the page stays in Chromium.
    @Test func keepsTheRestInChromium() {
        #expect(WebKitRoute(.server(server(.https))) == .chromiumOnly)
        #expect(WebKitRoute(.server(server(.socks4))) == .chromiumOnly)
        #expect(WebKitRoute(.other("PAC script")) == .chromiumOnly)
    }

    @Test func namesTheServerAsCFNetworkDoes() {
        let http = WebKitRoute.connectionProxyDictionary(server(.http))
        #expect(http["HTTPProxy"] as? String == "203.0.113.7" && http["HTTPSProxy"] as? String == "203.0.113.7")
        #expect(http["HTTPPort"] as? Int == 8080 && http["HTTPSPort"] as? Int == 8080)
        #expect(http["HTTPEnable"] as? Int == 1 && http["HTTPSEnable"] as? Int == 1 && http["SOCKSEnable"] == nil)
        let socks = WebKitRoute.connectionProxyDictionary(server(.socks5))
        #expect(socks["SOCKSProxy"] as? String == "203.0.113.7" && socks["SOCKSPort"] as? Int == 8080 && socks["HTTPEnable"] == nil)
        // A dev server on this Mac is reached as Chromium reaches it, and nothing else is let around.
        let around = http["ExceptionsList"] as? [String] ?? []
        #expect(around.contains("localhost") && around.contains("127.0.0.1/8"))
        #expect(!around.contains { $0.contains("local") && !$0.contains("localhost") })
    }
}
