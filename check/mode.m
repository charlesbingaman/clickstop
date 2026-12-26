// The largest mode of the throwaway machine's display that is not larger than 1920 points.
#import <ApplicationServices/ApplicationServices.h>
int main(void) {
    CGDirectDisplayID d = CGMainDisplayID(); CFArrayRef all = CGDisplayCopyAllDisplayModes(d, NULL); CGDisplayModeRef best = NULL;
    for (CFIndex i = 0; i < CFArrayGetCount(all); i++) {
        CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(all, i);
        printf("mode %zu x %zu\n", CGDisplayModeGetWidth(m), CGDisplayModeGetHeight(m));
        if (CGDisplayModeGetWidth(m) <= 1920 && (!best || CGDisplayModeGetWidth(m) * CGDisplayModeGetHeight(m) > CGDisplayModeGetWidth(best) * CGDisplayModeGetHeight(best))) best = m;
    }
    CGDisplayConfigRef c; CGBeginDisplayConfiguration(&c); CGConfigureDisplayWithDisplayMode(c, d, best, NULL);
    printf("set %d\n", CGCompleteDisplayConfiguration(c, kCGConfigurePermanently));
}
