#import "NFBMiniEdgeGuard.h"
#import "NFBInterfaces.h"
#import "NFBDebugLog.h"

@interface NFBMiniEdgeGuard ()
@property(nonatomic,weak) UIView *owner;
@property(nonatomic,strong) NSHashTable<UIView *> *changed;
@end
@implementation NFBMiniEdgeGuard
- (void)restore {
    for (UIView *region in self.changed.allObjects) {
        if (!region.userInteractionEnabled) region.userInteractionEnabled=YES;
    }
    [self.changed removeAllObjects];self.owner=nil;
}
- (void)protect:(UIView *)lower {
    if (!NSThread.isMainThread) return;
    if (lower!=self.owner) { [self restore];self.owner=lower; }
    if (!lower || !lower.window || NFBCheckedBool(lower,@"miniWindowModeEnabled",YES) ||
        NFBCheckedBool(lower,@"isClosingWithKeepAliveAnimation",YES)) { [self restore];return; }
    if (!self.changed) self.changed=[NSHashTable weakObjectsHashTable];
    UIView *overlay=NFBCheckedObject(lower,@"miniModeOverlayView");
    NSMutableSet<UIView *> *seen=[NSMutableSet set];
    for (NSString *key in @[@"allEdgeTouchRegions",@"cornerResizeTouchRegions",@"topLikeTouchRegions",@"bottomLikeTouchRegions",@"leftTouchRegion",@"rightTouchRegion",@"bottomTouchRegion",@"topLeftResizeHandle",@"topRightResizeHandle",@"bottomLeftResizeHandle",@"resizeHandle"]) {
        id value=NFBCheckedObject(lower,key);
        NSArray *items=[value isKindOfClass:NSArray.class] ? value : (value ? @[value] : @[]);
        for (UIView *region in items) {
            if (![region isKindOfClass:UIView.class] || region==lower || region==overlay ||
                region.window!=lower.window || ![region isDescendantOfView:lower] || [seen containsObject:region]) continue;
            [seen addObject:region];
            if (!region.userInteractionEnabled) continue;
            [self.changed addObject:region];region.userInteractionEnabled=NO;
            NFBDebugLog(@"mini116: blocked root=%p key=%@ edge=%p gestures=%lu",lower,key,region,(unsigned long)region.gestureRecognizers.count);
        }
    }
    for (UIView *region in self.changed.allObjects) if (![seen containsObject:region]) {
        if (!region.userInteractionEnabled) region.userInteractionEnabled=YES;
        [self.changed removeObject:region];
    }
}
@end
