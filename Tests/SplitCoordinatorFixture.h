#import "NFBSplitCoordinator.h"
@interface NFBLiteBackendFixture : NSObject <NFBSplitBackend>
@property(nonatomic) BOOL desktop;
@property(nonatomic) NSUInteger closes,opens,rotations,restores,windowCloses;
@property(nonatomic,copy) NSString *scene;
@end
@implementation NFBLiteBackendFixture
- (NSString *)identifier { return @"lite-fixture"; }
- (NSString *)sceneIdentity { return self.scene ?: @"home"; }
- (NFBSplitSnapshot *)captureLayoutInView:(UIView *)root {
 NFBSplitSnapshot *s=[NFBSplitSnapshot new];s.rootSize=root.bounds.size;
 s.lowerApp=@"B";s.lowerFrame=CGRectMake(0,180,300,600);s.status=NFBSplitSnapshotPresent;return s;
}
- (void)restorePortraitPlacement { self.restores++; }
- (BOOL)closeCurrentWindow { self.windowCloses++;return YES; }
- (BOOL)fullscreenCurrentWindow { return YES; }
- (BOOL)rotateWindow:(UIView *)window { (void)window;self.rotations++;return YES; }
- (void)closeDesktop { self.closes++;self.desktop=NO; }
- (BOOL)replaceWindowWithDesktop:(UIView *)window { (void)window;self.opens++;self.desktop=!self.desktop;return YES; }
- (BOOL)desktopActive { return self.desktop; }
- (NSUInteger)desktopSessionIdentifier { return self.desktop?1:0; }
@end
id<NFBSplitBackend> NFBCreateOpenSplitBackend(void) { return [NFBLiteBackendFixture new]; }
@interface NFBLiteCoreFixture : NFBSplitCoordinator
@property(nonatomic,strong) NSMutableArray *pending;
@end
@implementation NFBLiteCoreFixture
- (void)enqueueKeyboardCheck:(dispatch_block_t)block after:(NSTimeInterval)delay {
 (void)delay;if (!self.pending) self.pending=[NSMutableArray array];[self.pending addObject:[block copy]];
}
- (void)drain { NSArray *jobs=[self.pending copy];[self.pending removeAllObjects];for (dispatch_block_t block in jobs) block(); }
@end
static void RunSplitCoordinatorTests(void) {
 NFBLiteCoreFixture *core=[NFBLiteCoreFixture new];NFBLiteBackendFixture *backend=[NFBLiteBackendFixture new];
 Check([core installBackend:backend],@"lite backend installed before enabling");
 [core updateEnabled:YES locked:NO keyboard:NO];[core reconcile];
 Check(core.phase==NFBSplitPhaseNormal,@"lite core stays native normal phase");
 NSUInteger operation=core.operationEpoch;[core beginUserWindowOperation];
 Check(core.operationEpoch==operation+1,@"explicit operations invalidate old gesture targets");
 [core schedulePortraitRestoreAfter:0];[core drain];
 Check(backend.restores==1,@"ordinary portrait restore preserved");
 [core schedulePortraitRestoreAfter:0];[core beginUserWindowOperation];[core drain];
 Check(backend.restores==1,@"explicit operation cancels pending portrait restore");
 [core schedulePortraitRestoreAfter:0];[core updateEnabled:YES locked:NO keyboard:YES];[core drain];
 Check(backend.restores==1,@"keyboard cancels old restore");
 Check([core closeCurrentWindow] && backend.windowCloses==1,@"exact current-window close retained");
 Check([core replaceWindowWithDesktop:[UIView new]] && backend.desktop,@"manual house desktop retained");
 Check(![core rotateWindow:[UIView new]],@"manual desktop cannot be rotated as an app");
 [core closeDesktop];Check(!backend.desktop,@"manual desktop closes normally");
 Check([core rotateWindow:[UIView new]] && backend.rotations==1,@"native app rotation preserved");
 [core replaceWindowWithDesktop:[UIView new]];
 [core updateEnabled:YES locked:YES keyboard:NO];[core reconcile];
 Check(!backend.desktop && core.phase==NFBSplitPhaseLocked,@"lock restores borrowed desktop");
 Check(![core closeCurrentWindow],@"locked actions rejected");
 [core updateEnabled:NO locked:NO keyboard:NO];
 Check(core.phase==NFBSplitPhaseDisabled,@"master disable preserved");
}
