#import "NFBMovieInternal.h"
#import "NFBDesktopHost.h"
#import "NFBDebugLog.h"
#import "NFBStatusBand.h"
@interface NFBMovieCutoutLayer : CAShapeLayer
@property(nonatomic) CGRect cachedHole, cachedStatusBand;
@property(nonatomic) CGRect cachedBounds;
@property(nonatomic) CGFloat cachedRadius;
@end
@implementation NFBMovieCutoutLayer
@end
static NSMapTable<UIView *, UIView *> *movieBackdrops;
void NFBMoviePrepareBackdrop(void) {
    if (!movieBackdrops) movieBackdrops = [NSMapTable weakToStrongObjectsMapTable];
}
void NFBMoviePlaceBlack(UIView *parent,CGRect area,NSArray<UIView *> *windows) {
    UIView *black = [movieBackdrops objectForKey:parent];
    if (!black) {
        black = [UIView new]; black.backgroundColor = UIColor.blackColor;
        black.userInteractionEnabled = NO; black.accessibilityElementsHidden = YES;
        [movieBackdrops setObject:black forKey:parent];
    }
    if (!CGRectEqualToRect(black.frame,area)) black.frame = area;
    // Insert behind the lowest floating sibling, never above another app.
    UIView *lowest = nil;
    for (UIView *child in parent.subviews) if ([windows containsObject:child]) { lowest = child; break; }
    if (lowest) {
        NSArray *siblings=parent.subviews;
        NSUInteger bi=[siblings indexOfObjectIdenticalTo:black], li=[siblings indexOfObjectIdenticalTo:lowest];
        if (black.superview!=parent || bi==NSNotFound || li==NSNotFound || bi+1!=li)
            [parent insertSubview:black belowSubview:lowest];
    }
}
void NFBMovieMaskBlack(NSArray<UIWindow *> *touchHosts) {
    // The host is now above the desktop for native touch delivery. Its black
    // backdrop must NOT rise over the hosted desktop pixels. Cut the pane and native top band
    // out of the backdrop; keep the rest pure black and all layers noninteractive.
    UIView *desktopCutout = NFBDesktopIndependentAnchor() ?: NFBMovieState()->anchor;
    for (UIView *parent in movieBackdrops.keyEnumerator.allObjects) {
        UIView *black = [movieBackdrops objectForKey:parent];
        if ([touchHosts containsObject:parent.window] && desktopCutout.window) {
            CGRect hole = [desktopCutout convertRect:desktopCutout.bounds toView:black];
            // Close the rectangular corner leaks around the rounded desktop.
            // Convert the committed pane radius to this backdrop's coordinates.
            CGFloat radius = NFBDesktopSplitCornerRadius();
            CGFloat scale = hole.size.width / MAX(1, desktopCutout.bounds.size.width);
            if (!isfinite(radius) || radius < 0) radius = 0;
            radius = MIN(radius * scale, MIN(hole.size.width, hole.size.height) / 2);
            NFBMovieCutoutLayer *mask = [black.layer.mask isKindOfClass:NFBMovieCutoutLayer.class]
                ? (NFBMovieCutoutLayer *)black.layer.mask : nil;
            CGRect band=(!NFBMovieState()->portrait && !NFBMovieDesktopParked()) ? NFBStatusBand(black,hole) : CGRectZero;
            BOOL cutoutChanged = !mask || !CGRectEqualToRect(mask.cachedStatusBand,band) || !CGRectEqualToRect(mask.cachedHole,hole) ||
                !CGRectEqualToRect(mask.cachedBounds,black.bounds) || fabs(mask.cachedRadius-radius)>0.001;
            if (cutoutChanged) {
                if (!mask) mask = [NFBMovieCutoutLayer layer];
                UIBezierPath *path = [UIBezierPath bezierPathWithRect:black.bounds];
                [path appendPath:[UIBezierPath bezierPathWithRoundedRect:hole cornerRadius:radius]];
                [CATransaction begin]; [CATransaction setDisableActions:YES];
                mask.frame = black.bounds; mask.fillRule = kCAFillRuleEvenOdd;
                if (!CGRectIsEmpty(band)) [path appendPath:[UIBezierPath bezierPathWithRect:band]];
                mask.cachedStatusBand=band;
                NFBDebugLog(@"movie-status-band: host=%p band=%@ desktop=%@",parent.window,NSStringFromCGRect(band),NSStringFromCGRect(hole));
                mask.path = path.CGPath; mask.fillColor = UIColor.blackColor.CGColor;
                mask.cachedHole=hole; mask.cachedBounds=black.bounds; mask.cachedRadius=radius;
                black.layer.mask = mask; [CATransaction commit];
            }
        } else if (black.layer.mask) black.layer.mask = nil;
    }
}
void NFBMoviePruneBlack(NSHashTable *parents) {
    for (UIView *parent in movieBackdrops.keyEnumerator.allObjects) if (![parents containsObject:parent]) {
        [[movieBackdrops objectForKey:parent] removeFromSuperview];
        [movieBackdrops removeObjectForKey:parent];
    }
}
