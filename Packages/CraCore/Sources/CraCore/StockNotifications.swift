/// Sites' notifications on stock CEF (docs/macos12.md). macOS takes an app for one kind of notification client, and for good.
/// Notify Me makes Cra the newer kind (UNUserNotificationCenter) as it starts, while Chromium 150 posts through the older one:
/// macOS 12 refused every notification of a site ("Legacy client dk.kildahl.cra connecting to modern client", GitHub #1310).
public enum StockNotifications {
    /// Chromium's own switch for the newer center, off as shipped. Upstream's engine has one of Cra's
    /// (cra-notifications-modern-client.patch, ChromiumStartFeatures.modernNotifications).
    public static let modernCenter = "NewMacNotificationAPI"

    /// The start-up features for it: none where macOS can't name the app (ChromiumStartFeatures.notificationCenterUsable), since
    /// the newer center then raises an exception that ends Cra.
    public static func features(notificationCenterUsable usable: Bool) -> [String] { usable ? [modernCenter] : [] }
}
