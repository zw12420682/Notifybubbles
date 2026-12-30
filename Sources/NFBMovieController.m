#import "NFBMovieTrace.h"
#import "NFBMovieInternal.h"
#import "NFBDesktopHost.h"
#import "NFBDebugLog.h"
#import "NFBSplitCoordinator.h"
#import "NFBSplitObservation.h"
#import "NFBWindowState.h"
// Movie layout is opt-in. Keep the same entry points and update order as 111.
NFBMovieSession *NFBMovieState(void) {
    static NFBMovieSession state;
    return &state;
}
UIView *NFBMovieAnchor(void) { return NFBMovieState()->anchor; }
BOOL NFBMovieActive(void) { return NFBMovieState()->active; }
static BOOL movieWasEnabled;
BOOL NFBMovieOwnsDesktopSession(void) {
    return NSThread.isMainThread && NFBMovieState()->active && NFBMovieState()->ownsDesktop &&
        NFBMovieState()->desktopSession!=0 && NFBMovieState()->desktopSession==NFBDesktopSessionIdentifier();
}
static NFBSplitObservationTracker movieObservation;
static NSHashTable<UIView *> *movieLastLandscape;
static BOOL movieHadLandscape;
BOOL NFBMovieProtectsSwipeTarget(UIView *window) {
    // A briefly portrait-looking sample during a movie handoff does not
    // turn the last confirmed upper window into a bottom swipe target.
    return movieHadLandscape && [movieLastLandscape containsObject:window];
}
BOOL NFBCloseMovieUpperWindow(UIView *target) {
    if (!NSThread.isMainThread || !NFBMovieState()->active || !target.window) return NO;
    NFBOpenWindowObservation *observation=NFBCaptureOpenWindows();
    if (observation.landscapeWindows.count!=1 || observation.landscapeWindows.firstObject!=target ||
        target==observation.portrait) return NO;
    SEL close=NSSelectorFromString(@"closeWindowWithoutTerminatingProcessWithoutAnimation");
    NSMethodSignature *sig=NFBSignature(target,close);
    if (!sig || sig.numberOfArguments!=2 || strcmp(sig.methodReturnType,@encode(void))) return NO;
    @try {
        [NFBSplitCoordinator.shared beginUserWindowOperation];
        ((void (*)(id,SEL))objc_msgSend)(target,close);
        NFBInvalidateWindowState();
        NFBMovieState()->readAt=0;
        if (NFBDebugLoggingEnabled()) {
            NSUInteger epoch=NFBSplitCoordinator.shared.operationEpoch;
            __weak UIView *upper=target;
            __weak UIView *lower=observation.portrait;
            BOOL hadLower=lower!=nil;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (!NFBDebugLoggingEnabled() || NFBSplitCoordinator.shared.operationEpoch!=epoch) return;
                NFBOpenWindowObservation *after=NFBCaptureOpenWindows();
                if (!after.classAvailable || !after.sceneAvailable) return;
                UIView *previousUpper=upper, *previousLower=lower;
                NFBDebugLog(@"movie: upper-close result upperGone=%d hadLower=%d sameLowerVisible=%d",
                    !previousUpper || ![after.windows containsObject:previousUpper], hadLower,
                    previousLower && [after.windows containsObject:previousLower]);
            });
        }
        return YES;
    } @catch (NSException *error) {
        NFBDebugLog(@"movie: exact upper close failed %@",error);
        return NO;
    }
}
CGRect NFBMovieLowerFrameInView(UIView *root) {
    if (!NFBMovieState()->active || !root.window || CGRectIsEmpty(NFBMovieState()->lowerScreen)) return CGRectNull;
    if (NFBMovieState()->portrait.window) return [NFBMovieState()->portrait convertRect:NFBMovieState()->portrait.bounds toView:root];
    return [root convertRect:NFBMovieState()->lowerScreen fromView:NFBMovieState()->anchor.window];
}
BOOL NFBUpdateMovieMode(BOOL enabled) {
    if (!NSThread.isMainThread) return NO;
    return NFBApplyMovieObservation(enabled,enabled ? NFBCaptureOpenWindows() : nil);
}
BOOL NFBApplyMovieObservation(BOOL enabled, NFBOpenWindowObservation *observation) {
    if (!NSThread.isMainThread) return NO;
    CFTimeInterval now = CACurrentMediaTime();
    if (enabled && NFBDesktopSwitcherVisible()) return NFBMovieState()->active;
    BOOL explicitlyClosed=movieHadLandscape && observation.classAvailable && observation.sceneAvailable &&
        observation.landscapeWindows.count==0;
    if (explicitlyClosed) for (UIView *old in movieLastLandscape.allObjects) {
        if (old.window && boolStateOf(old,@"isClosingWithKeepAliveAnimation")!=1) {
            explicitlyClosed=NO; break; // hiding/rotation/mini must use normal confirmation
        }
    }
    if (!explicitlyClosed && enabled == movieWasEnabled && now - NFBMovieState()->readAt < 0.2) return NFBMovieState()->active;
    NFBMovieState()->readAt = now; movieWasEnabled = enabled;
    NFBMoviePrepareLayout();
    NFBMoviePrepareBackdrop();
    NSArray<UIView *> *windows=enabled ? (observation.windows ?: @[]) : @[];
    BOOL sceneAvailable=observation.sceneAvailable;
    BOOL classAvailable=observation.classAvailable;
    BOOL landscape = enabled && observation.landscapeWindows.count>0;
    if (landscape || observation.portrait) NFBUpdateDesktopReturnTransition(NO);
    // While Open rebuilds scenes, no class/window is UNKNOWN rather than closed.
    // Keep existing leases for at most two 0.2s samples; lock/disable releases
    // immediately. Do not run fit or open desktop using an unknown snapshot.
    NFBSplitObservation presence=landscape ? NFBSplitObservationPresent :
        ((!classAvailable || !sceneAvailable) ? NFBSplitObservationUnknown : NFBSplitObservationAbsent);
    BOOL retained=NFBSplitRetainMovieWithClosure(&movieObservation,NFBMovieState()->active,enabled,presence,explicitlyClosed);
    if (landscape) {
        movieLastLandscape=[NSHashTable weakObjectsHashTable];
        for (UIView *view in observation.landscapeWindows) [movieLastLandscape addObject:view];
        movieHadLandscape=YES;
    } else if (!retained) {
        movieHadLandscape=NO; [movieLastLandscape removeAllObjects];
    }
    if (explicitlyClosed) NFBDebugLog(@"split-core: confirmed movie close; skip missing-window grace");
    if (enabled && !landscape && retained) {
        NFBDebugLog(@"split-core: movie snapshot temporarily %s; preserving current leases",presence==NFBSplitObservationUnknown?"unknown":"absent");
        return NFBMovieState()->active;
    }
    BOOL nfbEnteringMovie=!NFBMovieState()->active && enabled && landscape && !observation.portrait;
    BOOL activeNow=enabled && landscape;
    if (NFBMovieState()->active!=activeNow) ++NFBMovieState()->generation;
    NFBMovieState()->active = activeNow;
    if (NFBMovieAdvanceDesktop(enabled,explicitlyClosed,observation,now)) return NFBMovieState()->active;
    NSHashTable *active = [NSHashTable weakObjectsHashTable];
    NSHashTable *parents = [NSHashTable weakObjectsHashTable];
    NFBMovieLayoutWindows(observation,windows,active,parents);
    NFBMovieTraceInteraction(observation);
    NFBMovieEnsureDesktop(observation,windows,nfbEnteringMovie,classAvailable,sceneAvailable);
    NSMutableArray<UIWindow *> *touchHosts = [NSMutableArray array];
    if (NFBMovieState()->active && !NFBMovieDesktopParked() && ((NFBMovieState()->ownsDesktop && NFBMovieState()->desktopSession==NFBDesktopSessionIdentifier()) || NFBDesktopIndependentAnchor()) && NFBDesktopSplitActive()) {
        for (UIView *view in observation.landscapeWindows) if (view.window &&
            ![touchHosts containsObject:view.window]) [touchHosts addObject:view.window];
    }
    NFBMovieMaskBlack(touchHosts);
    NFBUpdateMovieDesktopTouchHosts(touchHosts);
    // Publish roots from exactly the observation that produced the geometry and
    // host lease. No hit-time full-window rescan may introduce unrelated views.
    NSArray<UIView *> *minis=NFBMovieState()->active ? observation.miniWindows : nil;
    NSMutableArray<UIView *> *uppers=[NSMutableArray array];
    for (UIView *upper in observation.landscapeWindows) if ([active containsObject:upper]) [uppers addObject:upper];
    NFBReconcileMiniOrder(minis,uppers);
    NSMutableArray<UIView *> *touchRoots=[uppers mutableCopy];
    for (UIView *mini in minis) if ([touchHosts containsObject:mini.window]) [touchRoots addObject:mini];
    NFBPublishMovieTouchWindows(touchRoots, NFBDesktopSessionIdentifier());
    NFBTraceMovieState(uppers);
    NFBMovieReleaseUnused(active);
    NFBMoviePruneBlack(parents);
    return NFBMovieState()->active && active.count > 0;
}

void NFBRecheckMovieLayout(void) {
    if (!NSThread.isMainThread) return;
    NFBMovieState()->readAt = 0;
    BOOL active = NFBUpdateMovieMode(YES);
    NFBDebugLog(@"movie-keyboard: recheck active=%d lower=%@", active, NSStringFromCGRect(NFBMovieState()->lowerScreen));
    if (!NFBDebugLoggingEnabled() || !active) return;
    NFBMovieLogLayout();
}
BOOL NFBRecheckMovieDesktopAfterCleanup(NSArray<NSString *> *clearedApps) {
    if (!NSThread.isMainThread) return YES;
    if (NFBDesktopSplitActive()) return YES; // Never toggle an existing desktop.
    NFBOpenWindowObservation *observation=NFBCaptureOpenWindows();
    if (!observation.classAvailable || !observation.sceneAvailable) return NO;
    NSArray<UIView *> *visible=observation.windows;
    BOOL landscape=NO, closingPortrait=NO;
    for (UIView *view in visible) {
        if ([observation.landscapeWindows containsObject:view]) landscape=YES;
        else if ([clearedApps containsObject:appOfWindow(view)]) closingPortrait=YES;
        else {
            NFBDebugLog(@"movie-cleanup: cancelled for lower app %@",appOfWindow(view));
            return YES; // New/protected lower app wins. Never close it.
        }
    }
    if (!landscape) return YES;
    if (closingPortrait) return NO;
    // A failed earlier one-shot attempt must not permanently suppress this
    // explicit post-cleanup fallback. Only the bounded caller re-arms it.
    NFBMovieState()->attempted=NO; NFBMovieState()->readAt=0;
    NFBApplyMovieObservation(YES,observation);
    BOOL done=NFBDesktopSplitActive();
    NFBDebugLog(@"movie-cleanup: desktop fallback active=%d",done);
    return done;
}
