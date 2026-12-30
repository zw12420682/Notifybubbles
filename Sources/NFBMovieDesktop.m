#import "NFBMovieInternal.h"
#import "NFBDesktopHost.h"
#import "NFBDebugLog.h"
#import "NFBMovieHandoff.h"
#import "NFBSplitCoordinator.h"
#import "NFBWindowState.h"
#import "NFBKeyboard.h"
#import "NFBWindowKind.h"
static NSUInteger NFBSwipeSession,NFBSwipeEpoch;
static CFTimeInterval NFBSwipeUntil;
static __weak UIView *NFBSwipePane;
void NFBMovieNoteSwipe(UIView *window,NSUInteger sid,NSUInteger op) {
    NFBSwipeSession=sid;NFBSwipeEpoch=op;NFBSwipePane=window;NFBSwipeUntil=CACurrentMediaTime()+.9;
}
BOOL NFBReplaceObservedSplitWithDesktop(UIView *window) {
    if (!NFBMovieState()->active) return NFBReplaceSplitWithDesktop(window);
    NFBOpenWindowObservation *observation=NFBCaptureOpenWindows();
    if (!window || window!=observation.portrait || !observation.landscapeWindows.count) return NO;
    NSUInteger retained=NFBMovieOwnsDesktopSession() ? NFBMovieState()->desktopSession : 0;
    UIView *anchor=nil;
    if (!retained) {
        UIView *parent=window.superview;
        if (!parent.window) return NO;
        CGRect area=[parent convertRect:parent.window.bounds fromView:parent.window];
        CGRect pane=NFBMovieStandardPane(area);
        if (!NFBMovieValidLower(pane,area)) return NO;
        anchor=[[UIView alloc] initWithFrame:pane];
        anchor.userInteractionEnabled=NO;
        [parent addSubview:anchor];
    }
    BOOL replaced=NFBReplaceMoviePaneWithAnchor(window, retained, anchor);
    [anchor removeFromSuperview];
    if (!replaced) return NO;
    NFBMovieState()->desktopSession=NFBDesktopSessionIdentifier();
    NFBMovieState()->ownsDesktop=NFBMovieState()->desktopSession!=0;
    NFBMovieState()->attempted=NFBMovieState()->ownsDesktop;
    if (NFBMovieState()->ownsDesktop && !retained) NFBSetMovieDesktopParked(NFBMovieState()->desktopSession, NO);
    NFBMovieState()->readAt=0;
    NFBDebugLog(@"movie-desktop: house session=%lu reused=%d",(unsigned long)NFBMovieState()->desktopSession,retained!=0);
    return YES;
}
static __weak UIView *NFBOpeningLower;
static __weak UIWindow *NFBOpeningHost;
static NSString *NFBOpeningApp;
static NSUInteger NFBOpeningSession,NFBOpeningOperation,NFBOpeningToken;
static CFTimeInterval NFBOpeningTime;
static void NFBClearOpening(BOOL discarded) {
    if (discarded && NFBOpeningApp.length) NFBDiscardTransientLaunch(NFBOpeningSession,NFBOpeningApp);
    NFBOpeningLower=nil;NFBOpeningHost=nil;NFBOpeningApp=nil;NFBOpeningSession=0;++NFBOpeningToken;
}
static BOOL NFBConfirmOpening(UIView *pane, NSUInteger identifier, CFTimeInterval now) {
    NSUInteger op=NFBSplitCoordinator.shared.operationEpoch;
    NSString *bundle=appOfWindow(pane);
    BOOL same=NFBOpeningSession==identifier && NFBOpeningOperation==op && pane==NFBOpeningLower &&
        NFBOpeningHost==pane.window && [NFBOpeningApp isEqual:bundle];
    CGRect frame=[pane convertRect:pane.bounds toView:pane.window];
    BOOL valid=pane.window && bundle.length && visibleView(pane) && pane.alpha>.01 &&
        isfinite(frame.origin.x) && isfinite(frame.origin.y) && frame.size.width>=120 && frame.size.height>=180 &&
        CGRectIntersectsRect(frame,pane.window.bounds) && boolStateOf(pane,@"isClosingWithKeepAliveAnimation")==0 &&
        NFBExpandedWindowKind(boolStateOf(pane,@"miniWindowModeEnabled"),boolStateOf(pane,@"isTransitioningFromMiniMode"),
            orientationOf(pane,@"sceneOrientation"),orientationOf(pane,@"containerOrientation"))==1;
    if (NFBMovieHandoffReady(same,valid,now-NFBOpeningTime)) {
        NFBDebugLog(@"movie-handoff: commit session=%lu app=%@",(unsigned long)identifier,bundle);
        NFBClearOpening(NO);return YES;
    }
    if (!valid) { NFBClearOpening(same);return NO; }
    if (!same) {
        NFBOpeningSession=identifier;NFBOpeningOperation=op;NFBOpeningTime=now;
        NFBOpeningLower=pane;NFBOpeningHost=pane.window;NFBOpeningApp=[bundle copy];
        NSUInteger token=++NFBOpeningToken, generation=NFBMovieState()->generation;
        NFBDebugLog(@"movie-handoff: candidate session=%lu app=%@",(unsigned long)identifier,bundle);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,170*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if (generation!=NFBMovieState()->generation || !NFBMovieState()->active || token!=NFBOpeningToken || identifier!=NFBDesktopSessionIdentifier() ||
                op!=NFBSplitCoordinator.shared.operationEpoch || NFBDesktopSwitcherVisible() || NFBMovieDesktopParked()) return;
            @try { NFBInvalidateWindowState();NFBMovieState()->readAt=0;[NFBSplitCoordinator.shared reconcile]; }
            @catch (NSException *e) { NFBErrorLog(@"movie-handoff: %@",e.name); }
        });
    }
    return NO;
}
static NSUInteger NFBLossSession,NFBLossToken;
static CFTimeInterval NFBLossStart;
static void NFBClearLoss(void) {
    if (NFBLossSession) { NFBLossSession=0;++NFBLossToken; }
}
static void NFBRevisitLoss(NSUInteger sid,NSUInteger token,int ms) {
    NSUInteger generation=NFBMovieState()->generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)ms*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (generation!=NFBMovieState()->generation || !NFBMovieState()->active || token!=NFBLossToken || sid!=NFBLossSession || sid!=NFBDesktopSessionIdentifier() ||
            !NFBMovieOwnsDesktopSession() || !NFBMovieDesktopParked() || NFBDesktopSwitcherVisible()) return;
        @try { NFBInvalidateWindowState();NFBMovieState()->readAt=0;[NFBSplitCoordinator.shared reconcile]; }
        @catch (NSException *error) { NFBErrorLog(@"movie-loss: %@",error.name); }
    });
}
// YES retains the last committed frame during a transient lower loss.
BOOL NFBMovieAdvanceDesktop(BOOL enabled,BOOL explicitlyClosed,NFBOpenWindowObservation *observation,CFTimeInterval now) {
    BOOL parkedOwner=NFBMovieState()->active && NFBMovieState()->ownsDesktop && NFBMovieState()->desktopSession &&
        NFBMovieState()->desktopSession==NFBDesktopSessionIdentifier() && NFBMovieDesktopParked();
    if (!parkedOwner || (observation.portrait && observation.portrait!=NFBSwipePane) || now>NFBSwipeUntil ||
        NFBSwipeEpoch!=NFBSplitCoordinator.shared.operationEpoch) NFBSwipeSession=0;
    if (parkedOwner && !observation.portrait) {
        BOOL swipe=NFBSwipeSession==NFBMovieState()->desktopSession;
        BOOL keyboard=NFBKeyboardVisible();
        if (!swipe && NFBLossSession!=NFBMovieState()->desktopSession) {
            NFBLossSession=NFBMovieState()->desktopSession;NFBLossStart=now;++NFBLossToken;
            NFBDebugLog(@"movie-loss: hold session=%lu keyboard=%d",(unsigned long)NFBMovieState()->desktopSession,keyboard);
            NFBRevisitLoss(NFBMovieState()->desktopSession,NFBLossToken,250);
            NFBRevisitLoss(NFBMovieState()->desktopSession,NFBLossToken,870);
        }
        if (NFBHoldMissingLower(now-NFBLossStart,keyboard,swipe)) return NFBMovieState()->active;
        NFBDebugLog(@"movie-loss: resume session=%lu swipe=%d keyboard=%d elapsed=%.3f",(unsigned long)NFBMovieState()->desktopSession,swipe,keyboard,swipe?0.:now-NFBLossStart);
        NFBSwipeSession=0;
    } else if (parkedOwner && NFBLossSession==NFBMovieState()->desktopSession) {
        NFBDebugLog(@"movie-loss: recovered session=%lu elapsed=%.3f",(unsigned long)NFBMovieState()->desktopSession,now-NFBLossStart);
    }
    NFBClearLoss();
    NFBMovieState()->portrait = nil;
    // Reuse the same frontmost portrait selection as the rail. Never choose
    // an arbitrary first window from UIWindowScene enumeration order.
    NFBMovieState()->portrait=observation.portrait;
    if (NFBMovieState()->active && NFBMovieState()->ownsDesktop && NFBMovieState()->desktopSession==NFBDesktopSessionIdentifier()) {
        if (NFBMovieState()->portrait && !NFBMovieDesktopParked()) {
            if (!NFBConfirmOpening(NFBMovieState()->portrait,NFBMovieState()->desktopSession,now)) NFBMovieState()->portrait=nil;
        } else if (NFBOpeningSession) {
            BOOL lost=!NFBMovieState()->portrait && NFBOpeningSession==NFBMovieState()->desktopSession &&
                NFBOpeningOperation==NFBSplitCoordinator.shared.operationEpoch;
            if (lost) NFBDebugLog(@"movie-handoff: skipped transient app=%@",NFBOpeningApp);
            NFBClearOpening(lost);
        }
        NFBSetMovieDesktopParked(NFBMovieState()->desktopSession, NFBMovieState()->portrait != nil);
    } else if (NFBOpeningSession) NFBClearOpening(NO);
    if (!NFBMovieState()->active) {
        if (NFBMovieState()->ownsDesktop && NFBMovieState()->desktopSession==NFBDesktopSessionIdentifier()) {
            if (enabled && explicitlyClosed) NFBCloseMovieDesktopWithTransition(NFBMovieState()->desktopSession);
            else NFBCloseDesktopSplit();
        }
        NFBMovieState()->ownsDesktop = NO; NFBMovieState()->attempted = NO; NFBMovieState()->recoveryUsed = NO;
        [NFBMovieState()->anchor removeFromSuperview]; NFBMovieState()->anchor = nil;
        NFBMovieState()->lowerScreen = CGRectZero;
    }
    return NO;
}
void NFBMovieEnsureDesktop(NFBOpenWindowObservation *observation,NSArray<UIView *> *windows,BOOL nfbEnteringMovie,BOOL classAvailable,BOOL sceneAvailable) {
    // Rearm only once after losing a previously owned session, and only in
    // a complete observation with no lower app and no replacement desktop.
    if (NFBMovieState()->active && classAvailable && sceneAvailable && !NFBMovieState()->portrait &&
        NFBMovieState()->ownsDesktop && NFBMovieState()->desktopSession && !NFBDesktopSessionIdentifier() &&
        !NFBMovieState()->recoveryUsed && NFBMovieState()->anchor.window &&
        NFBMovieValidLower(NFBMovieState()->anchor.frame, NFBMovieState()->anchor.superview.bounds)) {
        NFBMovieState()->recoveryUsed=YES;
        NFBMovieState()->attempted=NO;
        NFBDebugLog(@"movie-desktop: recover lost session=%lu",(unsigned long)NFBMovieState()->desktopSession);
    }
    if (NFBMovieState()->active && !NFBMovieState()->portrait && NFBMovieState()->anchor.window && !NFBMovieState()->attempted &&
        NFBMovieValidLower(NFBMovieState()->anchor.frame, NFBMovieState()->anchor.superview.bounds)) {
        // Geometry is committed before consuming the one-shot attempt. Invalid
        // close-animation samples never create a failed desktop transaction.
        NFBMovieState()->attempted = YES;
        NSString *nfbFront=nil;
        if (nfbEnteringMovie && observation.landscapeWindows.count==1 && !NFBDesktopSplitActive()) {
            NSString *upper=appOfWindow(observation.landscapeWindows.firstObject);
            NFBInvalidateWindowState();
            NFBWindowState *current=NFBCurrentWindowState();
            if (upper.length && !current.home && current.frontApp.length && ![upper isEqual:current.frontApp]) nfbFront=[current.frontApp copy];
        }
        if (!NFBDesktopSplitActive()) NFBMovieState()->ownsDesktop = NFBShowDesktopInSplit(NFBMovieState()->anchor);
        NFBMovieState()->desktopSession=NFBMovieState()->ownsDesktop ? NFBDesktopSessionIdentifier() : 0;
        if (NFBMovieState()->ownsDesktop) NFBSetMovieDesktopParked(NFBMovieState()->desktopSession, NO);
        if (NFBMovieState()->ownsDesktop && nfbFront.length) {
            NSUInteger sid=NFBMovieState()->desktopSession, epoch=NFBSplitCoordinator.shared.operationEpoch, generation=NFBMovieState()->generation;
            dispatch_async(dispatch_get_main_queue(),^{
                if (generation==NFBMovieState()->generation && NFBMovieState()->active && NFBMovieState()->ownsDesktop && NFBMovieState()->desktopSession==sid && !NFBMovieState()->portrait && !NFBOpeningSession &&
                    epoch==NFBSplitCoordinator.shared.operationEpoch) NFBConvertMovieFront(sid,nfbFront);
            });
        }
        NFBDebugLog(@"movie: desktop fallback active=%d", NFBDesktopSplitActive());
        if (NFBDebugLoggingEnabled()) for (UIView *view in windows) {
            NFBDebugLog(@"movie-touch: floating app=%@ view=%p window=%p class=%@ level=%.1f hidden=%d interaction=%d frame=%@",
                appOfWindow(view), view, view.window, NSStringFromClass(view.window.class),
                view.window.windowLevel, view.hidden, view.userInteractionEnabled, NSStringFromCGRect(view.frame));
        }
    }
}
