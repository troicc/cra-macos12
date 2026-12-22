import Foundation

/// Extensions of Manifest V2 on stock CEF (docs/macos12.md). Chromium 150 neither installs one nor lets one run; upstream
/// changes the engine for that (cef-patches/extensions-manifest-v2.patch). Chromium has a list of its own for the ones it
/// still lets through, empty as shipped, which is read from a feature's parameter: Cra puts in uBlock Origin, which Settings ▸
/// Privacy offers, and the extensions it loads from its own folder.
public enum ManifestV2Exceptions {
    /// The start-up feature for `ids`: Chromium knows each by the SHA-1 of its ID in capitals (HashedExtensionId).
    public static func feature(ids: [String], sha1: (Data) -> [UInt8]) -> String {
        let hashes = Set(ids).sorted().map { id in sha1(Data(id.utf8)).map { String(format: "%02X", $0) }.joined() }
        return "ExtensionManifestV2ExceptionList:mv2_exception_list/" + hashes.joined(separator: "%2C")
    }

    /// Whether `manifest` (manifest.json) is one Chromium 150 refuses: no version at all is version 1.
    public static func isRefused(manifest: Data) -> Bool {
        guard let object = (try? JSONSerialization.jsonObject(with: manifest)) as? [String: Any] else { return false }
        return (object["manifest_version"] as? Int ?? 1) < 3
    }
}
