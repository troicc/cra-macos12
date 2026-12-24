// A probe for a throwaway copy of Cra on a Monterey Mac (scripts/macos12/check.sh): injected with
// DYLD_INSERT_LIBRARIES, it reads one command a line from $CRA_PROBE_CMD and answers into $CRA_PROBE_OUT. It looks
// only at its own process: a process may picture its own windows, with their shadows and Chromium's pages in them,
// without the screen recording permission. Presses are the app's own events; the pointer never moves.
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
static NSString *gOut; static NSString *gCmd; static NSUInteger gRead;
static void say(NSString *s) {
    NSString *p = [gOut stringByAppendingPathComponent:@"probe.log"];
    NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:p];
    if (!h) { [NSData.data writeToFile:p atomically:NO]; h = [NSFileHandle fileHandleForWritingAtPath:p]; }
    [h seekToEndOfFile]; [h writeData:[[s stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]]; [h closeFile];
}
static NSArray<NSWindow *> *shown(void) {   // front to back
    NSMutableArray *a = [NSMutableArray array];
    for (NSWindow *w in NSApp.orderedWindows) if (w.isVisible) [a addObject:w];
    for (NSWindow *w in NSApp.windows) if (w.isVisible && ![a containsObject:w]) [a addObject:w];
    return a;
}
static NSWindow *mainWin(void) {
    NSWindow *best = nil;
    for (NSWindow *w in NSApp.windows) if (w.isVisible && [NSStringFromClass(w.class) containsString:@"CraWindow"]) best = w;
    if (!best) for (NSWindow *w in shown()) if (!best || w.frame.size.width * w.frame.size.height > best.frame.size.width * best.frame.size.height) best = w;
    return best;
}
static NSWindow *winArg(NSString *s) {
    if (!s || [s isEqual:@"main"]) return mainWin();
    NSInteger n = s.integerValue;
    for (NSWindow *w in NSApp.windows) if (w.windowNumber == n) return w;
    for (NSWindow *w in shown()) if ([NSStringFromClass(w.class) localizedCaseInsensitiveContainsString:s]) return w;
    return nil;
}
static NSString *R(NSRect r) { return [NSString stringWithFormat:@"(%.1f,%.1f %.1fx%.1f)", r.origin.x, r.origin.y, r.size.width, r.size.height]; }
static void png(CGImageRef im, NSString *name) {
    if (!im) { say([@"shot failed " stringByAppendingString:name]); return; }
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:im];
    NSString *p = [gOut stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:p atomically:YES];
    say([NSString stringWithFormat:@"shot %@ %zux%zu", p, CGImageGetWidth(im), CGImageGetHeight(im)]);
}
static void windowsCmd(void) {
    for (NSWindow *w in shown())
        say([NSString stringWithFormat:@"win %ld %@ '%@' frame=%@ level=%ld opaque=%d shadow=%d alpha=%.2f key=%d parent=%ld mask=0x%lx bg=%@ ignoresMouse=%d content=%@", (long)w.windowNumber,
             NSStringFromClass(w.class), w.title, R(w.frame), (long)w.level, w.isOpaque, w.hasShadow, w.alphaValue, w.isKeyWindow,
             (long)w.parentWindow.windowNumber, (unsigned long)w.styleMask, w.backgroundColor, w.ignoresMouseEvents, NSStringFromClass(w.contentView.class)]);
}
static int titlebarLines(NSWindow *w) {
    int n = 0;
    for (NSView *c in w.contentView.superview.subviews) if ([NSStringFromClass(c.class) isEqual:@"NSTitlebarContainerView"])
        for (NSView *v in c.subviews) if ([NSStringFromClass(v.class) isEqual:@"_NSTitlebarDecorationView"] && !v.hidden) n++;
    return n;
}
static void shot(NSString *name, NSString *which) {
    if (which && ![which isEqual:@"all"]) {
        NSWindow *w = winArg(which); if (!w) { say(@"no window"); return; }
        CGImageRef im = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow, (CGWindowID)w.windowNumber, kCGWindowImageBestResolution);
        png(im, name); if (im) CGImageRelease(im); return;
    }
    // Front to back as they are on the screen: orderedWindows leaves out a page's Chrome window, which then came last, under its card.
    CFMutableArrayRef ids = CFArrayCreateMutable(NULL, 0, NULL); NSMutableSet *mine = [NSMutableSet set];
    for (NSWindow *w in NSApp.windows) if (w.isVisible) [mine addObject:@(w.windowNumber)];
    for (NSNumber *n in [NSWindow windowNumbersWithOptions:0]) if ([mine containsObject:n]) CFArrayAppendValue(ids, (void *)(uintptr_t)n.integerValue);
    // None of ours on the Space in front: an empty list would picture the whole screen, which is not ours to look at.
    if (!CFArrayGetCount(ids)) { say([@"shot failed, no window on this Space: " stringByAppendingString:name]); CFRelease(ids); return; }
    CGImageRef im = CGWindowListCreateImageFromArray(CGRectNull, ids, kCGWindowImageBestResolution);
    png(im, name); if (im) CGImageRelease(im); CFRelease(ids);
}
static NSString *chain(NSView *v) {
    NSMutableArray *a = [NSMutableArray array];
    for (; v && a.count < 9; v = v.superview) [a addObject:[NSString stringWithFormat:@"%@%@", NSStringFromClass(v.class), R([v convertRect:v.bounds toView:nil])]];
    return [a componentsJoinedByString:@" < "];
}
static NSView *hitAt(NSWindow *w, NSPoint p) { NSView *root = w.contentView.superview ?: w.contentView; return [root hitTest:[root.superview ? root.superview : root convertPoint:p fromView:nil]]; }
static void hitmap(NSWindow *w, NSString *name, CGFloat step) {   // one colour a view: where a click at each point lands
    NSSize s = w.frame.size; int W = s.width / step, H = s.height / step;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:W pixelsHigh:H bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSMutableDictionary *seen = [NSMutableDictionary dictionary];
    for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
        NSView *v = hitAt(w, NSMakePoint((x + .5) * step, s.height - (y + .5) * step));
        NSUInteger px[4] = {0, 0, 0, 0};
        if (v) { uint64_t h = ((uint64_t)(uintptr_t)v >> 4) * 0x9E3779B97F4A7C15ull; px[0] = 60 + (h >> 40) % 196; px[1] = 60 + (h >> 48) % 196; px[2] = 60 + (h >> 56) % 196; px[3] = 255;
            NSValue *k = [NSValue valueWithNonretainedObject:v]; NSNumber *n = seen[k]; seen[k] = @(n.intValue + 1); }
        [rep setPixel:px atX:x y:y];
    }
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[gOut stringByAppendingPathComponent:[name stringByAppendingString:@".png"]] atomically:YES];
    for (NSValue *k in [seen keysSortedByValueUsingComparator:^(id a, id b) { return [b compare:a]; }]) { NSView *v = k.nonretainedObjectValue; say([NSString stringWithFormat:@"map %@ cells=%@ %@", name, seen[k], chain(v)]); }
}
static void tree(NSView *v, int d, int max, NSMutableString *o) {
    CALayer *l = v.layer;
    [o appendFormat:@"%*s%@ %@%@ f=%@ w=%@%@%@%@%@\n", d * 2, "", NSStringFromClass(v.class), v.isFlipped ? @"F" : @"", v.isHidden ? @" HIDDEN" : @"", R(v.frame), R([v convertRect:v.bounds toView:nil]),
        l.cornerRadius ? [NSString stringWithFormat:@" r=%.1f", l.cornerRadius] : @"", l.masksToBounds ? @" clip" : @"", l.shadowOpacity ? [NSString stringWithFormat:@" shadow(%.2f,%.1f)", l.shadowOpacity, l.shadowRadius] : @"",
        (v.safeAreaInsets.top || v.safeAreaInsets.bottom) ? [NSString stringWithFormat:@" safe=%.0f/%.0f", v.safeAreaInsets.top, v.safeAreaInsets.bottom] : @""];
    if (d < max) for (NSView *s in v.subviews) tree(s, d + 1, max, o);
}
static void hover(NSView *v, NSPoint p, NSWindow *w, BOOL enter) {   // what AppKit's tracking would send for a pointer at p
    for (NSTrackingArea *t in v.trackingAreas) {
        NSRect r = (t.options & NSTrackingInVisibleRect) ? v.visibleRect : t.rect;
        if (!NSPointInRect([v convertPoint:p fromView:nil], r) || !(t.options & NSTrackingMouseEnteredAndExited)) continue;
        NSEvent *e = [NSEvent enterExitEventWithType:enter ? NSEventTypeMouseEntered : NSEventTypeMouseExited location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:0 trackingNumber:(NSInteger)t userData:t.userInfo ? (__bridge void *)t.userInfo : nil];
        @try { if (enter) [t.owner mouseEntered:e]; else [t.owner mouseExited:e]; } @catch (id x) { say([NSString stringWithFormat:@"hover threw %@", x]); }
        say([NSString stringWithFormat:@"%@ %@", enter ? @"entered" : @"exited", chain([t.owner isKindOfClass:NSView.class] ? (NSView *)t.owner : v)]);
    }
    for (NSView *s in v.subviews.copy) if (!s.isHidden) hover(s, p, w, enter);
}
static void press(NSWindow *w, NSPoint p, BOOL right, int clicks) {
    NSTimeInterval t = NSProcessInfo.processInfo.systemUptime;
    for (int i = 1; i <= clicks; i++) for (int up = 0; up < 2; up++) {
        NSEventType ty = right ? (up ? NSEventTypeRightMouseUp : NSEventTypeRightMouseDown) : (up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown);
        NSEvent *e = [NSEvent mouseEventWithType:ty location:p modifierFlags:0 timestamp:t windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:i pressure:up ? 0 : 1];
        [NSApp postEvent:e atStart:NO];
    }
}
static void sels(NSString *cls, NSString *pat) {   // methods of a class and its superclasses whose name holds pat
    for (Class c = NSClassFromString(cls); c; c = class_getSuperclass(c)) { unsigned n = 0; Method *m = class_copyMethodList(c, &n);
        for (unsigned i = 0; i < n; i++) { NSString *s = NSStringFromSelector(method_getName(m[i])); if ([s rangeOfString:pat options:NSCaseInsensitiveSearch|NSRegularExpressionSearch].location != NSNotFound) say([NSString stringWithFormat:@"sel %@ %@ %s", NSStringFromClass(c), s, method_getTypeEncoding(m[i])]); } free(m); }
}
static void strip(NSView *v, NSWindow *w, CGFloat band) {   // what each view in the title band keeps from window drags
    if (v.isHiddenOrHasHiddenAncestor) return; NSRect f = [v convertRect:v.bounds toView:nil];
    if (NSMaxY(f) > w.frame.size.height - band && f.size.height > 0) { SEL s = NSSelectorFromString(@"_opaqueRectForWindowMoveWhenInTitlebar");
        NSRect o = [v respondsToSelector:s] ? ((NSRect (*)(id, SEL))objc_msgSend)(v, s) : NSZeroRect;
        IMP own = class_getMethodImplementation(v.class, s), base = class_getMethodImplementation(NSView.class, s);
        say([NSString stringWithFormat:@"strip %@ y=%.0f..%.0f x=%.0f..%.0f canMove=%d opaque=%d keeps=%@%@", NSStringFromClass(v.class), w.frame.size.height - NSMaxY(f), w.frame.size.height - NSMinY(f), NSMinX(f), NSMaxX(f), v.mouseDownCanMoveWindow, v.isOpaque, R(o), own != base ? @" (own)" : @""]); }
    for (NSView *k in v.subviews) strip(k, w, band);
}
/// film <name> <win> <x> <y> <w> <h> <frames> <ms>: the same part of the window again and again, for a moving picture.
static void film(NSArray<NSString *> *a) {
    NSWindow *w = winArg(a[2]); if (!w) { say(@"no window"); return; }
    CGRect part = CGRectMake([a[3] doubleValue] * 2, [a[4] doubleValue] * 2, [a[5] doubleValue] * 2, [a[6] doubleValue] * 2);
    int frames = [a[7] intValue]; double ms = [a[8] doubleValue]; NSString *name = a[1]; NSMutableArray *shots = [NSMutableArray array];
    CGWindowID wid = (CGWindowID)w.windowNumber; double t0 = CACurrentMediaTime();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        for (int i = 0; i < frames; i++) { double due = t0 + i * ms / 1000, now = CACurrentMediaTime(); if (due > now) usleep((useconds_t)((due - now) * 1e6));
            double t = CACurrentMediaTime() - t0;
            CGImageRef im = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow, wid, kCGWindowImageBestResolution | kCGWindowImageBoundsIgnoreFraming);
            if (!im) continue; CGImageRef c = CGImageCreateWithImageInRect(im, part); CGImageRelease(im); if (c) { [shots addObject:@[@(t), (__bridge_transfer id)c]]; } }
        for (NSUInteger i = 0; i < shots.count; i++) { NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:(__bridge CGImageRef)shots[i][1]];
            [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[gOut stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%03lu-%04.0f.png", name, (unsigned long)i, [shots[i][0] doubleValue] * 1000]] atomically:YES]; }
        dispatch_async(dispatch_get_main_queue(), ^{ say([NSString stringWithFormat:@"film %@ %lu frames in %.0f ms", name, (unsigned long)shots.count, [shots.lastObject[0] doubleValue] * 1000]); });
    });
}
static NSMenu *gMenu;   // the menu open now
static void items(NSMenu *m, int depth) {
    for (NSMenuItem *i in m.itemArray) {
        if (i.hidden) continue;
        say([NSString stringWithFormat:@"menu %*s%@%@%@%@", depth * 2, "", i.isSeparatorItem ? @"---" : i.title, i.enabled || i.isSeparatorItem ? @"" : @" (off)",
             i.image ? @" [image]" : @"", i.state == NSControlStateValueOn ? @" [on]" : @""]);
        if (i.submenu) items(i.submenu, depth + 1);
    }
}
static void run(NSString *line) {
    NSArray<NSString *> *a = [line componentsSeparatedByString:@" "]; NSString *c = a[0];
    NSString *(^arg)(NSUInteger) = ^NSString *(NSUInteger i) { return i < a.count ? a[i] : nil; };
    say([@"> " stringByAppendingString:line]);
    if ([c isEqual:@"windows"]) windowsCmd();
    // The page's empty Chrome window is left out of screen capture, so a picture says nothing about what it draws on the
    // screen: `share` lets pictures see every window from here on, `pagewindows 0|1` takes those windows away and back, and
    // says how many of them have a title bar line to draw (a window doesn't always draw it: the first tab's didn't).
    else if ([c isEqual:@"share"]) {
        Method m = class_getInstanceMethod(NSWindow.class, @selector(setSharingType:));
        void (*set)(id, SEL, NSWindowSharingType) = (void (*)(id, SEL, NSWindowSharingType))method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(id w, NSWindowSharingType t) { set(w, @selector(setSharingType:), NSWindowSharingReadOnly); }));
        for (NSWindow *w in NSApp.windows) w.sharingType = NSWindowSharingReadOnly;
        say(@"shared");
    }
    else if ([c isEqual:@"pagewindows"]) {
        int n = 0, lines = 0;
        for (NSWindow *w in NSApp.windows) if (w.isVisible && w.parentWindow && [NSStringFromClass(w.class) isEqual:@"CefNSWindow"]) { w.alphaValue = [arg(1) doubleValue]; n++; lines += titlebarLines(w); }
        say([NSString stringWithFormat:@"pagewindows %@ n=%d lines=%d", arg(1), n, lines]);
    }
    else if ([c isEqual:@"shot"]) shot(arg(1) ?: @"shot", arg(2));
    else if ([c isEqual:@"hit"]) { NSWindow *w = winArg(arg(3)); NSPoint p = NSMakePoint([arg(1) doubleValue], w.frame.size.height - [arg(2) doubleValue]); say([@"hit " stringByAppendingString:chain(hitAt(w, p)) ?: @"nil"]); }
    else if ([c isEqual:@"hitmap"]) hitmap(winArg(arg(2)), arg(1) ?: @"map", arg(3) ? [arg(3) doubleValue] : 4);
    else if ([c isEqual:@"tree"]) { NSWindow *w = winArg(arg(2)); NSMutableString *o = [NSMutableString string]; tree(w.contentView.superview ?: w.contentView, 0, arg(3) ? arg(3).intValue : 40, o); [o writeToFile:[gOut stringByAppendingPathComponent:[arg(1) ?: @"tree" stringByAppendingString:@".txt"]] atomically:YES encoding:NSUTF8StringEncoding error:nil]; }
    else if ([c isEqual:@"hover"] || [c isEqual:@"unhover"]) { NSWindow *w = winArg(arg(3)); NSPoint p = NSMakePoint([arg(1) doubleValue], w.frame.size.height - [arg(2) doubleValue]); hover(w.contentView.superview ?: w.contentView, p, w, [c isEqual:@"hover"]); }
    else if ([c isEqual:@"click"] || [c isEqual:@"rclick"] || [c isEqual:@"dbl"]) { NSWindow *w = winArg(arg(3)); NSPoint p = NSMakePoint([arg(1) doubleValue], w.frame.size.height - [arg(2) doubleValue]); say([@"press on " stringByAppendingString:chain(hitAt(w, p)) ?: @"nil"]); press(w, p, [c isEqual:@"rclick"], [c isEqual:@"dbl"] ? 2 : 1); }
    else if ([c isEqual:@"frame"]) { NSWindow *w = winArg(arg(5)); [w setFrame:NSMakeRect([arg(1) doubleValue], [arg(2) doubleValue], [arg(3) doubleValue], [arg(4) doubleValue]) display:YES]; }
    else if ([c isEqual:@"menu"]) { if (gMenu) items(gMenu, 0); else say(@"menu none"); }
    else if ([c isEqual:@"menuclose"]) [gMenu cancelTrackingWithoutAnimation];
    else if ([c isEqual:@"menupick"]) { NSString *t = [line substringFromIndex:9]; for (NSMenuItem *i in gMenu.itemArray) if ([i.title isEqual:t]) { NSMenu *m = gMenu; NSInteger at = [m indexOfItem:i]; [m cancelTrackingWithoutAnimation]; [m performActionForItemAtIndex:at]; break; } }
    else if ([c isEqual:@"film"] && a.count > 8) film(a);
    else if ([c isEqual:@"look"]) { NSWindow *w = winArg(arg(3)); NSPoint p = NSMakePoint([arg(1) doubleValue], w.frame.size.height - [arg(2) doubleValue]); for (NSView *v = hitAt(w, p); v; v = v.superview) say([NSString stringWithFormat:@"look %@ alpha=%.2f layer=%d layerOpaque=%d op=%.2f bg=%d gestures=%lu firstMouse=%d tracking=%lu canMove=%d hidden=%d", NSStringFromClass(v.class), v.alphaValue, v.layer != nil, v.layer.isOpaque, v.layer.opacity, v.layer.backgroundColor != nil, (unsigned long)v.gestureRecognizers.count, [v acceptsFirstMouse:nil], (unsigned long)v.trackingAreas.count, v.mouseDownCanMoveWindow, v.isHidden]); }
    else if ([c isEqual:@"sels"]) sels(arg(1), arg(2));
    else if ([c isEqual:@"strip"]) { NSWindow *w = winArg(arg(1)); strip(w.contentView.superview ?: w.contentView, w, 28); }
    else say(@"unknown");
}
static void tick(void) {
    @autoreleasepool {
        NSString *s = [NSString stringWithContentsOfFile:gCmd encoding:NSUTF8StringEncoding error:nil];
        if (s.length > gRead) { NSString *n = [s substringFromIndex:gRead]; NSRange r = [n rangeOfString:@"\n" options:NSBackwardsSearch];
            if (r.location != NSNotFound) { gRead += r.location + 1; for (NSString *l in [[n substringToIndex:r.location] componentsSeparatedByString:@"\n"]) if (l.length) { @try { run(l); } @catch (id x) { say([NSString stringWithFormat:@"threw %@", x]); } } } }
    }
}
// A test copy must never take the user's keyboard or come forward. Cra's command bar, find bar and Little Window are
// non-activating panels: made key, they get what the user is typing in another app, without Cra coming to the front.
static void neverKey(void) {
    Class w = NSWindow.class;
    class_replaceMethod(w, @selector(makeKeyWindow), imp_implementationWithBlock(^(NSWindow *_) {}), "v@:");
    class_replaceMethod(w, @selector(makeKeyAndOrderFront:), imp_implementationWithBlock(^(NSWindow *me, id s) { [me orderFront:s]; }), "v@:@");
    class_replaceMethod(w, @selector(orderFrontRegardless), imp_implementationWithBlock(^(NSWindow *me) { [me orderFront:nil]; }), "v@:");
    class_replaceMethod(w, @selector(canBecomeKeyWindow), imp_implementationWithBlock(^BOOL(NSWindow *_) { return NO; }), "B@:");
    for (NSString *n in @[@"Cra.CraWindow", @"Cra.LittleWindow", @"NSPanel"]) { Class c = NSClassFromString(n); if (c) class_replaceMethod(c, @selector(canBecomeKeyWindow), imp_implementationWithBlock(^BOOL(NSWindow *_) { return NO; }), "B@:"); }
    class_replaceMethod(NSApplication.class, @selector(activateIgnoringOtherApps:), imp_implementationWithBlock(^(NSApplication *_, BOOL f) {}), "v@:B");
    class_replaceMethod(NSRunningApplication.class, @selector(activateWithOptions:), imp_implementationWithBlock(^BOOL(NSRunningApplication *_, NSUInteger o) { return NO; }), "B@:Q");
}
__attribute__((constructor)) static void start(void) {
    const char *c = getenv("CRA_PROBE_CMD"), *o = getenv("CRA_PROBE_OUT");
    if (!c || !o || ![NSProcessInfo.processInfo.arguments.firstObject hasSuffix:@"/MacOS/Cra"]) return;
    gCmd = @(c); gOut = @(o); unsetenv("DYLD_INSERT_LIBRARIES"); neverKey();
    [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidBeginTrackingNotification object:nil queue:nil usingBlock:^(NSNotification *n) { gMenu = n.object; }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidEndTrackingNotification object:nil queue:nil usingBlock:^(NSNotification *n) { if (gMenu == n.object) gMenu = nil; }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        // Common modes: menus and tracking loops keep answering.
        NSTimer *t = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *_) { tick(); }];
        [NSRunLoop.mainRunLoop addTimer:t forMode:NSRunLoopCommonModes]; say([NSString stringWithFormat:@"probe ready pid %d", getpid()]);
    });
}
