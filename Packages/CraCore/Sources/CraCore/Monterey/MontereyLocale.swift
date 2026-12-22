import Foundation

// macOS 13's Locale.Language, for CraCore alone: the app hands Foundation's own to Apple's translation (macOS 15), which
// takes no other. MontereyFoundation.swift, which both build, therefore has only `Locale.language`.
extension Locale {
    /// A language by its parts, as far as CraCore reads them: "zh-Hant-TW" is Chinese in the traditional script.
    struct Language: Equatable, Sendable {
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
}

/// The same by a name of its own, for the tests: there Foundation's Locale.Language is in sight as well.
typealias LanguageParts = Locale.Language
