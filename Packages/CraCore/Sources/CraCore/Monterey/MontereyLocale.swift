import Foundation

// macOS 13's Locale.Language, for CraCore alone: the app hands Foundation's own to Apple's translation (macOS 15), which
// takes no other. MontereyFoundation.swift, which both build, therefore has only `Locale.language`.

/// A language by its parts, as far as CraCore reads them: "zh-Hant-TW" is Chinese in the traditional script.
struct LanguageParts: Equatable, Sendable {
    struct Code: Equatable, Sendable {
        let identifier: String
        static let chinese = Code(identifier: "zh")
    }
    struct Script: Equatable, Sendable { let identifier: String }

    let languageCode: Code?
    /// The script the tag names, or the one Chinese is written in where its region says; nil for any other language
    /// without one.
    let script: Script?

    init(identifier: String) {
        let parts = identifier.replacingOccurrences(of: "_", with: "-").split(separator: "-").map(String.init)
        let code = parts.first.map { $0.lowercased() }
        languageCode = code.flatMap { $0.isEmpty ? nil : Code(identifier: $0) }
        if let named = parts.dropFirst().first(where: { $0.count == 4 }) {
            script = Script(identifier: named.prefix(1).uppercased() + named.dropFirst().lowercased())
        } else if code == "zh" {
            let traditional = parts.dropFirst().contains { ["TW", "HK", "MO"].contains($0.uppercased()) }
            script = Script(identifier: traditional ? "Hant" : "Hans")
        } else {
            script = nil
        }
    }
}

extension Locale {
    typealias Language = LanguageParts
}

/// The URL parts of MontereyFoundation.swift by names of their own, for the tests: there Foundation's are in sight as well.
enum URLParts {
    static func host(_ url: URL, percentEncoded: Bool = true) -> String? { url.host(percentEncoded: percentEncoded) }
    static func path(_ url: URL, percentEncoded: Bool = true) -> String { url.path(percentEncoded: percentEncoded) }
    static func query(_ url: URL, percentEncoded: Bool = true) -> String? { url.query(percentEncoded: percentEncoded) }
    static func fragment(_ url: URL, percentEncoded: Bool = true) -> String? { url.fragment(percentEncoded: percentEncoded) }
}
