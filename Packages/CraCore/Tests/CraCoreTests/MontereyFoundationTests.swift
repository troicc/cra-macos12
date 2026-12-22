import Foundation
import Testing
@testable import CraCore

/// macOS 13's URL parts, as the macOS 12 build spells them (Monterey/MontereyFoundation.swift).
@Suite struct MontereyFoundationTests {
    @Test func partsOfAnAddress() throws {
        let u = try #require(URL(string: "https://example.com/a%20b/c?q=x%20y#top"))
        #expect(u.host() == "example.com")
        #expect(u.host(percentEncoded: false) == "example.com")
        #expect(u.path() == "/a%20b/c")
        #expect(u.path(percentEncoded: false) == "/a b/c")
        #expect(u.query() == "q=x%20y")
        #expect(u.query(percentEncoded: false) == "q=x y")
        #expect(u.fragment() == "top")
    }

    @Test func anAddressWithoutAHostHasNone() throws {
        #expect(try #require(URL(string: "about:blank")).host() == nil)
        #expect(try #require(URL(string: "file:///tmp/x")).host() == nil)
    }
}
