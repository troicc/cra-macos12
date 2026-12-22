import Foundation

/// The commands and Settings rows that only Cra's own Chromium engine can do something for. On stock CEF (macOS 12,
/// docs/macos12.md) they aren't there, rather than there and dead.
public struct EngineOffers: Equatable, Sendable {
    private let ownEngine: Bool

    public init(ownEngine: Bool) { self.ownEngine = ownEngine }

    /// A command by its key action. Installing a site as an app is Chrome's, with a launcher Cra's engine adds to.
    public func command(_ id: String) -> Bool { ownEngine || id != "installApp" }

    /// Sites installed as apps, and where their links go.
    public var installedApps: Bool { ownEngine }

    /// Whole pages translated, by Google or on the Mac. Selected text is macOS's own Translate, on any engine.
    public var pageTranslation: Bool { ownEngine }

    /// An extension from the Web Store removed from its toolbar menu; without it chrome://extensions does.
    public var extensionRemoval: Bool { ownEngine }

    /// Cra's list of the sites that open links of other apps; without it chrome://settings/handlers has them.
    public var linkHandlerList: Bool { ownEngine }

    /// Whether Settings has the row a search finds.
    public func shows(_ entry: SettingsEntry) -> Bool {
        if entry.tab == .privacy, entry.section == "Translation" || entry.title == "Translation" { return pageTranslation }
        if entry.section == "Links", ["Sites installed as apps", "Links to other sites in apps"].contains(entry.title) { return installedApps }
        return true
    }
}
