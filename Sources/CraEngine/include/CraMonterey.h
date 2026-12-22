// What macOS 12 and 13 do differently under Cra's windows, put right once for every view (docs/macos12.md).
#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

__attribute__((visibility("default"))) @interface CraMonterey : NSObject
/// Before the first window. Does nothing on macOS 14 and later.
+ (void)install;
/// Whether `view` reports no safe area (macOS 13.3's NSHostingView.safeAreaRegions = []).
+ (void)setIgnoresSafeArea:(BOOL)ignores forView:(NSView *)view;
+ (BOOL)ignoresSafeArea:(NSView *)view;
/// macOS 12's login items list (System Preferences ▸ Users & Groups), where SMAppService does not exist yet.
@property (class, nonatomic, readonly) BOOL launchesAtLogin;
+ (BOOL)setLaunchesAtLogin:(BOOL)on;
/// Whether macOS moves `window` for a press at `point` (in its coordinates): the shape AppKit last gave the window server.
+ (BOOL)dragsWindow:(NSWindow *)window at:(NSPoint)point;
/// Whether WebKit here takes a proxy for one data store, as WKWebsiteDataStore.proxyConfigurations does from macOS 14.
@property (class, nonatomic, readonly) BOOL websiteDataStoresTakeProxies;
/// A WKWebsiteDataStore whose pages go through `proxy` (CFNetwork's proxy dictionary) and never around it, nil only without
/// `websiteDataStoresTakeProxies`. It keeps what WebKit's default store keeps, in the same place, with its cookies in
/// `cookieFile`; without a file it keeps nothing. A proxy's sign-in comes to the page's navigation delegate as a challenge.
+ (nullable id)websiteDataStoreWithProxy:(NSDictionary<NSString *, id> *)proxy cookieFile:(nullable NSURL *)cookieFile;
/// Has AppKit work that shape out again with the next display. In a window that isn't movable by its background, AppKit 12
/// misses a view that moves within the title bar's band.
+ (void)refreshDragShapeOf:(NSWindow *)window;
@end

NS_ASSUME_NONNULL_END
