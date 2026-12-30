// click <x> <y>, on the throwaway machine only.
#import <ApplicationServices/ApplicationServices.h>
int main(int n, char **a) {
    CGPoint p = CGPointMake(atof(a[1]), atof(a[2]));
    CGEventType kinds[] = {kCGEventMouseMoved, kCGEventLeftMouseDown, kCGEventLeftMouseUp};
    for (int i = 0; i < (n > 3 ? 1 : 3); i++) { CGEventRef e = CGEventCreateMouseEvent(NULL, kinds[i], p, 0); CGEventPost(kCGHIDEventTap, e); CFRelease(e); usleep(80000); }
}
