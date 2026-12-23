// What CraMonterey.m puts right in AppKit 12, on views alone: no window comes on screen. scripts/macos12/check.sh runs it.
#import <Cocoa/Cocoa.h>
#import <objc/message.h>
#import "CraMonterey.h"

static int failed;
static void check(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "✓" : "✗", what.UTF8String);
    if (!ok) failed = 1;
}

/// Handles its own presses, as Cra's sidebar buttons do, and never takes the keyboard.
@interface Button : NSView @end
@implementation Button
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (void)mouseDown:(NSEvent *)event {}
@end
/// An empty stretch of the top bar: a press there drags the window.
@interface Stretch : NSView @end
@implementation Stretch
- (BOOL)mouseDownCanMoveWindow { return YES; }
@end

/// Cra's own list: what scrolls clips, whoever wrote it.
@interface List : NSScrollView @end
@implementation List
@end
@interface ListClip : NSClipView @end
@implementation ListClip
@end

/// A window far off the screens: AppKit gives the window server a drag shape only for one that is ordered in.
@interface Far : NSWindow @end
@implementation Far
- (NSRect)constrainFrameRect:(NSRect)frame toScreen:(NSScreen *)screen { return frame; }
@end

static void settle(NSWindow *window) {
    for (int i = 0; i < 3; i++) {
        [window layoutIfNeeded];
        [window displayIfNeeded];
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
    }
}
/// Every point of the part of `view` in the title bar's band, 1 pt inside its edges, keeps its press.
static BOOL kept(NSView *view) {
    NSRect r = NSInsetRect([view convertRect:view.bounds toView:nil], 1, 1);
    for (CGFloat y = NSMinY(r); y <= NSMaxY(r); y += 2) for (CGFloat x = NSMinX(r); x <= NSMaxX(r); x += 2)
        if ([CraMonterey dragsWindow:view.window at:NSMakePoint(x, y)]) return NO;
    return YES;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        [CraMonterey install];
        NSWindow *window = [[Far alloc] initWithContentRect:NSMakeRect(-9000, -9000, 300, 200)
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView backing:NSBackingStoreBuffered defer:NO];
        window.releasedWhenClosed = NO;
        window.titlebarAppearsTransparent = YES;
        window.movableByWindowBackground = YES;
        [window orderBack:nil];
        NSView *content = window.contentView;
        content.wantsLayer = YES;

        Button *button = [[Button alloc] initWithFrame:NSMakeRect(80, 165, 32, 32)];
        Stretch *stretch = [[Stretch alloc] initWithFrame:NSMakeRect(120, 165, 100, 32)];
        [content addSubview:button];
        [content addSubview:stretch];
        settle(window);
        check(kept(button), @"a button in the title band never moves the window, wherever it is pressed");
        check([CraMonterey dragsWindow:window at:NSMakePoint(170, 190)], @"an empty stretch of the band still does");
        window.movableByWindowBackground = NO;
        settle(window);
        [button setFrameOrigin:NSMakePoint(20, 165)];
        [CraMonterey refreshDragShapeOf:window];
        settle(window);
        check(kept(button) && [CraMonterey dragsWindow:window at:NSMakePoint(96, 190)], @"nor after it moved along the band");
        [button setFrameOrigin:NSMakePoint(80, 165)];
        window.movableByWindowBackground = YES;
        settle(window);
        // What a view holds back is only what shows of it: a list scrolled up under the title bar doesn't hold the whole band.
        NSView *peephole = [[NSView alloc] initWithFrame:NSMakeRect(230, 100, 60, 60)];
        Button *scrolled = [[Button alloc] initWithFrame:NSMakeRect(0, 0, 60, 100)];
        [content addSubview:peephole];
        [peephole addSubview:scrolled];
        settle(window);
        check([CraMonterey dragsWindow:window at:NSMakePoint(260, 190)], @"and what is cut off below the band holds nothing in it");
        [peephole removeFromSuperview];

        NSView *box = [[NSView alloc] initWithFrame:NSMakeRect(50, 40, 100, 100)];
        [content addSubview:box];
        Button *card = [[Button alloc] initWithFrame:NSMakeRect(-20, -20, 140, 140)];
        NSTextField *label = [NSTextField labelWithString:@"label"];
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)];
        for (NSView *v in @[card, label, scroll]) [box addSubview:v];
        [window layoutIfNeeded];
        [window displayIfNeeded];
        check(!box.layer.masksToBounds && !card.layer.masksToBounds, @"a container lets a card's shadow past its edge");
        check(label.layer.masksToBounds && scroll.contentView.layer.masksToBounds, @"AppKit's own controls clip as before");
        check(NSEqualRects(button.visibleRect, button.bounds), @"a button's visible rect, and hover area, is its own");
        check(NSEqualRects(card.visibleRect, NSMakeRect(20, 20, 100, 100)), @"a visible rect is still cut to what holds the view");
        card.layer.masksToBounds = YES;
        card.frame = NSInsetRect(card.frame, 1, 1);
        [window layoutIfNeeded];
        [window displayIfNeeded];
        check(card.layer.masksToBounds, @"a mask a view sets itself stays");
        SEL setClips = NSSelectorFromString(@"setClipsToBounds:");
        ((void (*)(id, SEL, BOOL))objc_msgSend)(box, setClips, YES);
        check(box.layer.masksToBounds, @"clipsToBounds = true clips");
        ((void (*)(id, SEL, BOOL))objc_msgSend)(box, setClips, NO);
        check(!box.layer.masksToBounds && NSEqualRects(button.visibleRect, button.bounds), @"clipsToBounds = false stops it, hover areas as they were");

        // A shadow on a view's own layer, set before the view is in the window, as Cra's menus and preview cards do.
        Button *menu = [[Button alloc] initWithFrame:NSMakeRect(10, 10, 60, 40)];
        menu.wantsLayer = YES;
        menu.layer.shadowOpacity = 0.4;
        menu.layer.shadowRadius = 12;
        [box addSubview:menu];
        [window layoutIfNeeded];
        [window displayIfNeeded];
        check(fabs(menu.layer.shadowOpacity - 0.4) < 0.001, @"a layer's shadow is there once the view joins the window");
        window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [window displayIfNeeded];
        window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
        [window displayIfNeeded];
        check(fabs(menu.layer.shadowOpacity - 0.4) < 0.001 && !menu.layer.masksToBounds, @"and after a change of appearance");
        NSShadow *soft = [NSShadow new];
        soft.shadowColor = NSColor.blackColor;
        soft.shadowBlurRadius = 5;
        menu.shadow = soft;
        [window displayIfNeeded];
        BOOL shown = menu.layer.shadowOpacity > 0.9;
        menu.shadow = nil;
        [window displayIfNeeded];
        check(shown && menu.layer.shadowOpacity == 0 && !menu.layer.masksToBounds, @"an NSShadow comes and goes as asked, and nothing clips after it");
        List *list = [[List alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)];
        list.contentView = [[ListClip alloc] initWithFrame:list.bounds];
        list.documentView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 400)];
        [box addSubview:list];
        [window layoutIfNeeded];
        [window displayIfNeeded];
        check(list.contentView.layer.masksToBounds, @"a list of Cra's own still cuts off what is scrolled away");

        card.frame = CGRectNull;
        check(isfinite(NSMinX(card.frame)) && isfinite(NSMinY(card.frame)), @"an infinite frame raises nothing");

        // The browser window minimized or closed into the menu bar, as a page in it opens a Peek (LittleWindowController.showAsPeek).
        NSWindow *hidden = [[NSWindow alloc] initWithContentRect:NSMakeRect(-9000, -9000, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered defer:NO];
        hidden.releasedWhenClosed = NO;
        BOOL raised = NO;
        @try { [hidden makeMainWindow]; } @catch (NSException *) { raised = YES; }
        check(!raised && !hidden.mainWindow, @"a window that can't be the main one is left as it is");

        NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        [content addSubview:host];
        [window layoutIfNeeded];
        CGFloat inset = host.safeAreaInsets.top;
        [CraMonterey setIgnoresSafeArea:YES forView:host];
        check(inset > 0 && host.safeAreaInsets.top == 0 && [CraMonterey ignoresSafeArea:host], @"a host told to ignore the title bar's safe area does");
        [CraMonterey setIgnoresSafeArea:NO forView:host];
        check(host.safeAreaInsets.top == inset, @"and has it back when told so");

        // Half a page of red, the way a site's icon, a space's own picture and the folder icon picker's Remove button come.
        NSString *svg = @"<?xml version='1.0'?><!-- an icon --><svg xmlns='http://www.w3.org/2000/svg' width='16' height='16' viewBox='0 0 16 16'><rect width='8' height='16' fill='#f00'/></svg>";
        NSImage *picture = [[NSImage alloc] initWithData:[svg dataUsingEncoding:NSUTF8StringEncoding]];
        NSImage *copy = nil;
        @autoreleasepool { copy = [[picture copy] copy]; picture = nil; }
        copy.size = NSMakeSize(32, 32);
        NSBitmapImageRep *drawn = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:32 pixelsHigh:32 bitsPerSample:8 samplesPerPixel:4
            hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:drawn];
        [copy drawInRect:NSMakeRect(0, 0, 32, 32)];
        [NSGraphicsContext.currentContext flushGraphics];
        NSColor *left = [drawn colorAtX:4 y:16], *right = [drawn colorAtX:28 y:16];
        check(copy && left.redComponent > 0.9 && left.alphaComponent > 0.9 && right.alphaComponent < 0.1, @"an SVG is a picture, copied and at any size");
        NSImage *em = [[NSImage alloc] initWithData:[@"<svg xmlns='http://www.w3.org/2000/svg' width='1em' height='1em' viewBox='0 0 24 24'><rect width='12' height='24' fill='#f00'/></svg>" dataUsingEncoding:NSUTF8StringEncoding]];
        [em drawInRect:NSMakeRect(0, 0, 32, 32) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
        [NSGraphicsContext.currentContext flushGraphics];
        check(em.size.width == 32 && [drawn colorAtX:4 y:4].redComponent > 0.9 && [drawn colorAtX:28 y:28].alphaComponent < 0.1, @"one sized in the page's terms fills its room");
        BOOL refused = ![[NSImage alloc] initWithData:[@"<svg><path d=" dataUsingEncoding:NSUTF8StringEncoding]]
            && ![[NSImage alloc] initWithData:[@"<html><body><svg></svg></body></html>" dataUsingEncoding:NSUTF8StringEncoding]];
        check(refused, @"a broken one and a page that holds one are not");
    }
    return failed;
}
