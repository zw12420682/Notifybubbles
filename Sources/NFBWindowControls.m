#import "NFBMovieInternal.h"
#include "NFBMiniPolicy.h"
#import "NFBWindowControls.h"
#import "NFBNativeMovieFit.h"
#import "NFBSplitCoordinator.h"
#import "NFBMovieGeometryPolicy.h"
#import "NFBDesktopHost.h"
#import "NFBKeyboard.h"
#import "NFBSystemDesktop.h"
#import "NFBTrollOpen.h"
#import "NFBWindowState.h"
#import "NFBInterfaces.h"
#import "NFBRightEdgeAction.h"
#import "NFBWindowKind.h"
#import "NFBSplitClosePolicy.h"
#import "NFBDebugLog.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#include <string.h>

static __weak UIView *lastWindow;
static NSString *lastApp;
static NSUInteger placementGeneration;
static NSHashTable<UIView *> *completedInitialPlacement;
// Rail-only reference. Never populated from the resized desktop proxy.
static CGRect portraitRailReference;
static CGSize portraitRailScreen;
static __weak UIView *portraitRailRoot;
static id currentWindow(void) {
    return NFBCurrentWindowState().floatingWindow;
}
static UIView *attachmentWindow(void);
CGRect NFBSplitFrameInView(UIView *root) {
    if (!NSThread.isMainThread || !root.window) return CGRectNull;
    @try {
        id object = attachmentWindow();
        UIView *view = [object isKindOfClass:UIView.class] ? object : nil;
        if (view.window && !view.hidden && !CGRectIsEmpty(view.bounds)) {
            CGRect frame = [view convertRect:view.bounds toView:root];
            // Match the original 0.48.127 input: the real portrait app window.
            if (NFBMovieValidLower(frame, root.bounds)) {
                portraitRailReference = frame;
                portraitRailScreen = root.bounds.size;
                portraitRailRoot = root;

            }
            return frame;
        }
        UIView *manualAnchor = NFBDesktopIndependentAnchor();
        if (manualAnchor.window) return [manualAnchor convertRect:manualAnchor.bounds toView:root];
        if (NFBDesktopSplitActive() && NFBMovieAnchor().window) {
            if (CGSizeEqualToSize(portraitRailScreen, root.bounds.size) &&
                NFBMovieValidLower(portraitRailReference, root.bounds)) return portraitRailReference;
            // No real portrait measured in this session: use the normal Open
            // 0.86 portrait footprint, NOT the movie proxy's reduced footprint.
            CGSize size = root.bounds.size;
            return NFBMovieStandardPane((CGRect){CGPointZero,size});
        }
        return CGRectNull;
    } @catch (__unused NSException *exception) { return CGRectNull; }
}
// The class the attachment lookup depends on is still missing (nil, not merely
// "no window"): a probe taken now answered "nothing" for the wrong reason.
BOOL NFBSplitFrameClassUnavailable(void) {
    return NFBTrollFloatingWindowClass() == Nil;
}
static UIView *floatingInTree(UIView *view, Class floatingClass) {
    if (view.hidden || view.alpha < 0.01) return nil;
    // A floating window is a candidate as a whole; its app content need not be scanned.
    if ([view isKindOfClass:floatingClass]) {
        if (!visibleView(view) || !appOfWindow(view).length ||
            boolStateOf(view, @"isClosingWithKeepAliveAnimation") == 1) return nil;
        NSInteger kind = NFBExpandedWindowKind(boolStateOf(view, @"miniWindowModeEnabled"),
            boolStateOf(view, @"isTransitioningFromMiniMode"),
            orientationOf(view, @"sceneOrientation"), orientationOf(view, @"containerOrientation"));
        return kind == 1 ? view : nil;
    }
    // zPosition overrides subview order; reversed stable order breaks ties.
    NSArray<UIView *> *frontFirst = [[view.subviews reverseObjectEnumerator].allObjects
        sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            if (a.layer.zPosition > b.layer.zPosition) return NSOrderedAscending;
            if (a.layer.zPosition < b.layer.zPosition) return NSOrderedDescending;
            return NSOrderedSame;
        }];
    for (UIView *child in frontFirst) {
        UIView *found = floatingInTree(child, floatingClass);
        if (found) return found;
    }
    return nil;
}
static UIView *frontmostPortraitWindow(void) {
    if (!NSThread.isMainThread) return nil;
    // Identity-based invalidation never hit (the snapshot is rebuilt every
    // runloop turn), so the recursive window-tree scan below ran on every poll.
    // Hold the answer briefly instead; explicit user actions still invalidate.
    static __weak UIView *portrait;
    static BOOL portraitRead;
    static CFTimeInterval readAt;
    CFTimeInterval now = CACurrentMediaTime();
    if (portraitRead && now - readAt > 0.2) { portraitRead = NO; portrait = nil; }
    if (portraitRead) return portrait;
    portraitRead = YES; readAt = now;
    @try {
        Class floatingClass = NFBTrollFloatingWindowClass();
        if (!floatingClass) return nil;
        NSMutableOrderedSet<UIWindow *> *windows = [NSMutableOrderedSet orderedSet];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState == UISceneActivationStateBackground ||
                scene.activationState == UISceneActivationStateUnattached) continue;
            [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
        // SpringBoard may also own windows outside a foreground UIWindowScene.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [windows addObjectsFromArray:UIApplication.sharedApplication.windows];
#pragma clang diagnostic pop
        NSArray<UIWindow *> *frontFirst = [[windows.array reverseObjectEnumerator].allObjects
            sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
                if (a.windowLevel > b.windowLevel) return NSOrderedAscending;
                if (a.windowLevel < b.windowLevel) return NSOrderedDescending;
                return NSOrderedSame;
            }];
        for (UIWindow *window in frontFirst) {
            UIView *candidate = floatingInTree(window, floatingClass);
            if (candidate) { portrait = candidate; return candidate; }
        }
    } @catch (NSException *exception) { NFBDebugLog(@"floating lookup: %@", exception); }
    return nil;
}
static UIView *attachmentWindow(void) {
    if (!NSThread.isMainThread) return nil;
    @try {
        id current = currentWindow();
        if (NFBTrollVisibleApp().length && [current isKindOfClass:UIView.class] && visibleView(current) &&
            boolStateOf(current, @"isClosingWithKeepAliveAnimation") != 1 &&
            NFBShouldClosePreviousSplit(boolStateOf(current, @"miniWindowModeEnabled"),
                boolStateOf(current, @"isTransitioningFromMiniMode"),
                orientationOf(current, @"sceneOrientation"), orientationOf(current, @"containerOrientation"))) return current;
        return frontmostPortraitWindow();
    } @catch (NSException *exception) { NFBDebugLog(@"attachment lookup: %@", exception); return nil; }
}
UIView *NFBDesktopActionWindow(void) {
    return attachmentWindow() ?: NFBDesktopIndependentAnchor() ?: ((NFBMovieActive() && NFBDesktopSplitActive()) ? NFBMovieAnchor() : nil);
}
CGRect NFBWindowFrameInView(UIView *window, UIView *root) {
    if (!NSThread.isMainThread || !root.window || !window) return CGRectNull;
    @try { return visibleView(window) ? [window convertRect:window.bounds toView:root] : CGRectNull; }
    @catch (__unused NSException *exception) { return CGRectNull; }
}
NSString *NFBSplitAttachmentApp(void) {
    @try { return appOfWindow(attachmentWindow()) ?: ((NFBDesktopIndependentAnchor() || (NFBMovieActive() && NFBDesktopSplitActive())) ? NFBSystemDesktopBundleID : nil); }
    @catch (__unused NSException *exception) { return nil; }
}
void NFBObserveSplitSwitch(NSString *app, BOOL enabled) {
    static __weak UIView *previousWindow;
    static NSString *previousApp;
    static __weak UIView *pendingWindow;
    static NSString *pendingApp;
    static NSTimeInterval portraitSince;
    if (!NSThread.isMainThread) return;
    // A minimized/dismissed current window ends this switch session.
    if (!app.length) {
        previousWindow = nil; previousApp = nil;
        pendingWindow = nil; pendingApp = nil; portraitSince = 0;
        return;
    }
    @try {
        id object = currentWindow();
        if (![object isKindOfClass:UIView.class]) return;
        BOOL changed = previousWindow != object || ![previousApp isEqual:app];
        if (changed) {
            // Keep only the immediately preceding window for this current app.
            pendingWindow = enabled && previousWindow != object && ![previousApp isEqual:app]
                ? previousWindow : nil;
            pendingApp = pendingWindow ? previousApp : nil;
            portraitSince = 0;
            previousWindow = object; previousApp = [app copy];
        }
        if (!enabled) { pendingWindow = nil; pendingApp = nil; portraitSince = 0; return; }
        UIView *previous = pendingWindow;
        if (!previous || previous == object) return;
        NSInteger scene = orientationOf(object, @"sceneOrientation");
        NSInteger container = orientationOf(object, @"containerOrientation");
        // Landscape or unknown current orientation defers closing the old window.
        // Require stable portrait so opening/rotation intermediate states cannot
        // briefly report portrait and prematurely close the previous app.
        if (!NFBShouldClosePreviousSplit(boolStateOf(object, @"miniWindowModeEnabled"),
                boolStateOf(object, @"isTransitioningFromMiniMode"), scene, container)) {
            portraitSince = 0;
            return;
        }
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (!portraitSince) { portraitSince = now; return; }
        if (now - portraitSince < 0.35) return;
        NSString *oldApp = pendingApp;
        pendingWindow = nil; pendingApp = nil; portraitSince = 0;
        // Preserve the existing protection for old landscape and corner windows.
        if (!NFBShouldClosePreviousSplit(boolStateOf(previous, @"miniWindowModeEnabled"),
                boolStateOf(previous, @"isTransitioningFromMiniMode"),
                orientationOf(previous, @"sceneOrientation"),
                orientationOf(previous, @"containerOrientation"))) return;
        SEL close = NSSelectorFromString(@"closeWindowWithoutTerminatingProcessWithoutAnimation");
        NSMethodSignature *sig = NFBSignature(previous, close);
        if (sig.numberOfArguments != 2 || strcmp(sig.methodReturnType, @encode(void))) return;
        // Always target the saved previous window; never close the current app.
        ((void (*)(id, SEL))objc_msgSend)(previous, close);
        NFBInvalidateWindowState();
        NFBDebugLog(@"split-switch: current %@ settled portrait; closed previous %@", app, oldApp);
    } @catch (NSException *exception) { NFBDebugLog(@"split-switch: %@", exception); }
}

static double visualScale(UIView *window) {
    SEL getter = NSSelectorFromString(@"visualScale");
    if (!window || ![window respondsToSelector:getter]) return NAN;
    NSMethodSignature *sig = NFBSignature(window, getter);
    if (!sig || sig.numberOfArguments != 2 || strcmp(sig.methodReturnType, @encode(double))) return NAN;
    @try { return ((double (*)(id, SEL))objc_msgSend)(window, getter); }
    @catch (__unused NSException *exception) { return NAN; }
}
static NSTimeInterval NFBPlacementWindow(void) {
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("SplitPlacementWindow"),
        CFSTR("local.notifybubbles")));
    double seconds = [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : 0.35;
    if (!isfinite(seconds)) seconds = 0.35;
    if (seconds < 0) seconds = 0;
    if (seconds > 1.0) seconds = 1.0;
    return seconds;
}
// One correction every step; at least one retry is scheduled inside any window.
static const NSTimeInterval NFBPlacementStep = 0.1;
void NFBResetSplitPlacement(void) {
    lastApp = nil; lastWindow = nil; placementGeneration++;
}
void NFBRearmMiniPlacement(UIView *target,NSString *app) {
    if (!NSThread.isMainThread || !target.window || !app.length || ![appOfWindow(target) isEqual:app] ||
        boolStateOf(target,@"miniWindowModeEnabled")!=0 || boolStateOf(target,@"isClosingWithKeepAliveAnimation")!=0) return;
    [completedInitialPlacement removeObject:target];NFBResetSplitPlacement();
    if (currentWindow()==target && !NFBKeyboardVisible()) NFBObserveSplitPlacement(app);
}
// Debug-only bounded observations; never write geometry or recognizer state.
void NFBAuditWindow(UIView *target, NSString *phase, BOOL detail) {
    if (!NFBDebugLoggingEnabled() || !target.window) return;
    @try {
        UIWindow *host=target.window;
        UIGestureRecognizer *pan=NFBCheckedObject(target,@"activePanGesture");
        NSInteger state=[pan isKindOfClass:UIGestureRecognizer.class] ? pan.state : -1;
        NFBDebugLog(@"placement-audit: phase=%@ app=%@ target=%p host=%p scene=%ld container=%ld mini=%ld transition=%ld pan=%ld scale=%.3f keyboard=%d",
            phase,appOfWindow(target),target,host,(long)orientationOf(target,@"sceneOrientation"),
            (long)orientationOf(target,@"containerOrientation"),(long)boolStateOf(target,@"miniWindowModeEnabled"),
            (long)boolStateOf(target,@"isTransitioningFromMiniMode"),(long)state,visualScale(target),NFBKeyboardVisible());
        if (!detail) return;
        NSUInteger depth=0;
        for (UIView *node=target; node && depth<12; node=node.superview,++depth) {
            NFBDebugLog(@"placement-chain: phase=%@ target=%p depth=%lu node=%p class=%@ parent=%p frame=%@ bounds=%@ center=%@ hostRect=%@ transform=%@ layerTransform=%@ hidden=%d alpha=%.2f animations=%@",
                phase,target,(unsigned long)depth,node,NSStringFromClass(node.class),node.superview,
                NSStringFromCGRect(node.frame),NSStringFromCGRect(node.bounds),NSStringFromCGPoint(node.center),
                NSStringFromCGRect([node convertRect:node.bounds toView:host]),NSStringFromCGAffineTransform(node.transform),
                [NSValue valueWithCATransform3D:node.layer.transform],node.hidden,node.alpha,node.layer.animationKeys);
            if (node==host) break;
        }
    } @catch (NSException *error) { NFBDebugLog(@"placement-audit: exception=%@",error.name); }
}
static void NFBTracePlacementResult(UIView *view, NSString *app, NSUInteger operation) {
    if (!NFBDebugLoggingEnabled()) return;
    CGRect original=[view convertRect:view.bounds toView:view.window];
    __weak UIWindow *initialHost=view.window;
    __weak UIView *initialParent=view.superview;
    __block BOOL reported=NO;
    NFBDebugLog(@"placement: baseline %@ frame=%@",app,NSStringFromCGRect(original));
    __weak UIView *weakView=view;
    for (NSNumber *seconds in @[@0.15,@0.4,@0.8,@1.5,@2.0]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIView *target=weakView;
            if (!target || operation!=NFBSplitCoordinator.shared.operationEpoch) return;
            if (!NFBDebugLoggingEnabled() || !target.window || ![appOfWindow(target) isEqual:app]) return;
            CGRect rect=[target convertRect:target.bounds toView:target.window];
            BOOL abnormal=target.window!=initialHost || target.superview!=initialParent || target.hidden || target.alpha<.01 ||
                !NFBPlacementNear(original.origin.x,rect.origin.x) || !NFBPlacementNear(original.origin.y,rect.origin.y) ||
                !NFBPlacementNear(original.size.width,rect.size.width) || !NFBPlacementNear(original.size.height,rect.size.height);
            if (abnormal && !reported) {
                reported=YES;NFBAuditWindow(target,[NSString stringWithFormat:@"initial+%@",seconds],YES);
            } else if (seconds.doubleValue>=2 && reported) NFBAuditWindow(target,@"settled",NO);
        });
    }
}
void NFBObserveSplitPlacement(NSString *app) {
    if (!NSThread.isMainThread) return;
    if (!app.length) { NFBResetSplitPlacement(); return; }
    @try {
        id object = currentWindow();
        if (![object isKindOfClass:UIView.class]) return;
        UIView *view = object;
        if (lastWindow == view && [lastApp isEqual:app]) return;
        lastWindow = view; lastApp = [app copy];
        if (!completedInitialPlacement) completedInitialPlacement=[NSHashTable weakObjectsHashTable];
        if ([completedInitialPlacement containsObject:view]) return;
        __block BOOL initialApplied=NO;
        NFBInstallNativeMovieFit();
        BOOL trackedAtStart=NFBPlacementTrackingReady();
        __block BOOL wroteInitial=NO;
        __block CGRect writtenFrame=CGRectZero;
        __weak UIView *initialParent=view.superview;
        __weak UIWindow *initialHost=view.window;
        NSUInteger generation = ++placementGeneration;
        NSUInteger operation=NFBSplitCoordinator.shared.operationEpoch;
        __weak UIView *weakWindow = view;
        // Apply the placement immediately: the window should already be in its
        // final position when it appears, not after a visible jump. TrollOpen may
        // still be laying out, so the same pass is repeated a few times shortly
        // after; the repeats are bounded and stop as soon as the target holds.
        // The user sets how long corrections may keep running. The first pass is
        // always immediate; later ones follow every NFBPlacementStep seconds up to
        // that window, so any duration between 0 and 1s is covered without steps.
        NSTimeInterval window = NFBPlacementWindow();
        for (NSTimeInterval delay = 0;; delay += NFBPlacementStep) {
        if (delay > window + 0.0001) break;
        BOOL finalCheck=delay+NFBPlacementStep>window+0.0001;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
                UIView *window = weakWindow;
            if (initialApplied || operation!=NFBSplitCoordinator.shared.operationEpoch) return;
            // Placement follows the actual current window, not the rail fallback.
            NSInteger scene = orientationOf(window, @"sceneOrientation");
            NSInteger container = orientationOf(window, @"containerOrientation");
            if ((scene!=1 && scene!=2) || (container!=1 && container!=2) ||
                boolStateOf(window,@"miniWindowModeEnabled")!=0 ||
                boolStateOf(window,@"isTransitioningFromMiniMode")!=0 ||
                boolStateOf(window,@"isClosingWithKeepAliveAnimation")!=0) return;
            // Open owns portrait geometry while typing. A queued launch retry
            // must not restore 0.86/bottom placement after keyboard adaptation.
            if (NFBKeyboardVisible()) {
                NFBDebugLog(@"placement: deferred %@ while keyboard visible", app);
                return;
            }
            if (!window || generation != placementGeneration || currentWindow() != window ||
                ![NFBTrollVisibleApp() isEqual:app] ||
                (!window.superview && ![window isKindOfClass:UIWindow.class])) return;
            @try {
                if (!window.window || !window.superview || [window isKindOfClass:UIWindow.class]) return;
                if (NFBHasManualWindowInput(window)) {
                    [completedInitialPlacement addObject:window]; initialApplied=YES; return;
                }
                if (wroteInitial) {
                    if (initialParent!=window.superview || initialHost!=window.window) return;
                    if (!trackedAtStart || !finalCheck || !window.window || window.hidden || window.alpha<.01) return;
                    CGRect currentFrame=window.frame;
                    CGRect hostFrame=[window.superview convertRect:window.window.bounds fromView:window.window];
                    // One last position-only correction for a native size change.
                    // Preserve the new scale, and never undo a position-only move.
                    if (!CGSizeEqualToSize(currentFrame.size,writtenFrame.size) &&
                        fabs(visualScale(window)-.86)<.005 && NFBMovieValidLower(currentFrame,hostFrame) &&
                        CGAffineTransformIsIdentity(window.transform)) {
                        CGPoint center=window.center;
                        center.x+=CGRectGetMinX(hostFrame)-CGRectGetMinX(currentFrame);
                        center.y+=CGRectGetMaxY(hostFrame)-CGRectGetMaxY(currentFrame);
                        if (!CGPointEqualToPoint(center,window.center)) window.center=center;
                    }
                    initialApplied=YES; return;
                }
                SEL scale = NSSelectorFromString(@"setVisualScale:");
                NSMethodSignature *sig = NFBSignature(window, scale);
                if (sig.numberOfArguments != 3 || strcmp(sig.methodReturnType, @encode(void)) ||
                    strcmp([sig getArgumentTypeAtIndex:2], @encode(double))) return;
                // 2.0.1 renamed/replaced this entry point, so downgrade to a plain
                // layout pass instead of dropping the whole placement.
                SEL sync = NSSelectorFromString(@"syncContainerFrameToVisualScalePreservingCenter:");
                NSMethodSignature *syncSig = NFBSignature(window, sync);
                BOOL canSync = syncSig && syncSig.numberOfArguments == 3 &&
                    strcmp(syncSig.methodReturnType, @encode(void)) == 0 &&
                    strcmp([syncSig getArgumentTypeAtIndex:2], @encode(BOOL)) == 0;
                // Idempotent: only ask for the scale when it differs, so a retry
                // does not restart TrollOpen's own resize animation.
                BOOL alreadyScaled = fabs(visualScale(window) - 0.86) < 0.005;
                if (!alreadyScaled) ((void (*)(id, SEL, double))objc_msgSend)(window, scale, 0.86);
                if (canSync) ((void (*)(id, SEL, BOOL))objc_msgSend)(window, sync, YES);
                [window setNeedsLayout]; [window layoutIfNeeded];
                UIView *parent = window.superview;
                CGRect area = parent ? [parent convertRect:parent.window.bounds fromView:parent.window]
                    : ((UIWindow *)window).screen.bounds;
                CGRect frame = window.frame;
                if (CGRectIsEmpty(frame) || CGRectIsEmpty(area) || !isfinite(CGRectGetMaxY(frame)) ||
                    !isfinite(frame.origin.x) || !isfinite(CGRectGetMaxY(area)) || !isfinite(area.origin.x)) return;
                // Adjust center using the rendered frame, preserving rotation/transform.
                CGPoint center = window.center;
                center.x += CGRectGetMinX(area) - CGRectGetMinX(frame);
                center.y += CGRectGetMaxY(area) - CGRectGetMaxY(frame);
                window.center = center;
                NFBTracePlacementResult(window,app,operation);
                writtenFrame=window.frame; wroteInitial=YES;
                if (finalCheck) initialApplied=YES;
                [completedInitialPlacement addObject:window];
                NFBDebugLog(@"placement: %@ requested scale=0.86 frame=%@", app, NSStringFromCGRect(window.frame));
            } @catch (NSException *exception) { NFBDebugLog(@"placement: %@", exception); }
        });
        }
    } @catch (NSException *exception) { NFBDebugLog(@"placement lookup: %@", exception); }
}

// Re-apply the split placement once the keyboard has gone: the dismissal can
// change the available area, and the window must end up at the same spot.
void NFBRecheckSplitPlacement(void) {
    if (!NSThread.isMainThread) return;
    NSString *app = NFBTrollVisibleApp();
    if (!app.length) return;
    lastApp = nil; lastWindow = nil;
    NFBObserveSplitPlacement(app);
}

// Supply the ended tap expected by the original handler without dispatching a
// second UIKit event, changing the real recognizer, or creating a screen touch.
@interface NFBRightEdgeTap : UITapGestureRecognizer
@property(nonatomic, weak) UIView *edgeRegion;
@end
@implementation NFBRightEdgeTap
- (UIGestureRecognizerState)state { return UIGestureRecognizerStateEnded; }
- (UIView *)view { return self.edgeRegion; }
- (CGPoint)locationInView:(UIView *)view {
    UIView *region = self.edgeRegion;
    return [region convertPoint:CGPointMake(CGRectGetMidX(region.bounds), CGRectGetMidY(region.bounds)) toView:view];
}
@end

// Unlike the existing button path, the home swipe never uses a global bridge
// or a direct-close fallback: capability must be proven BEFORE owning the pull.
UIView *NFBHomeSwipeCloseWindow(void) {
    if (!NSThread.isMainThread) return nil;
    @try {
        NFBOpenWindowObservation *observation = NFBCaptureOpenWindows();
        // Require agreement between Open's current instance and the layout.
        // attachmentWindow may fall back to a different visible portrait when
        // the current pane is opening or changing orientation. Never close it.
        UIView *window = currentWindow();
        if (!window || !observation.classAvailable || !observation.sceneAvailable || window!=observation.portrait ||
            ![observation.windows containsObject:window] || [observation.landscapeWindows containsObject:window] ||
            NFBMovieProtectsSwipeTarget(window) ||
            NFBExpandedWindowKind(boolStateOf(window,@"miniWindowModeEnabled"),
                boolStateOf(window,@"isTransitioningFromMiniMode"),
                orientationOf(window,@"sceneOrientation"),orientationOf(window,@"containerOrientation"))!=1) return nil;
        if (!window || !visibleView(window) ||
            boolStateOf(window, @"miniWindowModeEnabled") != 0 ||
            boolStateOf(window, @"isTransitioningFromMiniMode") != 0 ||
            boolStateOf(window, @"isClosingWithKeepAliveAnimation") != 0) return nil;
        NSMethodSignature *signature = NFBSignature(window, NSSelectorFromString(@"handleBottomSingleTap:"));
        if (signature.numberOfArguments != 3 || strcmp(signature.methodReturnType, @encode(void)) ||
            strcmp([signature getArgumentTypeAtIndex:2], @encode(id))) return nil;
        id region = NFBCheckedObject(window, @"rightTouchRegion");
        return [region isKindOfClass:UIView.class] && [region isDescendantOfView:window] ? window : nil;
    } @catch (__unused NSException *error) { return nil; }
}
BOOL NFBCloseHomeSwipeWindow(UIView *window) {
    if (!NSThread.isMainThread || !window) return NO;
    @try {
        NFBInvalidateWindowState();
        if (NFBHomeSwipeCloseWindow() != window) return NO;
        UIView *region = NFBCheckedObject(window, @"rightTouchRegion");
        if (![region isKindOfClass:UIView.class] || ![region isDescendantOfView:window]) return NO;
        NFBRightEdgeTap *tap = [NFBRightEdgeTap new]; tap.edgeRegion = region;
        [NFBSplitCoordinator.shared beginUserWindowOperation];
        NSUInteger sid=NFBMovieOwnsDesktopSession() && NFBMovieDesktopParked() ? NFBDesktopSessionIdentifier() : 0;
        NSUInteger op=NFBSplitCoordinator.shared.operationEpoch;
        BOOL closed = NFBDispatchRightEdgeTap(window, tap);
        if (closed && sid && sid==NFBDesktopSessionIdentifier() && op==NFBSplitCoordinator.shared.operationEpoch) {
            NFBMovieNoteSwipe(window,sid,op);
        }
        if (closed) NFBInvalidateWindowState();
        return closed;
    } @catch (__unused NSException *error) { return NO; }
}

BOOL NFBCloseCurrentSplit(void) {
    if (!NSThread.isMainThread) return NO;
    @try {
        UIView *window = NFBTrollVisibleApp().length ? currentWindow() : attachmentWindow();
        if (![window isKindOfClass:UIView.class] || !visibleView(window) ||
            boolStateOf(window, @"miniWindowModeEnabled") != 0 ||
            boolStateOf(window, @"isClosingWithKeepAliveAnimation") == 1) return NO;
        // 1.3.7: reproduce the native right-region single tap, which is the exact
        // path the user's finger would take.
        SEL tapAction = NSSelectorFromString(@"handleBottomSingleTap:");
        if ([window respondsToSelector:tapAction]) {
            SEL getter = NSSelectorFromString(@"rightTouchRegion");
            NSMethodSignature *sig = NFBSignature(window, getter);
            if (sig.numberOfArguments == 2 && sig.methodReturnType[0] == '@') {
                id region = ((id (*)(id, SEL))objc_msgSend)(window, getter);
                if ([region isKindOfClass:UIView.class] && [region isDescendantOfView:window]) {
                    NFBRightEdgeTap *tap = [NFBRightEdgeTap new]; tap.edgeRegion = region;
                    if (NFBDispatchRightEdgeTap(window, tap)) {
                        NFBInvalidateWindowState();
                        NFBDebugLog(@"orange-close: right-region tap app=%@", appOfWindow(window));
                        return YES;
                    }
                }
            }
            NFBErrorLog(@"orange-close: right-region tap failed");
        }
        // 2.0.1 removed handleBottomSingleTap:; close through the direct entry
        // point instead. It lives on the bridge metaclass, with an instance-method
        // fallback for builds that carry it on the window.
        SEL close = NSSelectorFromString(@"closeCurrentFloatingWindow");
        Class bridge = NSClassFromString(@"TOJBBarGestureBridge");
        id targets[] = {bridge, window};
        for (NSUInteger i = 0; i < 2; i++) {
            id target = targets[i];
            if (!target || ![target respondsToSelector:close]) continue;
            NSMethodSignature *sig = NFBSignature(target, close);
            if (!sig || sig.numberOfArguments != 2 || strcmp(sig.methodReturnType, @encode(void)) != 0) continue;
            ((void (*)(id, SEL))objc_msgSend)(target, close);
            NFBInvalidateWindowState();
            NFBDebugLog(@"orange-close: closeCurrentFloatingWindow on %@", i ? @"window" : @"bridge");
            return YES;
        }
        // Last resort: both editions keep this on the floating window; it closes
        // the pane without terminating the hosted app.
        SEL dismiss = NSSelectorFromString(@"closeWindowWithoutTerminatingProcessWithoutAnimation");
        if ([window respondsToSelector:dismiss]) {
            NSMethodSignature *sig = NFBSignature(window, dismiss);
            if (sig && sig.numberOfArguments == 2 && strcmp(sig.methodReturnType, @encode(void)) == 0) {
                ((void (*)(id, SEL))objc_msgSend)(window, dismiss);
                NFBInvalidateWindowState();
                NFBDebugLog(@"orange-close: closeWindowWithoutTerminatingProcessWithoutAnimation");
                return YES;
            }
        }
        NFBErrorLog(@"orange-close: no close entry point on this TrollOpen build");
        return NO;
    } @catch (NSException *exception) { NFBDebugLog(@"orange-close: %@", exception); return NO; }
}



static BOOL movieLandscape(UIView *view) {
    NSInteger a = orientationOf(view, @"sceneOrientation"), b = orientationOf(view, @"containerOrientation");
    return a == 3 || a == 4 || b == 3 || b == 4;
}
static void movieCollect(UIView *view, Class cls, NSMutableArray<UIView *> *out, NSMutableArray<UIView *> *minis) {
    if (view.hidden || view.alpha < 0.01) return;
    if ([view isKindOfClass:cls]) {
        if (visibleView(view) && appOfWindow(view).length &&
            boolStateOf(view, @"isClosingWithKeepAliveAnimation") != 1) {
            NSInteger mini=boolStateOf(view,@"miniWindowModeEnabled");
            if (mini==0) [out addObject:view];
            else if (mini==1 && boolStateOf(view,@"isTransitioningFromMiniMode")==0) [minis addObject:view];
        }
        return; // Never traverse app content.
    }
    for (UIView *child in view.subviews) movieCollect(child, cls, out, minis);
}
@implementation NFBOpenWindowObservation @end
// Only the passive mini tick may consume a fresh same-turn observation.
// Explicit gesture/close paths always capture independently.
static char NFBObservationKey;
static __weak NFBWindowState *NFBObservationState;
static CFTimeInterval NFBScanStamp;
static NSUInteger NFBScanCount,NFBReuseCount;
static double NFBScanTotal,NFBScanPeak;
NFBOpenWindowObservation *NFBPassiveMiniObservation(void) {
    NFBWindowState *state=NFBObservationState;
    NFBOpenWindowObservation *last=state ? objc_getAssociatedObject(state,&NFBObservationKey) : nil;
    if (last && state && state==NFBCurrentWindowState() && last.classAvailable && last.sceneAvailable &&
        NFBFreshScan(CACurrentMediaTime()-NFBScanStamp)) {
        if (NFBDebugLoggingEnabled()) ++NFBReuseCount;
        return last;
    }
    return NFBCaptureOpenWindows();
}
NFBOpenWindowObservation *NFBCaptureOpenWindows(void) {
    NSCAssert(NSThread.isMainThread,@"Open observations require main queue");
    BOOL profile=NFBDebugLoggingEnabled();
    CFTimeInterval began=CACurrentMediaTime();
    NFBOpenWindowObservation *observation=[NFBOpenWindowObservation new];
    NSMutableArray<UIView *> *windows=[NSMutableArray array];
    Class cls=NFBTrollFloatingWindowClass();
    NSMutableArray<UIView *> *minis=[NSMutableArray array];
    observation.classAvailable=cls!=Nil;
    if (cls) for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] ||
            scene.activationState==UISceneActivationStateBackground ||
            scene.activationState==UISceneActivationStateUnattached) continue;
        observation.sceneAvailable=YES;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) movieCollect(window,cls,windows,minis);
    }
    observation.windows=windows; observation.miniWindows=minis;
    NSMutableArray<UIView *> *landscapes=[NSMutableArray array];
    for (UIView *view in windows) if (movieLandscape(view)) [landscapes addObject:view];
    observation.landscapeWindows=landscapes;
    UIView *portrait=attachmentWindow();
    if ([windows containsObject:portrait] && !movieLandscape(portrait)) observation.portrait=portrait;
    NFBWindowState *state=NFBCurrentWindowState();
    NFBObservationState=state;NFBScanStamp=CACurrentMediaTime();
    if (state) objc_setAssociatedObject(state,&NFBObservationKey,observation,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (profile) {
        double ms=(NFBScanStamp-began)*1000;
        NFBScanTotal+=ms;NFBScanPeak=fmax(ms,NFBScanPeak);
        if (++NFBScanCount>=128) {
            NFBDebugLog(@"mini-scan: count=%lu reuse=%lu mean=%.3fms peak=%.3fms",(unsigned long)NFBScanCount,(unsigned long)NFBReuseCount,NFBScanTotal/NFBScanCount,NFBScanPeak);
            NFBScanCount=0;NFBReuseCount=0;NFBScanTotal=0;NFBScanPeak=0;
        }
    }
    return observation;
}
