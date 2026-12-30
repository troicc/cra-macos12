#import "StubEngine.h"
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"

static NSMutableArray<NSString *> *g_log;
static StubAnswer g_answer;

@interface CraBrowser ()
@property (nonatomic, copy) NSString *currentURL;
@property (nonatomic) NSInteger navigationStarts;
@property (nonatomic) BOOL canGoBack;
@property (nonatomic) BOOL canGoForward;
@end

@implementation CraBrowser
// One initializer sends itself another, as in the bridge.
- (instancetype)initWithFrame:(NSRect)frame url:(NSString *)url delegate:(id<CraBrowserDelegate>)delegate incognito:(BOOL)incognito
                  profilePath:(NSString *)profilePath {
    return [self initWithFrame:frame url:url ?: @"" delegate:delegate incognito:incognito profilePath:profilePath history:nil];
}
- (instancetype)initWithFrame:(NSRect)frame url:(NSString *)url delegate:(id<CraBrowserDelegate>)delegate incognito:(BOOL)incognito
                  profilePath:(NSString *)profilePath history:(NSDictionary<NSString *, id> *)history {
    if ((self = [super init])) { _delegate = delegate; _currentURL = [url copy]; }
    return self;
}
- (void)loadURL:(NSString *)url { [g_log addObject:[@"load " stringByAppendingString:url]]; }
- (void)goBack { [g_log addObject:@"goBack"]; }
- (void)reload { [g_log addObject:@"reload"]; }
- (BOOL)isLoading { return NO; }
- (BOOL)isClosed { return NO; }
- (BOOL)isIncognito { return NO; }
- (BOOL)isAudible { return NO; }
- (BOOL)isCapturingMedia { return NO; }
- (void)siteHeldBackFile:(NSString *)url posted:(BOOL)posted {}
- (void)sitePassedCheck {}
- (void)goForward { [g_log addObject:@"goForward"]; }
- (void)takeSpareWithURL:(NSString *)url history:(NSDictionary<NSString *, id> *)history {
    [g_log addObject:history ? @"spare with history" : @"spare"];
}
- (void)sendDevToolsMethod:(NSString *)method params:(NSString *)params completion:(void (^)(NSString *, NSString *))completion {
    [g_log addObject:method];
    NSString *answer = g_answer(method, [NSJSONSerialization JSONObjectWithData:[params dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]);
    if (answer) dispatch_async(dispatch_get_main_queue(), ^{ answer.length ? completion(answer, nil) : completion(nil, @"error"); });
}
- (void)evaluateInIsolatedWorld:(NSString *)world params:(NSString *)params completion:(void (^)(NSString *, NSString *))completion {
    NSString *script = [NSJSONSerialization JSONObjectWithData:[params dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil][@"expression"];
    [g_log addObject:[@"script …" stringByAppendingString:[script substringFromIndex:script.length - 8]]];
}
- (void)mainFrameAt:(NSString *)url index:(NSInteger)index count:(NSInteger)count after:(NSString *)before newDocument:(BOOL)newDocument {}
- (BOOL)linkWantsTab:(NSString *)url inBackground:(BOOL)background { return NO; }
- (BOOL)hasClearBackground { return NO; }
- (NSString *)fillColor { return @"#FFFFFF"; }
- (void)mainFrameChanged {}
- (void)mainFrameStayed:(NSString *)url {}
- (void)mediaEvent:(NSString *)method params:(NSString *)params {}
- (void)historyWasCut { self.canGoBack = self.canGoForward = NO; }
- (void)reportSound:(BOOL)playing ding:(BOOL)ding { [g_log addObject:playing ? ding ? @"ding" : @"sound" : @"silence"]; }
@end

@implementation StubEngine
+ (void)initialize { if (!g_log) { g_log = [NSMutableArray array]; g_answer = ^NSString *(NSString *m, NSDictionary *p) { return @"{}"; }; } }
+ (NSMutableArray<NSString *> *)log { return g_log; }
+ (StubAnswer)answer { return g_answer; }
+ (void)setAnswer:(StubAnswer)answer { g_answer = [answer copy]; }
+ (void)commit:(NSString *)url in:(CraBrowser *)page started:(BOOL)started back:(BOOL)back forward:(BOOL)forward {
    if (started) page.navigationStarts += 1;
    page.currentURL = url;
    page.canGoBack = back;
    page.canGoForward = forward;
    [page mainFrameChanged];
}
+ (void)move:(CraBrowser *)page to:(NSString *)url index:(NSInteger)index count:(NSInteger)count after:(NSString *)before {
    [page mainFrameAt:url index:index count:count after:before newDocument:NO];
    page.currentURL = url;
    page.canGoBack = index > 0;
    page.canGoForward = index < count - 1;
}
@end
