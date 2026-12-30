// ax <pid> press|list|has <words>: the first button or menu button whose title or description begins so. On the throwaway machine only.
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/Foundation.h>
static NSString *text(AXUIElementRef e, CFStringRef k) { CFTypeRef v = NULL; if (AXUIElementCopyAttributeValue(e, k, &v)) return @""; id o = CFBridgingRelease(v); return [o isKindOfClass:NSString.class] ? o : @""; }
static int walk(AXUIElementRef e, NSString *mode, NSString *want, int depth) {
    if (depth > 60) return 0;
    NSString *role = text(e, kAXRoleAttribute), *title = text(e, kAXTitleAttribute), *about = text(e, kAXDescriptionAttribute), *value = text(e, kAXValueAttribute);
    if ([mode isEqual:@"list"]) { if (title.length + about.length + value.length) printf("%s|%s|%s|%s\n", role.UTF8String, title.UTF8String, about.UTF8String, value.UTF8String); }
    else if ([mode isEqual:@"switch"]) { if ([role isEqual:@"AXCheckBox"] || [role isEqual:@"AXSwitch"]) { AXError x = AXUIElementPerformAction(e, kAXPressAction); printf("pressed the switch (%d)\n", x); return 1; } }
    else if ([mode isEqual:@"exact"]) { if ([role isEqual:@"AXButton"] && ([title isEqual:want] || [about isEqual:want])) { AXError x = AXUIElementPerformAction(e, kAXPressAction); printf("pressed exactly %s (%d)\n", want.UTF8String, x); return 1; } }
    else if ([mode isEqual:@"click"] || [mode isEqual:@"menu"]) { if ([title hasPrefix:want] || [about hasPrefix:want] || [value hasPrefix:want]) {
        CFTypeRef pv = NULL, sv = NULL; CGPoint p = {0}; CGSize z = {0}; AXUIElementCopyAttributeValue(e, kAXPositionAttribute, &pv); AXUIElementCopyAttributeValue(e, kAXSizeAttribute, &sv);
        if (pv && sv && (AXValueGetValue(sv, kAXValueCGSizeType, &z), z.width < 600)) { AXValueGetValue(pv, kAXValueCGPointType, &p); AXValueGetValue(sv, kAXValueCGSizeType, &z); CGPoint c = CGPointMake(p.x + z.width / 2, p.y + z.height / 2);
            BOOL right = [mode isEqual:@"menu"]; CGEventType kinds[] = {kCGEventMouseMoved, right ? kCGEventRightMouseDown : kCGEventLeftMouseDown, right ? kCGEventRightMouseUp : kCGEventLeftMouseUp};
            for (int i = 0; i < 3; i++) { CGEventRef v = CGEventCreateMouseEvent(NULL, kinds[i], c, right ? kCGMouseButtonRight : kCGMouseButtonLeft); CGEventPost(kCGHIDEventTap, v); CFRelease(v); usleep(90000); }
            printf("clicked %s at %.0f %.0f\n", want.UTF8String, c.x, c.y); return 1; } } }
    else if ([title hasPrefix:want] || [about hasPrefix:want] || ([mode isEqual:@"has"] && [value hasPrefix:want])) {
        if ([mode isEqual:@"has"]) return 1;
        if ([role isEqual:@"AXButton"] || [role isEqual:@"AXCheckBox"]) { AXError x = AXUIElementPerformAction(e, kAXPressAction); printf("pressed %s%s (%d)\n", title.UTF8String, about.UTF8String, x); return 1; }
    }
    CFTypeRef kids = NULL; if (AXUIElementCopyAttributeValue(e, kAXChildrenAttribute, &kids)) return 0;
    NSArray *all = CFBridgingRelease(kids); if (depth == 0) { CFTypeRef w = NULL; if (!AXUIElementCopyAttributeValue(e, kAXWindowsAttribute, &w)) all = CFBridgingRelease(w); }
    for (id k in all) if (walk((__bridge AXUIElementRef)k, mode, want, depth + 1)) return 1;
    return 0;
}
int main(int n, char **a) { @autoreleasepool {
    if (!AXIsProcessTrusted()) fprintf(stderr, "not trusted\n");
    AXUIElementRef app = AXUIElementCreateApplication(atoi(a[1])); AXUIElementSetMessagingTimeout(app, 5);
    int found = walk(app, @(a[2]), n > 3 ? @(a[3]) : @"", 0); return found || !strcmp(a[2], "list") ? 0 : 1;
} }
