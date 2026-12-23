#import "CraMonterey.h"
#import <CoreServices/CoreServices.h>
#import <ctype.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <os/lock.h>

static char kIgnoresSafeArea;

@interface NSObject (CraWebsiteDataStoreConfiguration)
- (instancetype)initNonPersistentConfiguration;
- (instancetype)_initWithConfiguration:(id)configuration;
- (void)setProxyConfiguration:(NSDictionary *)proxy;
- (void)setPreventsSystemHTTPProxyAuthentication:(BOOL)prevents;
- (void)_setCookieStorageFile:(NSURL *)file;
@end

/// The rect of a view in the title bar's band (the top 28 pt) that macOS leaves out of window drags, which the window server
/// starts itself. On 12 and 13 it leaves out only a view that accepts first responder and handles mouseDown:. On the upper
/// part of Cra's sidebar and toolbar buttons the window moved with the press, from the first point the pointer moved: a click
/// nudged the window, and a drag of the bar ended as a click on it. Newer ones are left as they are, and there a button in the
/// band gives the rect itself (titlebarDragExclusion): with mouseDownCanMoveWindow alone the window still moved on macOS 15.
/// The answer is AppKit's own for the rest of the window: nothing where mouseDownCanMoveWindow, else what shows of the view.
static NSRect (*gOpaqueRect)(NSView *, SEL);
static NSRect CraOpaqueRect(NSView *self, SEL _cmd) {
    NSRect own = gOpaqueRect(self, _cmd);
    return NSIsEmptyRect(own) ? ((NSRect (*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"_opaqueRect")) : own;
}

/// macOS 12 asserts isfinite() on a view's frame, which CGRect.insetBy makes infinite when there is nothing left to inset.
static void (*gSetOrigin)(NSView *, SEL, NSPoint);
static void CraSetOrigin(NSView *self, SEL _cmd, NSPoint p) {
    if (!isfinite(p.x)) p.x = 0;
    if (!isfinite(p.y)) p.y = 0;
    gSetOrigin(self, _cmd, p);
}
static void (*gSetSize)(NSView *, SEL, NSSize);
static void CraSetSize(NSView *self, SEL _cmd, NSSize s) {
    if (!isfinite(s.width)) s.width = 0;
    if (!isfinite(s.height)) s.height = 0;
    gSetSize(self, _cmd, s);
}

/// Since macOS 14 a view lets what it holds reach past its bounds unless it says clipsToBounds. On 12 and 13 every view
/// clips, which cut a card's shadow off at the square of the view around it (dark wedges at the four rounded corners), and
/// took the edges off badges, glows and whatever grows under the pointer. For Cra's own views, plain containers and
/// SwiftUI's hosts the layer no longer masks. AppKit's controls and Chromium's views keep their default, and a view that
/// sets clipsToBounds or masksToBounds itself is as it says.
///
/// Only the picture changes. AppKit 12 keeps a flag of its own for clipsToBounds and cuts visibleRect with it: with the
/// flag off a 30 pt button's visible rect is the whole window, and so is its hover area (.inVisibleRect). So the flag
/// stays on, and what the view says is kept beside it.
/// The app's own program file. Not simply the first image: a library put in at launch (check/probe.m) comes before it.
static const char *CraProgram(void) {
    static const char *path;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (uint32_t i = 0; i < _dyld_image_count() && !path; i++)
            if (_dyld_get_image_header(i)->filetype == MH_EXECUTE) path = _dyld_get_image_name(i);
    });
    return path ?: "";
}
static char kClips;
static BOOL (*gClips)(NSView *, SEL);
static void (*gSetClips)(NSView *, SEL, BOOL);
static BOOL CraHasNewDefault(Class cls) {
    static CFMutableDictionaryRef known;
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    os_unfair_lock_lock(&lock);
    if (!known) known = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    const void *hit = NULL;
    if (!CFDictionaryGetValueIfPresent(known, (__bridge const void *)cls, &hit)) {
        BOOL own = cls == NSView.class, scrolls = NO;
        // Clipping is the job of whatever scrolls, on every macOS.
        for (Class s in @[NSScrollView.class, NSClipView.class, NSTableView.class, NSCollectionView.class, NSTextView.class])
            scrolls = scrolls || [cls isSubclassOfClass:s];
        for (Class c = cls; !own && !scrolls && c && c != NSView.class; c = class_getSuperclass(c)) {
            if (strstr(class_getName(c), "NSHostingView")) { own = YES; break; }
            // A class made at run time (a Swift generic, KVO's) has no image: its superclass says.
            const char *image = class_getImageName(c);
            if (image) { own = strcmp(image, CraProgram()) == 0; break; }
        }
        hit = (const void *)(uintptr_t)(own ? 1 : 0);
        CFDictionarySetValue(known, (__bridge const void *)cls, hit);
    }
    os_unfair_lock_unlock(&lock);
    return hit != NULL;
}
/// Asked as a view gets its layer (-_updateLayerMasksToBoundsFromView), which takes the answer as its mask.
static BOOL CraClips(NSView *self, SEL _cmd) {
    if (!CraHasNewDefault(object_getClass(self))) return gClips(self, _cmd);
    return [objc_getAssociatedObject(self, &kClips) boolValue];
}
static void CraSetClips(NSView *self, SEL _cmd, BOOL clips) {
    if (!CraHasNewDefault(object_getClass(self))) return gSetClips(self, _cmd, clips);
    objc_setAssociatedObject(self, &kClips, @(clips), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.layer.masksToBounds = clips;
}

/// A shadow set on a view's own layer (layer.shadowOpacity): AppKit 12 sets it back to 0 as the view joins a window and at
/// every change of appearance, unless the view has an NSShadow, so menus, preview cards and the tab switcher had none. Cra's
/// views keep theirs. `shadow = nil` still takes it off: that goes through -_updateLayerShadowFromView, whole.
static int gShadowAsked;
static void (*gShadowFromView)(NSView *, SEL);
static void CraShadowFromView(NSView *self, SEL _cmd) {
    BOOL masks = self.layer.masksToBounds;
    gShadowAsked++;
    gShadowFromView(self, _cmd);
    gShadowAsked--;
    // With the shadow gone AppKit turns the clipping on again here by itself.
    if (CraHasNewDefault(object_getClass(self))) self.layer.masksToBounds = masks;
}
static void (*gShadowColorFromView)(NSView *, SEL);
static void CraShadowColorFromView(NSView *self, SEL _cmd) {
    if (!gShadowAsked && !self.shadow && CraHasNewDefault(object_getClass(self))) return;
    gShadowColorFromView(self, _cmd);
}

/// makeMain() on a window that can't be the main one (minimized, closed into the menu bar, held back while Cra comes
/// forward): AppKit 12 raises, and Cra ended as a page behind a minimized window opened a Peek. Later systems leave the main
/// window as it is.
static void (*gMakeMain)(NSWindow *, SEL);
static void CraMakeMain(NSWindow *self, SEL _cmd) {
    if (self.canBecomeMainWindow) gMakeMain(self, _cmd);
}

/// NSImage reads SVG from macOS 13 on. Before, a picture made from one was nil: the folder icon picker ended Cra at its Remove
/// button (a picture written in the code, taken for granted), a site with only an SVG icon had none in the sidebar, and one picked
/// for a space did nothing. AppKit 12 draws SVG itself, for symbols and assets (_NSSVGImageRep); this hands NSImage's data to that.
@interface CraSVGRep : NSImageRep
@end
@implementation CraSVGRep {
    NSImageRep *_drawing;
    CGFloat _scale;
}

+ (NSArray<NSPasteboardType> *)imageUnfilteredTypes { return @[@"public.svg-image"]; }

/// An `<svg` element at the start, after a byte order mark, white space, an XML prolog or a comment.
+ (BOOL)canInitWithData:(NSData *)data {
    NSData *head = [data subdataWithRange:NSMakeRange(0, MIN(data.length, 4096))];
    NSRange at = [head rangeOfData:[@"<svg" dataUsingEncoding:NSASCIIStringEncoding] options:0 range:NSMakeRange(0, head.length)];
    if (at.location == NSNotFound) return NO;
    const uint8_t *c = head.bytes;
    NSUInteger i = head.length >= 3 && c[0] == 0xEF && c[1] == 0xBB && c[2] == 0xBF ? 3 : 0;
    while (i < at.location && isspace(c[i])) i++;
    if (i != at.location && !(c[i] == '<' && (c[i + 1] == '?' || c[i + 1] == '!'))) return NO;
    // A broken one too is no picture, as from macOS 13, not one with nothing in it.
    return [self imageRepWithData:data] != nil;
}

+ (NSArray<NSImageRep *> *)imageRepsWithData:(NSData *)data {
    NSImageRep *rep = [self imageRepWithData:data];
    return rep ? @[rep] : @[];
}

+ (instancetype)imageRepWithData:(NSData *)data {
    Class kind = NSClassFromString(@"_NSSVGImageRep");
    if (![kind instancesRespondToSelector:@selector(initWithData:)]) return nil;
    NSImageRep *drawing = [(id)[kind alloc] initWithData:data];
    if (!drawing || drawing.size.width < 0.5 || drawing.size.height < 0.5) return nil;
    return [[self alloc] initWithDrawing:drawing];
}

- (instancetype)initWithDrawing:(NSImageRep *)drawing {
    if (!(self = [super init])) return nil;
    _drawing = drawing;
    // A size in the page's own terms (1em) comes out as a point or so: whoever scales pictures by their size gets one to scale.
    CGFloat side = MAX(drawing.size.width, drawing.size.height);
    _scale = side < 8 ? 32 / side : 1;
    self.size = NSMakeSize(drawing.size.width * _scale, drawing.size.height * _scale);
    self.alpha = YES;
    self.opaque = NO;
    self.colorSpaceName = NSDeviceRGBColorSpace;
    // Drawn anew at any size.
    self.pixelsWide = self.pixelsHigh = self.bitsPerSample = NSImageRepMatchesDevice;
    return self;
}

/// NSImageRep copies its memory as it is, which would let go of the drawing once too often.
- (id)copyWithZone:(NSZone *)zone {
    CraSVGRep *copy = [[CraSVGRep allocWithZone:zone] initWithDrawing:_drawing];
    copy.size = self.size;
    return copy;
}

- (BOOL)draw {
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *larger = [NSAffineTransform transform];
    [larger scaleBy:_scale];
    [larger concat];
    BOOL drawn = [_drawing draw];
    [NSGraphicsContext restoreGraphicsState];
    return drawn;
}
@end

static IMP Replace(Class cls, SEL sel, IMP with) {
    Method m = class_getInstanceMethod(cls, sel);
    return m ? method_setImplementation(m, with) : NULL;
}

@implementation CraMonterey

+ (void)install {
    if (@available(macOS 14.0, *)) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SEL opaque = NSSelectorFromString(@"_opaqueRectForWindowMoveWhenInTitlebar");
        if (class_getInstanceMethod(NSView.class, opaque)) gOpaqueRect = (void *)Replace(NSView.class, opaque, (IMP)CraOpaqueRect);
        SEL clips = NSSelectorFromString(@"clipsToBounds"), setClips = NSSelectorFromString(@"setClipsToBounds:");
        if ([NSView instancesRespondToSelector:clips] && [NSView instancesRespondToSelector:setClips]) {
            gClips = (void *)Replace(NSView.class, clips, (IMP)CraClips);
            gSetClips = (void *)Replace(NSView.class, setClips, (IMP)CraSetClips);
        }
        SEL shadow = NSSelectorFromString(@"_updateLayerShadowFromView"), color = NSSelectorFromString(@"_updateLayerShadowColorFromView");
        if (class_getInstanceMethod(NSView.class, shadow) && class_getInstanceMethod(NSView.class, color)) {
            gShadowFromView = (void *)Replace(NSView.class, shadow, (IMP)CraShadowFromView);
            gShadowColorFromView = (void *)Replace(NSView.class, color, (IMP)CraShadowColorFromView);
        }
        gSetOrigin = (void *)Replace(NSView.class, @selector(setFrameOrigin:), (IMP)CraSetOrigin);
        gSetSize = (void *)Replace(NSView.class, @selector(setFrameSize:), (IMP)CraSetSize);
        gMakeMain = (void *)Replace(NSWindow.class, @selector(makeMainWindow), (IMP)CraMakeMain);
        if (![NSImage.imageTypes containsObject:@"public.svg-image"]) [NSImageRep registerImageRepClass:CraSVGRep.class];
    });
}

/// A class of its own over the view's, as KVO does it: safeAreaInsets is asked by SwiftUI on every layout, of every host,
/// and only the ones Cra says so for answer zero.
+ (void)setIgnoresSafeArea:(BOOL)ignores forView:(NSView *)view {
    if ([self ignoresSafeArea:view] == ignores) return;
    Class now = object_getClass(view);
    if (ignores) {
        NSString *name = [NSString stringWithFormat:@"%s_CraNoSafeArea", class_getName(now)];
        Class made = objc_getClass(name.UTF8String);
        if (!made) {
            made = objc_allocateClassPair(now, name.UTF8String, 0);
            if (!made) return;
            SEL insets = @selector(safeAreaInsets);
            class_addMethod(made, insets, imp_implementationWithBlock(^NSEdgeInsets(NSView *_) { return NSEdgeInsetsZero; }),
                            method_getTypeEncoding(class_getInstanceMethod(NSView.class, insets)));
            SEL rect = @selector(safeAreaRect);
            class_addMethod(made, rect, imp_implementationWithBlock(^NSRect(NSView *v) { return v.bounds; }),
                            method_getTypeEncoding(class_getInstanceMethod(NSView.class, rect)));
            SEL cls = @selector(class);
            class_addMethod(made, cls, imp_implementationWithBlock(^Class(NSView *_) { return now; }),
                            method_getTypeEncoding(class_getInstanceMethod(NSObject.class, cls)));
            objc_registerClassPair(made);
        }
        object_setClass(view, made);
    } else {
        object_setClass(view, class_getSuperclass(now));
    }
    objc_setAssociatedObject(view, &kIgnoresSafeArea, ignores ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.needsLayout = YES;
}

+ (BOOL)ignoresSafeArea:(NSView *)view { return objc_getAssociatedObject(view, &kIgnoresSafeArea) != nil; }

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
/// Cra's own entry in the list, retained, or NULL.
static LSSharedFileListItemRef CopyLoginItem(LSSharedFileListRef list) {
    NSArray *items = CFBridgingRelease(LSSharedFileListCopySnapshot(list, NULL));
    for (id item in items) {
        NSURL *url = CFBridgingRelease(LSSharedFileListItemCopyResolvedURL((__bridge LSSharedFileListItemRef)item,
            kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes, NULL));
        if ([url.URLByStandardizingPath isEqual:NSBundle.mainBundle.bundleURL.URLByStandardizingPath])
            return (LSSharedFileListItemRef)CFBridgingRetain(item);
    }
    return NULL;
}

+ (BOOL)launchesAtLogin {
    LSSharedFileListRef list = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
    if (!list) return NO;
    LSSharedFileListItemRef item = CopyLoginItem(list);
    if (item) CFRelease(item);
    CFRelease(list);
    return item != NULL;
}

+ (BOOL)setLaunchesAtLogin:(BOOL)on {
    LSSharedFileListRef list = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
    if (!list) return NO;
    LSSharedFileListItemRef item = CopyLoginItem(list);
    BOOL done = YES;
    if (on && !item) {
        item = LSSharedFileListInsertItemURL(list, kLSSharedFileListItemLast, NULL, NULL, (__bridge CFURLRef)NSBundle.mainBundle.bundleURL, NULL, NULL);
        done = item != NULL;
    } else if (!on && item) {
        done = LSSharedFileListItemRemove(list, item) == noErr;
    }
    if (item) CFRelease(item);
    CFRelease(list);
    return done;
}
#pragma clang diagnostic pop

/// WebKit's own configuration for a data store (_WKWebsiteDataStoreConfiguration), which isn't in its headers. The default
/// store takes no proxy at all, and a store reads its configuration once, as it is made.
static BOOL TakesProxies(Class configuration) {
    for (NSString *name in @[@"initNonPersistentConfiguration", @"setProxyConfiguration:", @"setPreventsSystemHTTPProxyAuthentication:", @"_setCookieStorageFile:"])
        if (![configuration instancesRespondToSelector:NSSelectorFromString(name)]) return NO;
    return [NSClassFromString(@"WKWebsiteDataStore") instancesRespondToSelector:NSSelectorFromString(@"_initWithConfiguration:")];
}

+ (BOOL)websiteDataStoresTakeProxies { return TakesProxies(NSClassFromString(@"_WKWebsiteDataStoreConfiguration")); }

+ (id)websiteDataStoreWithProxy:(NSDictionary<NSString *, id> *)proxy cookieFile:(NSURL *)cookieFile {
    Class kind = NSClassFromString(@"_WKWebsiteDataStoreConfiguration");
    if (!TakesProxies(kind)) return nil;
    id configuration = cookieFile ? [[kind alloc] init] : [[kind alloc] initNonPersistentConfiguration];
    [configuration setProxyConfiguration:proxy];
    // Else macOS asks for the proxy's password itself, in an alert of its own over every app.
    [configuration setPreventsSystemHTTPProxyAuthentication:YES];
    if (cookieFile) [configuration _setCookieStorageFile:cookieFile];
    return [[NSClassFromString(@"WKWebsiteDataStore") alloc] _initWithConfiguration:configuration];
}

+ (BOOL)dragsWindow:(NSWindow *)window at:(NSPoint)point {
    SEL drags = NSSelectorFromString(@"_shouldZoomInDragRegionAtLocation:");
    return [window respondsToSelector:drags] && ((BOOL (*)(id, SEL, NSPoint))objc_msgSend)(window, drags, point);
}

+ (void)refreshDragShapeOf:(NSWindow *)window {
    if (@available(macOS 14.0, *)) return;
    SEL stale = NSSelectorFromString(@"_setNeedsToResetDragMargins:");
    if ([window respondsToSelector:stale]) ((void (*)(id, SEL, BOOL))objc_msgSend)(window, stale, YES);
}

@end
