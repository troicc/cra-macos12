// What Cra's own page class for stock CEF (Sources/Cra/Services/CEF/StockPage.swift) hears from the bridge and asks of it.
// Kept out of CraEngine.h, which is upstream's.
#import "CraEngine.h"

NS_ASSUME_NONNULL_BEGIN

/// Takes back what was asked of the person.
typedef void (^CraWithdrawBlock)(void);

/// What a sign-in to a profile's proxy came to (CraCore's ProxySignIn.Outcome, by the same numbers, and the person's "not now").
typedef NS_ENUM(NSInteger, CraProxySignInOutcome) {
    CraProxySignInAccepted = 0,
    CraProxySignInTurnedAway = 1,
    CraProxySignInNotAsked = 2,
    CraProxySignInUnanswered = 3,
    CraProxySignInDeclined = 4,
};

@interface CraBrowser (StockCEF)
// What the bridge calls; these do nothing by themselves.

/// The main frame's address, before `currentURL` is it: its place in Chromium's own back and forward list (from 0), how many
/// that has, and the address before it there ("" for the first). `newDocument` NO: the page moved its own address (pushState,
/// replaceState, a link to a part of it).
- (void)mainFrameAt:(NSString *)url index:(NSInteger)index count:(NSInteger)count after:(NSString *)before newDocument:(BOOL)newDocument
    NS_SWIFT_NAME(mainFrame(at:index:count:after:newDocument:));
/// The main frame shows another page or address now, or says why it can't (its error page): before the delegate hears of it.
- (void)mainFrameChanged;
/// A main-frame load of `url` ended without another page: a download, a stop, an address Cra took itself.
- (void)mainFrameStayed:(NSString *)url;
/// The page's site answered one of its style sheets, scripts or requests with Cloudflare's question for a whole page (HeldBackFiles):
/// the page stands there without it. `posted`: the page itself is the answer to a form.
- (void)siteHeldBackFile:(NSString *)url posted:(BOOL)posted;
/// The check such a site runs in the page has sent its result, and the site took it.
- (void)sitePassedCheck;
/// A clicked link wants a tab of its own (a ⌘-click, a middle click, ⇧⌘). NO leaves it to the delegate's
/// `requestsNewTabWithURL:`.
- (BOOL)linkWantsTab:(NSString *)url inBackground:(BOOL)background;
/// An event of DevTools' Media domain, once it is enabled.
- (void)mediaEvent:(NSString *)method params:(NSString *)params;

// What StockPage calls.

/// Chromium's own list was cut to the page on screen (Page.resetNavigationHistory), of which CEF tells nothing.
- (void)historyWasCut;
/// The page's sound as StockPage makes it out. `ding`: only a short one, which makes no player card.
- (void)reportSound:(BOOL)playing ding:(BOOL)ding;
/// The page paints no background and Chromium none for it: a screenshot is clear there, and black as a JPEG.
@property (nonatomic, readonly) BOOL hasClearBackground;
/// What shows through such a page on screen ("#RRGGBB").
@property (nonatomic, readonly, copy) NSString *fillColor;
@end

@interface CraEngineRuntime (StockCEF)
/// The loaded profiles' cookies go to disk, then `done`, after a second at the latest: for an end without Chromium's own.
+ (void)writeCookies:(void (^)(void))done;
/// Runs first in every page made by -initWithFrame:extensionSidePanelURL:delegate:profilePath: (CraCore's ExtensionPanelPage).
/// Before any is made.
+ (void)setPanelPageStartScript:(NSString *)script;
/// Has Chromium load the profile in that folder, as a page in it would. Once it has, loadStateOfProfile: is 2.
+ (void)loadProfile:(NSString *)profilePath;
/// Asks the person for the proxy's user name and password, on the main thread: call `answer` once with @[user, password], or nil
/// for not now. `attempt` is 2 and up when the proxy didn't take the last ones. Returns a block that takes the question back;
/// `answer` does nothing then. `incognito`: for the incognito session, whose proxy is Default's.
+ (void)setProxySignInAsker:(nullable CraWithdrawBlock _Nullable (^)(NSString * _Nullable profilePath, BOOL incognito, NSString *proxyJSON, NSInteger attempt, void (^answer)(NSArray<NSString *> * _Nullable pair)))asker;
/// Whether the profile's sign-in is under way with no password to give: a request of Cra's own would come back with the proxy's 407.
+ (BOOL)asksForProxyPasswordOfProfile:(nullable NSString *)profilePath NS_SWIFT_NAME(asksForProxyPassword(ofProfile:));
/// What each sign-in came to, on the main thread, before the pages that waited for it go on.
+ (void)setProxySignInOutcomeHandler:(nullable void (^)(NSString * _Nullable profilePath, BOOL incognito, NSString *proxyJSON, CraProxySignInOutcome outcome))handler;
@end

NS_ASSUME_NONNULL_END
