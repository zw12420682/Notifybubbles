#import "NFBSplitCoordinator.h"
#import "NFBWindowControls.h"
#import "NFBDesktopHost.h"
#import "NFBWindowState.h"
#import "NFBTrollOpen.h"
#import "NFBInterfaces.h"
#include <string.h>
@interface NFBOpenSplitBackend : NSObject <NFBSplitBackend>
@end
@implementation NFBOpenSplitBackend
- (NSString *)identifier { return @"open-compat"; }
- (NSString *)sceneIdentity { return [NSString stringWithFormat:@"%@|%p",NFBCurrentWindowState().sceneKey ?: @"unknown",NFBCurrentWindowState().floatingWindow]; }
- (NFBSplitSnapshot *)captureLayoutInView:(UIView *)root {
    NFBSplitSnapshot *snapshot=[NFBSplitSnapshot new];
    snapshot.sceneIdentity=[self sceneIdentity];
    snapshot.lowerApp=NFBSplitAttachmentApp();
    snapshot.lowerWindow=NFBDesktopActionWindow();
    snapshot.lowerFrame=NFBSplitFrameInView(root);
    NFBOpenWindowObservation *observation=NFBCaptureOpenWindows();
    snapshot.rootSize=root.bounds.size;
    snapshot.desktopSessionIdentifier=NFBDesktopSessionIdentifier();
    if (!root.window || !observation.classAvailable || !observation.sceneAvailable)
        snapshot.status=NFBSplitSnapshotUnknown;
    else if (snapshot.lowerApp.length && !CGRectIsNull(snapshot.lowerFrame) && !CGRectIsEmpty(snapshot.lowerFrame))
        snapshot.status=NFBSplitSnapshotPresent;
    else snapshot.status=snapshot.lowerApp.length ? NFBSplitSnapshotUnknown : NFBSplitSnapshotAbsent;
    return snapshot;
}
- (void)restorePortraitPlacement { NFBRecheckSplitPlacement(); }
- (BOOL)closeCurrentWindow { return NFBCloseCurrentSplit(); }
- (BOOL)fullscreenCurrentWindow { return NFBFullscreenCurrentFloatingWindow(); }
- (BOOL)rotateWindow:(UIView *)window {
    Class cls=NFBTrollFloatingWindowClass();
    if (!NSThread.isMainThread || !cls || ![window isKindOfClass:cls] ||
        !window.window || window.hidden || window.alpha<0.01) return NO;
    if (NFBCheckedBool(window,@"miniWindowModeEnabled",YES) ||
        NFBCheckedBool(window,@"isClosingWithKeepAliveAnimation",YES)) return NO;
    SEL rotate=NSSelectorFromString(@"rotateButtonTapped");
    NSMethodSignature *sig=NFBSignature(window,rotate);
    if (!sig || sig.numberOfArguments!=2 || strcmp(sig.methodReturnType,@encode(void))) return NO;
    @try {
        ((void (*)(id,SEL))objc_msgSend)(window,rotate);
        NFBInvalidateWindowState(); return YES;
    } @catch (__unused NSException *error) { return NO; }
}
- (void)closeDesktop { NFBCloseDesktopSplit(); }
- (BOOL)replaceWindowWithDesktop:(UIView *)window { return NFBReplaceSplitWithDesktop(window); }
- (BOOL)desktopActive { return NFBDesktopSplitActive(); }
- (NSUInteger)desktopSessionIdentifier { return NFBDesktopSessionIdentifier(); }
@end

id<NFBSplitBackend> NFBCreateOpenSplitBackend(void) { return [NFBOpenSplitBackend new]; }
