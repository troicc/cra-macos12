import Foundation

// macOS 13's spellings of what Foundation always had, for the macOS 12 build. The app has the same file
// (Support/Monterey/MontereyFoundation.swift is a link to this one): a module's own member wins over the SDK's.

extension URL {
    /// Parsed as it is, nothing escaped for it: CFURL's own parser, which takes no stray characters on any macOS.
    init?(string: String, encodingInvalidCharacters: Bool) {
        if encodingInvalidCharacters {
            self.init(string: string)
        } else {
            guard let url = CFURLCreateWithString(nil, string as CFString, nil) else { return nil }
            self = url as URL
        }
    }

    func host(percentEncoded: Bool = true) -> String? {
        let whole: String? = self.host
        guard let whole, !whole.isEmpty else { return nil }
        return percentEncoded ? whole : whole.removingPercentEncoding ?? whole
    }

    func path(percentEncoded: Bool = true) -> String {
        let decoded: String = self.path
        guard percentEncoded else { return decoded }
        return URLComponents(url: self, resolvingAgainstBaseURL: true)?.percentEncodedPath ?? decoded
    }

    func query(percentEncoded: Bool = true) -> String? {
        let whole: String? = self.query
        return percentEncoded ? whole : whole?.removingPercentEncoding ?? whole
    }

    func fragment(percentEncoded: Bool = true) -> String? {
        let whole: String? = self.fragment
        return percentEncoded ? whole : whole?.removingPercentEncoding ?? whole
    }
}

/// Locale's language by its parts, as macOS 13 has it: only what Cra reads.
struct LocaleLanguage {
    struct Code { let identifier: String }
    let languageCode: Code?
}

extension Locale {
    var language: LocaleLanguage {
        let code: String? = self.languageCode
        return LocaleLanguage(languageCode: code.map(LocaleLanguage.Code.init))
    }
}

extension URLComponents {
    init?(string: String, encodingInvalidCharacters: Bool) {
        if !encodingInvalidCharacters, CFURLCreateWithString(nil, string as CFString, nil) == nil { return nil }
        self.init(string: string)
    }

    /// The host as the address spells it: from macOS 13 Foundation turns a name of other letters into its ASCII form there.
    var encodedHost: String? {
        get {
            if #available(macOS 13.0, *) { return (self as NSURLComponents).encodedHost }
            return percentEncodedHost
        }
        set { percentEncodedHost = newValue }
    }
}
