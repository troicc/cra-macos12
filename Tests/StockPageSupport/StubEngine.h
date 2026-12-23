// The bridge's CraBrowser without Chromium, for scripts/test-stock-page.sh.
#import "../../Sources/CraEngine/include/CraEngine.h"

NS_ASSUME_NONNULL_BEGIN

/// DevTools' answer to a method, as JSON; "" for an error, nil for a page that never answers.
typedef NSString *_Nullable (^StubAnswer)(NSString *method, NSDictionary<NSString *, id> *params);

@interface StubEngine : NSObject
/// What the page asked of the engine and told the bridge, in order.
@property (class, nonatomic, readonly) NSMutableArray<NSString *> *log;
@property (class, nonatomic, copy) StubAnswer answer;
/// The main frame commits `url`; `started`: as a navigation of its own.
+ (void)commit:(NSString *)url in:(CraBrowser *)page started:(BOOL)started back:(BOOL)back forward:(BOOL)forward;
/// The page on screen moves its own address to `url` (a link to a part of it, pushState): the same document, at `index` of its list.
+ (void)move:(CraBrowser *)page to:(NSString *)url index:(NSInteger)index count:(NSInteger)count after:(NSString *)before;
@end

NS_ASSUME_NONNULL_END
