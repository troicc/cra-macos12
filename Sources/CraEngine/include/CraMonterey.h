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
/// For tests and cra://debug?titleBand=: whether a press at `point` (in `window`'s coordinates) goes to the view under
/// it, rather than to macOS's window drag.
+ (BOOL)pressReachesViewAt:(NSPoint)point inWindow:(NSWindow *)window;
@end

NS_ASSUME_NONNULL_END
