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

static NSRect kept(NSView *view) {
    return ((NSRect (*)(id, SEL))objc_msgSend)(view, NSSelectorFromString(@"_opaqueRectForWindowMoveWhenInTitlebar"));
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [CraMonterey install];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView backing:NSBackingStoreBuffered defer:NO];
        window.titlebarAppearsTransparent = YES;
        NSView *content = window.contentView;
        content.wantsLayer = YES;

        Button *button = [[Button alloc] initWithFrame:NSMakeRect(80, 165, 32, 32)];
        Stretch *stretch = [[Stretch alloc] initWithFrame:NSMakeRect(120, 165, 100, 32)];
        [content addSubview:button];
        [content addSubview:stretch];
        [window layoutIfNeeded];
        check(NSEqualRects(kept(button), button.bounds), @"a button in the title band keeps its press");
        check(NSIsEmptyRect(kept(stretch)), @"an empty stretch of the band still drags the window");
        check([CraMonterey pressReachesViewAt:NSMakePoint(96, 194) inWindow:window], @"a press on the button's top edge reaches it");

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

        card.frame = CGRectNull;
        check(isfinite(NSMinX(card.frame)) && isfinite(NSMinY(card.frame)), @"an infinite frame raises nothing");

        NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        [content addSubview:host];
        [window layoutIfNeeded];
        CGFloat inset = host.safeAreaInsets.top;
        [CraMonterey setIgnoresSafeArea:YES forView:host];
        check(inset > 0 && host.safeAreaInsets.top == 0 && [CraMonterey ignoresSafeArea:host], @"a host told to ignore the title bar's safe area does");
        [CraMonterey setIgnoresSafeArea:NO forView:host];
        check(host.safeAreaInsets.top == inset, @"and has it back when told so");
    }
    return failed;
}
