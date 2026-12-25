// Only for a throwaway machine on GitHub. Obeys the lines written to /tmp/probe, from inside the app.
#import <AppKit/AppKit.h>
#define SAY(...) ((void)(fprintf(stderr, "PROBE " __VA_ARGS__), fprintf(stderr, "\n")))
static NSWindow *mainWindow(void) {
    for (NSWindow *w in NSApp.windows) if (w.toolbar && w.isVisible && w.frame.size.width > 900) return w;
    return nil;
}
static void find(NSView *v, NSMutableArray *all) {
    if ([v.className hasSuffix:@"Segments"] && [v.superview.className hasSuffix:@"SegmentSeat"]) [all addObject:v];
    for (NSView *s in v.subviews) find(s, all);
}
/// 0 is Shoot and Library, 1 the shooting modes: from left to right.
static NSArray<NSView *> *switches(void) {
    NSMutableArray *all = [NSMutableArray array];
    NSWindow *bar = [mainWindow() standardWindowButton:NSWindowCloseButton].window;
    NSView *root = bar.contentView; while (root.superview) root = root.superview;
    if (root) find(root, all);
    return [all sortedArrayUsingComparator:^(NSView *a, NSView *b) {
        return [@([a convertPoint:NSZeroPoint toView:nil].x) compare:@([b convertPoint:NSZeroPoint toView:nil].x)];
    }];
}
static void mouse(NSView *v, CGFloat part, NSEventType type) {
    NSPoint p = [v convertPoint:NSMakePoint(v.bounds.size.width * part, v.bounds.size.height / 2) toView:nil];
    [NSApp postEvent:[NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:v.window.windowNumber
                                         context:nil eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseDown ? 1 : 0] atStart:NO];
}
static void click(NSUInteger which, CGFloat part) {
    NSArray *all = switches();
    if (which >= all.count) return SAY("no switch %lu", which);
    NSView *v = all[which];
    mouse(v, part, NSEventTypeLeftMouseDown);
    // From another thread, because the switch waits for the release by itself.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{ mouse(v, part, NSEventTypeLeftMouseUp); });
}
static void obey(NSString *line) {
    NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
    SAY("> %s at %.3f", line.UTF8String, NSDate.date.timeIntervalSince1970);
    if ([words[0] isEqual:@"full"]) return [mainWindow() toggleFullScreen:nil];
    if ([words[0] isEqual:@"click"]) return click(words[1].integerValue, words[2].doubleValue);
    if ([words[0] isEqual:@"key"]) {
        unsigned short code = [words[1] isEqual:@"1"] ? 18 : 19;
        NSWindow *w = mainWindow();
        [NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:NSProcessInfo.processInfo.systemUptime
                                      windowNumber:w.windowNumber context:nil characters:words[1] charactersIgnoringModifiers:words[1] isARepeat:NO keyCode:code] atStart:NO];
        return;
    }
    NSWindow *w = mainWindow();
    CGFloat high = NSScreen.screens[0].frame.size.height;
    SAY("%s: active %d key %d full %d bar in %s, its toolbar %s", line.UTF8String, NSApp.isActive, w.isKeyWindow, (w.styleMask & NSWindowStyleMaskFullScreen) != 0,
        [w standardWindowButton:NSWindowCloseButton].window.className.UTF8String, [w standardWindowButton:NSWindowCloseButton].window.toolbar ? "yes" : "NIL");
    NSMutableString *rects = [NSMutableString string];
    for (NSView *v in switches()) {
        NSRect r = [v.window convertRectToScreen:[v convertRect:v.bounds toView:nil]];
        SAY("switch %s with %lu layers", NSStringFromRect(r).UTF8String, v.subviews.count);
        [rects appendFormat:@"%f %f %f %f\n", r.origin.x, high - NSMaxY(r), r.size.width, r.size.height];
    }
    [rects writeToFile:@"/tmp/rects" atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
__attribute__((constructor)) static void begin(void) {
    [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t) {
        NSString *line = [NSString stringWithContentsOfFile:@"/tmp/probe" encoding:NSUTF8StringEncoding error:nil];
        if (!line.length) return;
        [NSFileManager.defaultManager removeItemAtPath:@"/tmp/probe" error:nil];
        obey([line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
    }];
}
