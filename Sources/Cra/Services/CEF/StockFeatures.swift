import CraEngine
import CryptoKit
import Foundation

/// What stock CEF (docs/macos12.md) is started with beside the bridge's own switches.
enum StockFeatures {
    /// `extensions`: the folders Chromium loads extensions from. Before CraEngineRuntime.initialize.
    static func atStart(extensions: [String]) -> [String] {
        let copies = extensions.compactMap { path -> String? in
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")), ManifestV2Exceptions.isRefused(manifest: data) else { return nil }
            let manifest = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            return ExtensionStore.chromiumID(key: manifest?["key"] as? String, folder: folder)
        }
        let notifies = ChromiumStartFeatures.notificationCenterUsable(bundleIdentifier: Bundle.main.bundleIdentifier, bundlePath: Bundle.main.bundlePath)
        return [ManifestV2Exceptions.feature(ids: [UBlockOrigin.extensionID, UBlockOrigin.webStoreID] + copies) { Array(Insecure.SHA1.hash(data: $0)) }]
            + StockNotifications.features(notificationCenterUsable: notifies)
    }
}
