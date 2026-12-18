#import "NFBSplitCoordinator.h"
#include <math.h>
extern id<NFBSplitBackend> NFBCreateOpenSplitBackend(void);
#import "NFBDebugLog.h"

@implementation NFBSplitSnapshot @end

@interface NFBSplitCoordinator ()
@property(nonatomic,strong) id<NFBSplitBackend> backend;
@property(nonatomic,readwrite) NSUInteger generation;
@property(nonatomic,readwrite) NFBSplitPhase phase;
@property(nonatomic,strong,readwrite) NFBSplitSnapshot *snapshot;
@property(nonatomic) BOOL enabled, locked, keyboard, updating;
@property(nonatomic,copy) NSString *identity;
@property(nonatomic,readwrite) NSUInteger operationEpoch;
@end
@implementation NFBSplitCoordinator
+ (instancetype)shared {
    static NFBSplitCoordinator *instance; static dispatch_once_t once;
    dispatch_once(&once, ^{ instance=[self new]; instance.backend=NFBCreateOpenSplitBackend(); });
    return instance;
}
- (void)updateEnabled:(BOOL)enabled locked:(BOOL)locked keyboard:(BOOL)keyboard {
    NSAssert(NSThread.isMainThread,@"split coordinator is main-queue only");
    NSString *identity=[self.backend sceneIdentity];
    BOOL changed=self.enabled!=enabled || self.locked!=locked ||
        self.keyboard!=keyboard || ![self.identity isEqualToString:identity];
    self.enabled=enabled; self.locked=locked; self.keyboard=keyboard;
    self.identity=identity;
    if (changed) self.generation++;
    // Lock/disable takes precedence, without scheduling any unlock recovery.
    if (!enabled || locked) {
        self.snapshot=nil;
        [self.backend closeDesktop];
        self.phase=locked ? NFBSplitPhaseLocked : NFBSplitPhaseDisabled;
    }
}
- (void)reconcile {
    NSAssert(NSThread.isMainThread,@"split coordinator is main-queue only");
    if (self.updating) return;
    self.updating=YES;
    @try {
        if (!self.enabled || self.locked) return;
        NFBSplitPhase next=NFBSplitPhaseNormal;
        if (self.phase!=next) {
            NFBDebugLog(@"split-core: backend=%@ phase=%lu->%lu generation=%lu",self.backend.identifier,
                (unsigned long)self.phase,(unsigned long)next,(unsigned long)self.generation);
            self.phase=next;
        }
    } @finally { self.updating=NO; }
}
- (NFBSplitSnapshot *)captureLayoutInView:(UIView *)root {
    NSAssert(NSThread.isMainThread,@"split coordinator is main-queue only");
    self.snapshot=[self.backend captureLayoutInView:root];
    return self.snapshot;
}
- (BOOL)keyboardRailFitsSnapshot:(NFBSplitSnapshot *)snapshot {
    // Never use retained/stale geometry to expose controls above a live keyboard.
    if (!snapshot || snapshot.status!=NFBSplitSnapshotPresent || !snapshot.lowerApp.length ||
        CGRectIsNull(snapshot.lowerFrame) || CGRectIsEmpty(snapshot.lowerFrame) ||
        !isfinite(snapshot.lowerFrame.origin.x) || !isfinite(snapshot.lowerFrame.origin.y) ||
        !isfinite(snapshot.lowerFrame.size.width) || !isfinite(snapshot.lowerFrame.size.height) ||
        !isfinite(snapshot.rootSize.width) || snapshot.rootSize.width<=0) return NO;
    CGFloat available=snapshot.rootSize.width-CGRectGetMaxX(snapshot.lowerFrame)-8;
    return isfinite(available) && available>=30;
}
- (void)enqueueKeyboardCheck:(dispatch_block_t)block after:(NSTimeInterval)delay {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),block);
}
- (void)schedulePortraitRestoreAfter:(NSTimeInterval)delay {
    if (!self.enabled || self.locked || self.keyboard) return;
    NSUInteger generation=self.generation, operation=self.operationEpoch;
    id<NFBSplitBackend> backend=self.backend;
    NSString *scene=[backend sceneIdentity];
    NSUInteger desktop=[backend desktopSessionIdentifier];
    __weak NFBSplitCoordinator *weakSelf=self;
    [self enqueueKeyboardCheck:^{
        NFBSplitCoordinator *core=weakSelf;
        if (!core || core.generation!=generation || core.operationEpoch!=operation || core.backend!=backend ||
            !core.enabled || core.locked || core.keyboard ||
            ![[backend sceneIdentity] isEqualToString:scene] || [backend desktopSessionIdentifier]!=desktop) return;
        [backend restorePortraitPlacement];
    } after:MAX(0,MIN(0.5,delay))];
}
- (void)beginUserWindowOperation {
    NSAssert(NSThread.isMainThread,@"user window operations require main queue");
    self.generation++; self.operationEpoch++;
    self.snapshot=nil;
}
- (BOOL)closeCurrentWindow {
    if (!self.enabled || self.locked || self.updating) return NO;
    [self beginUserWindowOperation];
    return [self.backend closeCurrentWindow];
}
- (BOOL)fullscreenCurrentWindow {
    if (!self.enabled || self.locked || self.updating) return NO;
    [self beginUserWindowOperation];
    return [self.backend fullscreenCurrentWindow];
}
- (BOOL)rotateWindow:(UIView *)window {
    if (!self.enabled || self.locked || self.updating || !window || [self.backend desktopActive]) return NO;
    [self beginUserWindowOperation];
    return [self.backend rotateWindow:window];
}
- (BOOL)replaceWindowWithDesktop:(UIView *)window {
    if (!self.enabled || self.locked || self.updating) return NO;
    [self beginUserWindowOperation];
    return [self.backend replaceWindowWithDesktop:window];
}
- (void)closeDesktop { [self beginUserWindowOperation]; [self.backend closeDesktop]; }
- (BOOL)installBackend:(id<NFBSplitBackend>)backend {
    NSAssert(NSThread.isMainThread,@"split coordinator is main-queue only");
    if (!backend || self.updating || [self.backend desktopActive] || self.enabled) return NO;
    self.backend=backend; self.identity=nil; self.snapshot=nil; self.generation++;
    return YES;
}
@end
