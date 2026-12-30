// screen <w> <h>: a second, sharp (2x) display for as long as it runs, made the main one. Throwaway machine only.
#import <AppKit/AppKit.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue; @property(retain) NSString *name; @property unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum; @property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)w height:(unsigned int)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned int hiDPI; @property(retain) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(id)d; - (BOOL)applySettings:(id)s; @property(readonly) unsigned int displayID;
@end
int main(int n, char **a) { @autoreleasepool {
    [NSApplication sharedApplication]; unsigned w = atoi(a[1]), h = atoi(a[2]); setbuf(stdout, NULL);
    CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new]; d.queue = dispatch_get_main_queue(); d.name = @"Film"; d.maxPixelsWide = w * 2; d.maxPixelsHigh = h * 2;
    d.sizeInMillimeters = CGSizeMake(w * .2, h * .2); d.productID = 0x1234; d.vendorID = 0x3456; d.serialNum = 1;
    CGVirtualDisplay *v = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d]; CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new];
    s.hiDPI = 1; s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:w height:h refreshRate:60]];
    BOOL ok = [v applySettings:s]; sleep(2); CGDirectDisplayID old = CGMainDisplayID();
    CGDisplayConfigRef c; CGBeginDisplayConfiguration(&c); CGConfigureDisplayOrigin(c, v.displayID, 0, 0); CGConfigureDisplayOrigin(c, old, w, 0); CGError e = CGCompleteDisplayConfiguration(c, kCGConfigureForSession); sleep(1);
    CGDisplayModeRef m = CGDisplayCopyDisplayMode(v.displayID); printf("display %u ok %d move %d main %u points %zu pixels %zu\n", v.displayID, ok, e, CGMainDisplayID(), CGDisplayModeGetWidth(m), CGDisplayModeGetPixelWidth(m));
    [[NSRunLoop mainRunLoop] run];
} }
