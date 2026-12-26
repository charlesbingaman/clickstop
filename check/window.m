// Prints the number of the largest window of a process.
#import <AppKit/AppKit.h>
int main(int n, char **a) { @autoreleasepool {
    NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID)); double most = 1e9; int found = 0;
    for (NSDictionary *w in all) if ([w[@"kCGWindowOwnerPID"] intValue] == atoi(a[1]) && [w[@"kCGWindowIsOnscreen"] boolValue]) {
        double size = [w[@"kCGWindowBounds"][@"Width"] doubleValue] * [w[@"kCGWindowBounds"][@"Height"] doubleValue];
        if (size > 150000 && size < most) { most = size; found = [w[@"kCGWindowNumber"] intValue]; }
    }
    printf("%d\n", found);
} }
