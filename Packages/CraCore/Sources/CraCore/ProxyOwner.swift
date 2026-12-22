import Foundation

/// Whose proxy the pages of a Chromium folder go through. A tab container (Settings ▸ Containers) and an agent's clean
/// profile are Chromium profiles of their own, with a `proxy` pref nobody set: beside a profile that has a proxy their pages
/// went straight out. A container goes with the profile it belongs to, and a clean profile with Default.
public enum ProxyOwner {
    public static let defaultFolder = "Default"

    /// The folder of the profile that `folder` goes with; nil when it is a profile, which has a setting of its own.
    public static func owner(ofFolder folder: String, containers: [TabContainer], profiles: [BrowserProfile]) -> String? {
        if let container = containers.first(where: { $0.directoryName == folder }) {
            return profiles.first { $0.id == container.profileID }?.directoryName ?? defaultFolder
        }
        // A container just removed may still have a page up.
        return folder.hasPrefix("Container ") || MCPCleanProfile.isFolder(folder) ? defaultFolder : nil
    }
}
