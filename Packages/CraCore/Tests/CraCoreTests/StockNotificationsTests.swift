import CraCore
import Testing

/// Sites' notifications on stock CEF (docs/macos12.md) go through the center Notify Me uses, or macOS refuses them.
struct StockNotificationsTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/1310"))
    func chromiumPostsThroughTheCenterNotifyMeUses() {
        #expect(StockNotifications.features(notificationCenterUsable: true) == ["NewMacNotificationAPI"])
    }

    /// Asked for where macOS can't read the bundle's identifier, that center ends Cra at every launch.
    @Test(.bug(id: "crash-notifications-no-bundle-id"))
    func aCraMacOSCantNameLeavesItAlone() {
        #expect(StockNotifications.features(notificationCenterUsable: false).isEmpty)
    }
}
