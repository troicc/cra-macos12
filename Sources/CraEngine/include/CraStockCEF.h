// What Cra's own page class for stock CEF (Sources/Cra/Services/CEF/StockPage.swift) hears from the bridge and asks of it.
// Kept out of CraEngine.h, which is upstream's.
#import "CraEngine.h"

NS_ASSUME_NONNULL_BEGIN

@interface CraBrowser (StockCEF)
// What the bridge calls; these do nothing by themselves.

/// The main frame shows another page or address now, or says why it can't (its error page): before the delegate hears of it.
- (void)mainFrameChanged;
/// A main-frame load of `url` ended without another page: a download, a stop, an address Cra took itself.
- (void)mainFrameStayed:(NSString *)url;
/// An event of DevTools' Media domain, once it is enabled.
- (void)mediaEvent:(NSString *)method params:(NSString *)params;

// What StockPage calls.

/// Chromium's own list was cut to the page on screen (Page.resetNavigationHistory), of which CEF tells nothing.
- (void)historyWasCut;
/// The page's sound as StockPage makes it out. `ding`: only a short one, which makes no player card.
- (void)reportSound:(BOOL)playing ding:(BOOL)ding;
@end

@interface CraEngineRuntime (StockCEF)
/// The loaded profiles' cookies go to disk, then `done`, after a second at the latest: for an end without Chromium's own.
+ (void)writeCookies:(void (^)(void))done;
@end

NS_ASSUME_NONNULL_END
