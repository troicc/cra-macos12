import Foundation
import Testing
@testable import CraCore

/// macOS 13's URL parts, as the macOS 12 build spells them (Monterey/MontereyFoundation.swift).
@Suite struct MontereyFoundationTests {
    @Test func partsOfAnAddress() throws {
        let u = try #require(URL(string: "https://example.com/a%20b/c?q=x%20y#top"))
        #expect(URLParts.host(u) == "example.com")
        #expect(URLParts.host(u, percentEncoded: false) == "example.com")
        #expect(URLParts.path(u) == "/a%20b/c")
        #expect(URLParts.path(u, percentEncoded: false) == "/a b/c")
        #expect(URLParts.query(u) == "q=x%20y")
        #expect(URLParts.query(u, percentEncoded: false) == "q=x y")
        #expect(URLParts.fragment(u) == "top")
    }

    @Test func anAddressWithoutAHostHasNone() throws {
        #expect(URLParts.host(try #require(URL(string: "about:blank"))) == nil)
        #expect(URLParts.host(try #require(URL(string: "file:///tmp/x"))) == nil)
    }

    /// A language by its parts, as macOS 13's Locale.Language: Chinese is told apart by script, named or by region.
    @Test func aLanguageByItsParts() {
        #expect(LanguageParts(identifier: "zh-Hans").script == LanguageParts(identifier: "zh_CN").script)
        #expect(LanguageParts(identifier: "zh-TW").script == .init(identifier: "Hant"))
        #expect(LanguageParts(identifier: "zh-Hant-HK").languageCode == .chinese)
        #expect(LanguageParts(identifier: "en-GB").languageCode == LanguageParts(identifier: "en").languageCode)
        #expect(LanguageParts(identifier: "en-GB").script == nil)
    }
}
