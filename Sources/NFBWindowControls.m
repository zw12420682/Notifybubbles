#include "NFBMiniPolicy.h"
#import "NFBStatusBand.h"
#import "NFBLayoutLogGate.h"
#import "NFBWindowControls.h"
#import "NFBMovieHandoff.h"
#import "NFBNativeMovieFit.h"
#import "NFBSplitCoordinator.h"
#import "NFBSplitLayout.h"
#import "NFBMovieGeometryPolicy.h"
static BOOL NFBMovieValidLower(CGRect frame, CGRect area) {
    return NFBMovieLowerGeometryValid(frame.origin.x,frame.origin.y,frame.size.width,frame.size.height,
        area.origin.x,area.origin.y,area.size.width,area.size.height);
}
#import "NFBSplitObservation.h"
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
static UIView *movieDesktopAnchor;
static BOOL movieIsActive;
// Rail-only reference. Never populated from the resized desktop proxy.
static CGRect portraitRailReference;
static CGSize portraitRailScreen;
static __weak UIView *portraitRailRoot;
static id currentWindow(void) {
    return NFBCurrentWindowState().floatingWindow;
}
static UIView *attachmentWindow(void);
static CGRect NFBMovieStandardPane(CGRect area) {
    CGFloat height=NFBMoviePaneHeight(area.size.width,area.size.height);
    return CGRectMake(CGRectGetMinX(area),CGRectGetMaxY(area)-height,
        area.size.width*NFBMoviePortraitScale,height);
}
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
        if (NFBDesktopSplitActive() && movieDesktopAnchor.window) {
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
static NSInteger orientationOf(id window, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    NSMethodSignature *sig = NFBSignature(window, selector);
    if (sig.numberOfArguments != 2 || strcmp(sig.methodReturnType, @encode(NSInteger))) return 0;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(window, selector);
}
static NSInteger boolStateOf(id window, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    NSMethodSignature *sig = NFBSignature(window, selector);
    if (sig.numberOfArguments != 2 ||
        (sig.methodReturnType[0] != 'B' && sig.methodReturnType[0] != 'c')) return -1;
    return ((BOOL (*)(id, SEL))objc_msgSend)(window, selector) ? 1 : 0;
}
// Search the actual visible view hierarchy, front to back. No window activation
// or lifecycle action is performed while choosing an attachment target.
static NSString *appOfWindow(UIView *view) {
    SEL selector = NSSelectorFromString(@"bundleID");
    NSMethodSignature *sig = NFBSignature(view, selector);
    if (sig.numberOfArguments != 2 || sig.methodReturnType[0] != '@') return nil;
    id app = ((id (*)(id, SEL))objc_msgSend)(view, selector);
    return [app isKindOfClass:NSString.class] ? app : nil;
}
static BOOL visibleView(UIView *view) {
    if (!view.window || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview)
        if (ancestor.hidden || ancestor.alpha < 0.01) return NO;
    CGRect rect = [view convertRect:view.bounds toView:view.window];
    return CGRectIntersectsRect(rect, view.window.bounds);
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
    return attachmentWindow() ?: NFBDesktopIndependentAnchor() ?: ((movieIsActive && NFBDesktopSplitActive()) ? movieDesktopAnchor : nil);
}
CGRect NFBWindowFrameInView(UIView *window, UIView *root) {
    if (!NSThread.isMainThread || !root.window || !window) return CGRectNull;
    @try { return visibleView(window) ? [window convertRect:window.bounds toView:root] : CGRectNull; }
    @catch (__unused NSException *exception) { return CGRectNull; }
}
NSString *NFBSplitAttachmentApp(void) {
    @try { return appOfWindow(attachmentWindow()) ?: ((NFBDesktopIndependentAnchor() || (movieIsActive && NFBDesktopSplitActive())) ? NFBSystemDesktopBundleID : nil); }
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
static void NFBAuditWindow(UIView *target, NSString *phase, BOOL detail) {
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
static BOOL NFBMovieProtectsSwipeTarget(UIView *window);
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
static NSUInteger NFBSwipeSession,NFBSwipeEpoch;
static CFTimeInterval NFBSwipeUntil;
static __weak UIView *NFBSwipePane;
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
            NFBSwipeSession=sid;NFBSwipeEpoch=op;NFBSwipePane=window;NFBSwipeUntil=CACurrentMediaTime()+.9;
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



// Movie layout is opt-in and never changes app lifecycle or orientation.
// Open already rotates its scene; only the rendered window is repositioned.
@interface NFBMovieRecord : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic) CGPoint center;
@property(nonatomic) BOOL moved;
@property(nonatomic) CGAffineTransform transform;
@property(nonatomic) CGAffineTransform appliedTransform;
@property(nonatomic) CGPoint appliedCenter;
@property(nonatomic) NSInteger sceneOrientation;
@property(nonatomic) NSInteger containerOrientation;
@property(nonatomic, weak) UIView *parent;

// Lower geometry belongs to this upper record's parent coordinate space.
@property(nonatomic,weak) UIView *fitLowerWindow, *fitLowerParent;
@property(nonatomic,weak) UIWindow *fitLowerHost;
@property(nonatomic) CGRect fitLowerFrame, fitArea;
@property(nonatomic) BOOL fitLowerKnown;
@end
@implementation NFBMovieRecord
@end
static NSMapTable<UIView *, NFBMovieRecord *> *movieRecords;
@interface NFBMovieCutoutLayer : CAShapeLayer
@property(nonatomic) CGRect cachedHole, cachedStatusBand;
@property(nonatomic) CGRect cachedBounds;
@property(nonatomic) CGFloat cachedRadius;
@end
@implementation NFBMovieCutoutLayer
@end
static NSMapTable<UIView *, UIView *> *movieBackdrops;
static CFTimeInterval movieReadAt;
static BOOL movieWasEnabled;
static __weak UIView *moviePortrait;
static BOOL movieOwnsDesktop;
static NSUInteger movieDesktopSession;
static BOOL movieDesktopAttempted;
static BOOL movieDesktopRecoveryUsed;
BOOL NFBMovieOwnsDesktopSession(void) {
    return NSThread.isMainThread && movieIsActive && movieOwnsDesktop &&
        movieDesktopSession!=0 && movieDesktopSession==NFBDesktopSessionIdentifier();
}
static NFBSplitObservationTracker movieObservation;
static NSHashTable<UIView *> *movieLastLandscape;
static BOOL movieHadLandscape;
static BOOL NFBMovieProtectsSwipeTarget(UIView *window) {
    // A briefly portrait-looking sample during a movie handoff does not
    // turn the last confirmed upper window into a bottom swipe target.
    return movieHadLandscape && [movieLastLandscape containsObject:window];
}
static CGRect movieLowerScreen;

BOOL NFBCloseMovieUpperWindow(UIView *target) {
    if (!NSThread.isMainThread || !movieIsActive || !target.window) return NO;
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
        movieReadAt=0;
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
BOOL NFBReplaceObservedSplitWithDesktop(UIView *window) {
    if (!movieIsActive) return NFBReplaceSplitWithDesktop(window);
    NFBOpenWindowObservation *observation=NFBCaptureOpenWindows();
    if (!window || window!=observation.portrait || !observation.landscapeWindows.count) return NO;
    NSUInteger retained=NFBMovieOwnsDesktopSession() ? movieDesktopSession : 0;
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
    movieDesktopSession=NFBDesktopSessionIdentifier();
    movieOwnsDesktop=movieDesktopSession!=0;
    movieDesktopAttempted=movieOwnsDesktop;
    if (movieOwnsDesktop && !retained) NFBSetMovieDesktopParked(movieDesktopSession, NO);
    movieReadAt=0;
    NFBDebugLog(@"movie-desktop: house session=%lu reused=%d",(unsigned long)movieDesktopSession,retained!=0);
    return YES;
}
static BOOL movieLandscape(UIView *view) {
    NSInteger a = orientationOf(view, @"sceneOrientation"), b = orientationOf(view, @"containerOrientation");
    return a == 3 || a == 4 || b == 3 || b == 4;
}
CGRect NFBMovieLowerFrameInView(UIView *root) {
    if (!movieIsActive || !root.window || CGRectIsEmpty(movieLowerScreen)) return CGRectNull;
    if (moviePortrait.window) return [moviePortrait convertRect:moviePortrait.bounds toView:root];
    return [root convertRect:movieLowerScreen fromView:movieDesktopAnchor.window];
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
static void movieRestore(UIView *view) {
    NFBMovieRecord *record = [movieRecords objectForKey:view];
    if (!record) return;
    if (NFBNativeMovieFitCaptured(view)) {
        NFBEndNativeMovieFit(view);
        [movieRecords removeObjectForKey:view];return;
    }
    // Portrait-only records were never moved: do not overwrite Open's latest
    // portrait geometry with a stale value on movie exit.
    // Restore only a geometry we still own. A rotation/reparent or Open's
    // own layout supersedes our saved state; never overwrite that newer state.
    BOOL sameOwner = view.superview == record.parent &&
        orientationOf(view, @"sceneOrientation") == record.sceneOrientation &&
        orientationOf(view, @"containerOrientation") == record.containerOrientation &&
        CGAffineTransformEqualToTransform(view.transform, record.appliedTransform) &&
        CGPointEqualToPoint(view.center, record.appliedCenter);
    if (record.moved && sameOwner) {
        view.transform = record.transform;
        if (view.superview) view.center = record.center;
    }
    [movieRecords removeObjectForKey:view];
}
// Keep native sibling order for both UIKit and the leased host hit-test.
@interface NFBMovieMiniOrder : NSObject
@property(nonatomic,weak) UIView *parent,*next,*upper;
@end
@implementation NFBMovieMiniOrder @end
static NSMapTable<UIView *,NFBMovieMiniOrder *> *miniOrder;
static void NFBReconcileMiniOrder(NSArray<UIView *> *minis, NSArray<UIView *> *uppers) {
    if (!miniOrder) miniOrder=[NSMapTable weakToStrongObjectsMapTable];
    for (UIView *mini in miniOrder.keyEnumerator.allObjects) {
        NFBMovieMiniOrder *r=[miniOrder objectForKey:mini];
        if ([minis containsObject:mini] && [uppers containsObject:r.upper] && mini.superview==r.parent) continue;
        NSArray *siblings=r.parent.subviews;
        NSUInteger index=[siblings indexOfObjectIdenticalTo:r.upper];
        if (mini.superview==r.parent && r.next.superview==r.parent && r.next && index!=NSNotFound &&
            index+1<siblings.count && siblings[index+1]==mini && boolStateOf(mini,@"miniWindowModeEnabled")==1)
            [r.parent insertSubview:mini belowSubview:r.next];
        [miniOrder removeObjectForKey:mini];
    }
    for (UIView *mini in minis) {
        if ([miniOrder objectForKey:mini] || !mini.superview || mini.layer.animationKeys.count) continue;
        UIView *p=mini.superview; NSArray *siblings=p.subviews;
        NSUInteger index=[siblings indexOfObjectIdenticalTo:mini];
        UIView *upper=nil; NSUInteger front=index;
        for (UIView *candidate in uppers) {
            if (candidate.superview!=p || candidate.layer.zPosition!=mini.layer.zPosition || !CGRectIntersectsRect(candidate.frame,mini.frame)) continue;
            NSUInteger i=[siblings indexOfObjectIdenticalTo:candidate];
            if (i!=NSNotFound && i>front) { upper=candidate; front=i; }
        }
        if (!upper || index==NSNotFound || index+1>=siblings.count) continue;
        NFBMovieMiniOrder *r=[NFBMovieMiniOrder new];r.parent=p;r.next=siblings[index+1];r.upper=upper;
        [p insertSubview:mini aboveSubview:upper];
        [miniOrder setObject:r forKey:mini];
    }
}
BOOL NFBUpdateMovieMode(BOOL enabled) {
    if (!NSThread.isMainThread) return NO;
    return NFBApplyMovieObservation(enabled,enabled ? NFBCaptureOpenWindows() : nil);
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
        NSUInteger token=++NFBOpeningToken;
        NFBDebugLog(@"movie-handoff: candidate session=%lu app=%@",(unsigned long)identifier,bundle);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,170*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if (token!=NFBOpeningToken || identifier!=NFBDesktopSessionIdentifier() ||
                op!=NFBSplitCoordinator.shared.operationEpoch || NFBDesktopSwitcherVisible() || NFBMovieDesktopParked()) return;
            @try { NFBInvalidateWindowState();movieReadAt=0;[NFBSplitCoordinator.shared reconcile]; }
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
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)ms*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (token!=NFBLossToken || sid!=NFBLossSession || sid!=NFBDesktopSessionIdentifier() ||
            !NFBMovieOwnsDesktopSession() || !NFBMovieDesktopParked() || NFBDesktopSwitcherVisible()) return;
        @try { NFBInvalidateWindowState();movieReadAt=0;[NFBSplitCoordinator.shared reconcile]; }
        @catch (NSException *error) { NFBErrorLog(@"movie-loss: %@",error.name); }
    });
}
BOOL NFBApplyMovieObservation(BOOL enabled, NFBOpenWindowObservation *observation) {
    if (!NSThread.isMainThread) return NO;
    CFTimeInterval now = CACurrentMediaTime();
    if (enabled && NFBDesktopSwitcherVisible()) return movieIsActive;
    BOOL explicitlyClosed=movieHadLandscape && observation.classAvailable && observation.sceneAvailable &&
        observation.landscapeWindows.count==0;
    if (explicitlyClosed) for (UIView *old in movieLastLandscape.allObjects) {
        if (old.window && boolStateOf(old,@"isClosingWithKeepAliveAnimation")!=1) {
            explicitlyClosed=NO; break; // hiding/rotation/mini must use normal confirmation
        }
    }
    if (!explicitlyClosed && enabled == movieWasEnabled && now - movieReadAt < 0.2) return movieIsActive;
    movieReadAt = now; movieWasEnabled = enabled;
    if (!movieRecords) movieRecords = [NSMapTable weakToStrongObjectsMapTable];
    if (!movieBackdrops) movieBackdrops = [NSMapTable weakToStrongObjectsMapTable];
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
    BOOL retained=NFBSplitRetainMovieWithClosure(&movieObservation,movieIsActive,enabled,presence,explicitlyClosed);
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
        return movieIsActive;
    }
    BOOL nfbEnteringMovie=!movieIsActive && enabled && landscape && !observation.portrait;
    movieIsActive = enabled && landscape;
    BOOL parkedOwner=movieIsActive && movieOwnsDesktop && movieDesktopSession &&
        movieDesktopSession==NFBDesktopSessionIdentifier() && NFBMovieDesktopParked();
    if (!parkedOwner || (observation.portrait && observation.portrait!=NFBSwipePane) || now>NFBSwipeUntil ||
        NFBSwipeEpoch!=NFBSplitCoordinator.shared.operationEpoch) NFBSwipeSession=0;
    if (parkedOwner && !observation.portrait) {
        BOOL swipe=NFBSwipeSession==movieDesktopSession;
        BOOL keyboard=NFBKeyboardVisible();
        if (!swipe && NFBLossSession!=movieDesktopSession) {
            NFBLossSession=movieDesktopSession;NFBLossStart=now;++NFBLossToken;
            NFBDebugLog(@"movie-loss: hold session=%lu keyboard=%d",(unsigned long)movieDesktopSession,keyboard);
            NFBRevisitLoss(movieDesktopSession,NFBLossToken,250);
            NFBRevisitLoss(movieDesktopSession,NFBLossToken,870);
        }
        if (NFBHoldMissingLower(now-NFBLossStart,keyboard,swipe)) return movieIsActive;
        NFBDebugLog(@"movie-loss: resume session=%lu swipe=%d keyboard=%d elapsed=%.3f",(unsigned long)movieDesktopSession,swipe,keyboard,swipe?0.:now-NFBLossStart);
        NFBSwipeSession=0;
    } else if (parkedOwner && NFBLossSession==movieDesktopSession) {
        NFBDebugLog(@"movie-loss: recovered session=%lu elapsed=%.3f",(unsigned long)movieDesktopSession,now-NFBLossStart);
    }
    NFBClearLoss();
    moviePortrait = nil;
    // Reuse the same frontmost portrait selection as the rail. Never choose
    // an arbitrary first window from UIWindowScene enumeration order.
    moviePortrait=observation.portrait;
    if (movieIsActive && movieOwnsDesktop && movieDesktopSession==NFBDesktopSessionIdentifier()) {
        if (moviePortrait && !NFBMovieDesktopParked()) {
            if (!NFBConfirmOpening(moviePortrait,movieDesktopSession,now)) moviePortrait=nil;
        } else if (NFBOpeningSession) {
            BOOL lost=!moviePortrait && NFBOpeningSession==movieDesktopSession &&
                NFBOpeningOperation==NFBSplitCoordinator.shared.operationEpoch;
            if (lost) NFBDebugLog(@"movie-handoff: skipped transient app=%@",NFBOpeningApp);
            NFBClearOpening(lost);
        }
        NFBSetMovieDesktopParked(movieDesktopSession, moviePortrait != nil);
    } else if (NFBOpeningSession) NFBClearOpening(NO);
    if (!movieIsActive) {
        if (movieOwnsDesktop && movieDesktopSession==NFBDesktopSessionIdentifier()) {
            if (enabled && explicitlyClosed) NFBCloseMovieDesktopWithTransition(movieDesktopSession);
            else NFBCloseDesktopSplit();
        }
        movieOwnsDesktop = NO; movieDesktopAttempted = NO; movieDesktopRecoveryUsed = NO;
        [movieDesktopAnchor removeFromSuperview]; movieDesktopAnchor = nil;
        movieLowerScreen = CGRectZero;
    }
    NSHashTable *active = [NSHashTable weakObjectsHashTable];
    NSHashTable *parents = [NSHashTable weakObjectsHashTable];
    if (movieIsActive) for (UIView *view in windows) {
        UIView *parent = view.superview;
        if (!parent || !parent.window) continue;
        CGRect area = [parent convertRect:parent.window.bounds fromView:parent.window];
        // This mode is for a portrait phone containing a landscape scene.
        if (area.size.width >= area.size.height) continue;
        [active addObject:view]; [parents addObject:parent];
        NFBMovieRecord *record = [movieRecords objectForKey:view];
        if (record && (record.parent != parent ||
            record.sceneOrientation != orientationOf(view, @"sceneOrientation") ||
            record.containerOrientation != orientationOf(view, @"containerOrientation"))) {
            // The new orientation/host is already Open-owned. Do not replay old
            // landscape geometry into it. Capture a fresh baseline below.
            NFBEndNativeMovieFit(view);
            [movieRecords removeObjectForKey:view]; record = nil;
        }
        if (!record) {
            record = [NFBMovieRecord new]; record.view = view;
            record.parent = parent;
            record.sceneOrientation = orientationOf(view, @"sceneOrientation");
            record.containerOrientation = orientationOf(view, @"containerOrientation");
            record.center = view.center;
            record.transform = view.transform;
            [movieRecords setObject:record forKey:view];
        }
        // Leave all window and content corner styles owned by Open.
        if ([observation.landscapeWindows containsObject:view]) {
            // Match the standard Open 0.86 portrait's bottom alignment, not a
            // transient portrait sample or an unrelated cached rail footprint.
            // Keep Open in charge of the actual app window (including keyboard).
            CGRect lower=NFBMovieStandardPane(area);
            UIView *manualDesktop = NFBDesktopIndependentAnchor();
            if (manualDesktop.window) {
                CGRect reference=[manualDesktop convertRect:manualDesktop.bounds toView:parent];
                if (NFBMovieValidLower(reference,area)) lower=reference;
            }
            BOOL needsMovieAnchor=!manualDesktop.window;
            if (!NFBMovieValidLower(lower, area)) {
                NFBDebugLog(@"movie: defer invalid lower=%@ area=%@", NSStringFromCGRect(lower), NSStringFromCGRect(area));
                continue;
            }
            if (needsMovieAnchor) {
                if (!movieDesktopAnchor) {
                    movieDesktopAnchor = [UIView new];
                    movieDesktopAnchor.userInteractionEnabled = NO;
                }
                // Reparent before assigning parent-local coordinates.
                if (movieDesktopAnchor.superview != parent) [parent addSubview:movieDesktopAnchor];
                movieDesktopAnchor.frame = lower;
            }
            CGFloat standardTop=CGRectGetMinY(lower);
            // Keep the desktop anchor stable. Video fitting alone follows the
            // valid live lower app after manual resize/move or keyboard changes.
            if (moviePortrait.window) {
                CGRect keyboardLower=[moviePortrait convertRect:moviePortrait.bounds toView:parent];
                BOOL sameLower=record.fitLowerKnown && record.fitLowerWindow==moviePortrait &&
                    record.fitLowerParent==moviePortrait.superview && record.fitLowerHost==moviePortrait.window &&
                    CGRectEqualToRect(record.fitArea,area);
                if (NFBMovieValidLower(keyboardLower,area) &&
                    boolStateOf(moviePortrait,@"isTransitioningFromMiniMode")==0 &&
                    boolStateOf(moviePortrait,@"isClosingWithKeepAliveAnimation")==0) {
                    lower=keyboardLower;
                    record.fitLowerWindow=moviePortrait;
                    record.fitLowerParent=moviePortrait.superview;
                    record.fitLowerHost=moviePortrait.window;
                    record.fitLowerFrame=lower;record.fitArea=area;record.fitLowerKnown=YES;
                } else if (sameLower) {
                    // Native keyboard geometry can temporarily extend beyond
                    // screen. Never substitute the unrelated standard desktop.
                    lower=record.fitLowerFrame;
                    static CGRect sampleA0,sampleB0; static double sampleTime0;
                    if (NFBDebugLoggingEnabled() && NFBLayoutLogDue(keyboardLower,lower,&sampleA0,&sampleB0,&sampleTime0))
                        NFBDebugLog(@"movie-fit: retained lower app=%@ rejected=%@ accepted=%@",
                        appOfWindow(moviePortrait),NSStringFromCGRect(keyboardLower),NSStringFromCGRect(lower));
                } else {
                    record.fitLowerKnown=NO;
                    static CGRect sampleA1,sampleB1; static double sampleTime1;
                    if (NFBDebugLoggingEnabled() && NFBLayoutLogDue(keyboardLower,area,&sampleA1,&sampleB1,&sampleTime1))
                        NFBDebugLog(@"movie-fit: defer new lower app=%@ frame=%@",appOfWindow(moviePortrait),NSStringFromCGRect(keyboardLower));
                    continue; // No prior geometry for this identity: do not guess.
                }
            }
            if (!moviePortrait.window) record.fitLowerKnown=NO;
            if (moviePortrait && needsMovieAnchor && movieOwnsDesktop) {
                lower.origin.y=NFBStableMovieTop(lower.origin.y,standardTop,NFBKeyboardVisible());
            }
            movieLowerScreen = [parent convertRect:lower toView:parent.window];
            // Open may rewrite bounds while preserving our transform. Never
            // multiply another fit onto that scale: derive an absolute fit from
            // a rotation-only transform and the CURRENT bounds every pass.
            CGAffineTransform basis = view.transform;
            CGFloat sx = hypot(basis.a, basis.b), sy = hypot(basis.c, basis.d);
            if (sx > 0.0001 && sy > 0.0001) {
                basis.a /= sx; basis.b /= sx; basis.c /= sy; basis.d /= sy;
            } else basis = CGAffineTransformIdentity;
            basis.tx = 0; basis.ty = 0;
            CGFloat w = fabs(basis.a)*view.bounds.size.width + fabs(basis.c)*view.bounds.size.height;
            CGFloat h = fabs(basis.b)*view.bounds.size.width + fabs(basis.d)*view.bounds.size.height;
            // Bottom-align above the unchanged lower pane with a fixed 4pt gap.
            const CGFloat movieGap = 4.0;
            if (CGRectGetMinY(lower)-CGRectGetMinY(area)-movieGap<=0) continue;
            NFBSplitBasis layoutBasis={basis.a,basis.b,basis.c,basis.d};
            NFBSplitMovieTarget layoutTarget=NFBSplitPlanMovie(area.origin.x,area.origin.y,area.size.width,area.size.height,
                lower.origin.y,lower.size.width,lower.size.height,CGRectGetMaxY(lower),
                view.bounds.size.width,view.bounds.size.height,layoutBasis,movieGap);
            if (!layoutTarget.valid) continue;
            if (!NFBApplyNativeMovieFit(view,lower,area)) {
            CGFloat ratio=layoutTarget.scale;
            CGAffineTransform destination = CGAffineTransformScale(basis, ratio, ratio);
            CGPoint target = CGPointMake(layoutTarget.x, layoutTarget.y);
            CGAffineTransform current = view.transform;
            BOOL changed = fabs(current.a-destination.a)>0.0001 || fabs(current.b-destination.b)>0.0001 ||
                fabs(current.c-destination.c)>0.0001 || fabs(current.d-destination.d)>0.0001 ||
                fabs(current.tx-destination.tx)>0.01 || fabs(current.ty-destination.ty)>0.01 ||
                fabs(view.center.x-target.x)>0.5 || fabs(view.center.y-target.y)>0.5;
            if (changed) {
                // Model values become the destination immediately. An identical
                // settling recheck does not restart the animation; a changed
                // destination continues from the current presentation state.
                NFBAuditWindow(view,@"movie-before",YES);
                if (moviePortrait) NFBAuditWindow(moviePortrait,@"movie-lower",YES);
                if (NFBDebugLoggingEnabled()) {
                    __weak UIView *auditUpper=view;
                    NSUInteger auditOperation=NFBSplitCoordinator.shared.operationEpoch;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                        if (auditOperation==NFBSplitCoordinator.shared.operationEpoch) NFBAuditWindow(auditUpper,@"movie+0.4",YES);
                    });
                }
                void (^apply)(void) = ^{ view.transform = destination; view.center = target; };
                if (record.moved && !UIAccessibilityIsReduceMotionEnabled()) {
                    [UIView animateWithDuration:0.28 delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState |
                            UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseInOut
                        animations:apply completion:nil];
                } else [UIView performWithoutAnimation:apply];
                NFBDebugLog(@"movie: target app=%@ center=%@ size=%.1fx%.1f animated=%d",
                    appOfWindow(view), NSStringFromCGPoint(target), w*ratio, h*ratio, record.moved);
                record.moved = YES;
                record.appliedTransform = destination;
                record.appliedCenter = target;
            }
            } // conservative71 fallback only if native transaction unavailable
        }
        UIView *black = [movieBackdrops objectForKey:parent];
        if (!black) {
            black = [UIView new]; black.backgroundColor = UIColor.blackColor;
            black.userInteractionEnabled = NO; black.accessibilityElementsHidden = YES;
            [movieBackdrops setObject:black forKey:parent];
        }
        black.frame = area;
        // Insert behind the lowest floating sibling, never above another app.
        UIView *lowest = nil;
        for (UIView *child in parent.subviews) if ([windows containsObject:child]) { lowest = child; break; }
        if (lowest) [parent insertSubview:black belowSubview:lowest];
    }
    // Rearm only once after losing a previously owned session, and only in
    // a complete observation with no lower app and no replacement desktop.
    if (movieIsActive && classAvailable && sceneAvailable && !moviePortrait &&
        movieOwnsDesktop && movieDesktopSession && !NFBDesktopSessionIdentifier() &&
        !movieDesktopRecoveryUsed && movieDesktopAnchor.window &&
        NFBMovieValidLower(movieDesktopAnchor.frame, movieDesktopAnchor.superview.bounds)) {
        movieDesktopRecoveryUsed=YES;
        movieDesktopAttempted=NO;
        NFBDebugLog(@"movie-desktop: recover lost session=%lu",(unsigned long)movieDesktopSession);
    }
    if (movieIsActive && !moviePortrait && movieDesktopAnchor.window && !movieDesktopAttempted &&
        NFBMovieValidLower(movieDesktopAnchor.frame, movieDesktopAnchor.superview.bounds)) {
        // Geometry is committed before consuming the one-shot attempt. Invalid
        // close-animation samples never create a failed desktop transaction.
        movieDesktopAttempted = YES;
        NSString *nfbFront=nil;
        if (nfbEnteringMovie && observation.landscapeWindows.count==1 && !NFBDesktopSplitActive()) {
            NSString *upper=appOfWindow(observation.landscapeWindows.firstObject);
            NFBInvalidateWindowState();
            NFBWindowState *current=NFBCurrentWindowState();
            if (upper.length && !current.home && current.frontApp.length && ![upper isEqual:current.frontApp]) nfbFront=[current.frontApp copy];
        }
        if (!NFBDesktopSplitActive()) movieOwnsDesktop = NFBShowDesktopInSplit(movieDesktopAnchor);
        movieDesktopSession=movieOwnsDesktop ? NFBDesktopSessionIdentifier() : 0;
        if (movieOwnsDesktop) NFBSetMovieDesktopParked(movieDesktopSession, NO);
        if (movieOwnsDesktop && nfbFront.length) {
            NSUInteger sid=movieDesktopSession, epoch=NFBSplitCoordinator.shared.operationEpoch;
            dispatch_async(dispatch_get_main_queue(),^{
                if (movieIsActive && movieOwnsDesktop && movieDesktopSession==sid && !moviePortrait && !NFBOpeningSession &&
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
    NSMutableArray<UIWindow *> *touchHosts = [NSMutableArray array];
    if (movieIsActive && !NFBMovieDesktopParked() && ((movieOwnsDesktop && movieDesktopSession==NFBDesktopSessionIdentifier()) || NFBDesktopIndependentAnchor()) && NFBDesktopSplitActive()) {
        for (UIView *view in observation.landscapeWindows) if (view.window &&
            ![touchHosts containsObject:view.window]) [touchHosts addObject:view.window];
    }
    // The host is now above the desktop for native touch delivery. Its black
    // backdrop must NOT rise over the hosted desktop pixels. Cut the pane and native top band
    // out of the backdrop; keep the rest pure black and all layers noninteractive.
    UIView *desktopCutout = NFBDesktopIndependentAnchor() ?: movieDesktopAnchor;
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
            CGRect band=(!moviePortrait && !NFBMovieDesktopParked()) ? NFBStatusBand(black,hole) : CGRectZero;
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
        } else black.layer.mask = nil;
    }
    NFBUpdateMovieDesktopTouchHosts(touchHosts);
    // Publish roots from exactly the observation that produced the geometry and
    // host lease. No hit-time full-window rescan may introduce unrelated views.
    NSArray<UIView *> *minis=movieIsActive ? observation.miniWindows : nil;
    NSMutableArray<UIView *> *uppers=[NSMutableArray array];
    for (UIView *upper in observation.landscapeWindows) if ([active containsObject:upper]) [uppers addObject:upper];
    NFBReconcileMiniOrder(minis,uppers);
    NSMutableArray<UIView *> *touchRoots=[uppers mutableCopy];
    for (UIView *mini in minis) if ([touchHosts containsObject:mini.window]) [touchRoots addObject:mini];
    NFBPublishMovieTouchWindows(touchRoots, NFBDesktopSessionIdentifier());
    for (UIView *view in movieRecords.keyEnumerator.allObjects)
        if (![active containsObject:view]) movieRestore(view);
    for (UIView *parent in movieBackdrops.keyEnumerator.allObjects) if (![parents containsObject:parent]) {
        [[movieBackdrops objectForKey:parent] removeFromSuperview];
        [movieBackdrops removeObjectForKey:parent];
    }
    return movieIsActive && active.count > 0;
}

void NFBRecheckMovieLayout(void) {
    if (!NSThread.isMainThread) return;
    movieReadAt = 0;
    BOOL active = NFBUpdateMovieMode(YES);
    NFBDebugLog(@"movie-keyboard: recheck active=%d lower=%@", active, NSStringFromCGRect(movieLowerScreen));
    if (!NFBDebugLoggingEnabled() || !active) return;
    for (UIView *view in movieRecords.keyEnumerator.allObjects) {
        NFBDebugLog(@"movie-keyboard: app=%@ view=%p window=%p class=%@ level=%.1f frame=%@ interaction=%d",
            appOfWindow(view), view, view.window, NSStringFromClass(view.window.class),
            view.window.windowLevel, NSStringFromCGRect(view.frame), view.userInteractionEnabled);
    }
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
    movieDesktopAttempted=NO; movieReadAt=0;
    NFBApplyMovieObservation(YES,observation);
    BOOL done=NFBDesktopSplitActive();
    NFBDebugLog(@"movie-cleanup: desktop fallback active=%d",done);
    return done;
}
