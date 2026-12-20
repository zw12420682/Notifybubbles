#pragma once
#import <UIKit/UIKit.h>
static inline CGRect NFBStatusBand(UIView *background, CGRect pane) {
    UIWindow *host=background.window;
    CGFloat top=host.safeAreaInsets.top;
    for (UIWindow *candidate in host.windowScene.windows)
        if (!candidate.hidden && candidate.alpha>.01 && CGSizeEqualToSize(candidate.bounds.size,host.bounds.size))
            top=MAX(top,candidate.safeAreaInsets.top);
    if (!host || !isfinite(top) || top<=0 || top>=host.bounds.size.height/3) return CGRectZero;
    CGRect strip=host.bounds; strip.size.height=top;
    CGRect band=CGRectIntersection(background.bounds,[background convertRect:strip fromView:host]);
    if (CGRectIsEmpty(band) || !isfinite(CGRectGetMaxY(band)) || CGRectGetMaxY(band)>CGRectGetMinY(pane)) return CGRectZero;
    return band;
}
