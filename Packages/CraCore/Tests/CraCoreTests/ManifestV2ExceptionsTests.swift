import CraCore
import Foundation
import Testing

/// Manifest V2 on stock CEF (docs/macos12.md): Cra runs it (GitHub #228), uBlock Origin first of all.
struct ManifestV2ExceptionsTests {
    /// The feature as --enable-features takes it: capitals, a comma as %2C, each extension once and in a fixed order.
    @Test(.bug("https://github.com/crabrowser/cra/issues/228"))
    func theListIsAFeaturesParameter() {
        let feature = ManifestV2Exceptions.feature(ids: ["b", "a", "b"]) { Array($0) + [0xAB, 0x0C] }
        #expect(feature == "ExtensionManifestV2ExceptionList:mv2_exception_list/61AB0C%2C62AB0C")
    }

    @Test func onlyOldManifestsAreRefused() {
        #expect(ManifestV2Exceptions.isRefused(manifest: Data(#"{"manifest_version": 2, "name": "x"}"#.utf8)))
        #expect(ManifestV2Exceptions.isRefused(manifest: Data(#"{"name": "x"}"#.utf8)))
        #expect(!ManifestV2Exceptions.isRefused(manifest: Data(#"{"manifest_version": 3}"#.utf8)))
        #expect(!ManifestV2Exceptions.isRefused(manifest: Data("no manifest".utf8)))
    }
}
