// The largest size this machine's display can have.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
int main(void) {
    CGDirectDisplayID d = CGMainDisplayID();
    NSArray *modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(d, (__bridge CFDictionaryRef)@{(id)kCGDisplayShowDuplicateLowResolutionModes: @YES}));
    CGDisplayModeRef best = NULL;
    for (id m in modes) {
        CGDisplayModeRef mode = (__bridge CGDisplayModeRef)m;
        printf("mode %zux%zu pixels %zu usable %d\n", CGDisplayModeGetWidth(mode), CGDisplayModeGetHeight(mode), CGDisplayModeGetPixelWidth(mode), CGDisplayModeIsUsableForDesktopGUI(mode));
        size_t w = CGDisplayModeGetWidth(mode);
        if (w <= 2100 && CGDisplayModeIsUsableForDesktopGUI(mode) && (!best || w > CGDisplayModeGetWidth(best))) best = mode;
    }
    if (best) {
        CGDisplayConfigRef c; CGBeginDisplayConfiguration(&c); CGConfigureDisplayWithDisplayMode(c, d, best, NULL);
        printf("set %d to %zux%zu\n", CGCompleteDisplayConfiguration(c, kCGConfigureForSession), CGDisplayModeGetWidth(best), CGDisplayModeGetHeight(best));
    }
    return 0;
}
