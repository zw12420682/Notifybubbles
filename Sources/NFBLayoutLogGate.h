#pragma once
#import <UIKit/UIKit.h>
// Main queue, separate state at each diagnostic site. No work in release logging mode.
static inline BOOL NFBLayoutLogDue(CGRect a, CGRect b, CGRect *oldA, CGRect *oldB, double *last) {
    double now=NSProcessInfo.processInfo.systemUptime;
    if (*last>0 && now-*last<3 && CGRectEqualToRect(a,*oldA) && CGRectEqualToRect(b,*oldB)) return NO;
    *oldA=a; *oldB=b; *last=now; return YES;
}
