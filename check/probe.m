// Only for the check on GitHub's throwaway machine. Obeys the lines written to /tmp/probe.
#import <AppKit/AppKit.h>
static void dump(NSView *v, int depth) {
    CGColorRef c = v.layer.backgroundColor;
    fprintf(stderr, "PROBE %*s%s %s%s a%.2f%s%s\n", depth * 2, "", v.className.UTF8String, NSStringFromRect(v.frame).UTF8String, v.isHidden ? " HIDDEN" : "", v.alphaValue,
            v.isOpaque ? " opaque" : "", c ? [NSString stringWithFormat:@" %@", [NSColor colorWithCGColor:c]].UTF8String : "");
    if (depth < 5) for (NSView *s in v.subviews) dump(s, depth + 1);
}
static NSWindow *mainWindow(void) {
    for (NSWindow *w in NSApp.windows) if (w.toolbar && w.isVisible && (w.styleMask & NSWindowStyleMaskTitled) && [w.title length] && w.frame.size.width > 900 && ![w.className containsString:@"FullScreen"]) return w;
    return nil;
}
static void obey(NSString *line) {
    NSWindow *w = mainWindow();
    NSView *bar = [w standardWindowButton:NSWindowCloseButton].superview;
    if ([line isEqual:@"full"]) {
        w.contentMinSize = NSMakeSize(400, 300); w.minSize = NSMakeSize(400, 300);
        w.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
        [w toggleFullScreen:nil];
    }
    else if ([line hasPrefix:@"ground"]) { for (NSView *s in bar.subviews) if ([s.className containsString:@"Ground"] && ![s.className hasPrefix:@"NS"]) s.hidden = [line hasSuffix:@"off"]; }
    else if ([line hasPrefix:@"mouse"]) {
        CGPoint p = CGPointMake(700, [line hasSuffix:@"top"] ? 0 : 600);
        CGWarpMouseCursorPosition(p);
        CGEventRef e = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, p, 0); CGEventPost(kCGHIDEventTap, e); CFRelease(e);
    } else {
        fprintf(stderr, "PROBE == %s active %d key %d mask %lx transparent %d\n", line.UTF8String, NSApp.isActive, w.isKeyWindow, (unsigned long)w.styleMask, w.titlebarAppearsTransparent);
        for (NSWindow *o in NSApp.windows) if (o.isVisible) fprintf(stderr, "PROBE window %s %s\n", o.className.UTF8String, NSStringFromRect(o.frame).UTF8String);
        fprintf(stderr, "PROBE bar in %s\n", bar.window.className.UTF8String);
        dump(bar.superview ?: bar, 0);
    }
}
__attribute__((constructor)) static void begin(void) {
    [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *t) {
        NSString *line = [NSString stringWithContentsOfFile:@"/tmp/probe" encoding:NSUTF8StringEncoding error:nil];
        if (!line.length) return;
        [NSFileManager.defaultManager removeItemAtPath:@"/tmp/probe" error:nil];
        obey([line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
    }];
}
