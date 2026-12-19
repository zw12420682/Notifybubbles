#import "NFBWindowControls.h"
#import "NFBDefaultSplitScale.h"
#import "NFBSplitCoordinator.h"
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
// Weak keys: one initial scale per actual Open window, never retain closed panes.
static NSHashTable<UIView *> *initiallyPlacedWindows;
static NSHashTable<UIView *> *landscapeInitiallyPlaced;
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
            return frame;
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
    return attachmentWindow();
}
CGRect NFBWindowFrameInView(UIView *window, UIView *root) {
    if (!NSThread.isMainThread || !root.window || !window) return CGRectNull;
    @try { return visibleView(window) ? [window convertRect:window.bounds toView:root] : CGRectNull; }
    @catch (__unused NSException *exception) { return CGRectNull; }
}
NSString *NFBSplitAttachmentApp(void) {
    @try { return appOfWindow(attachmentWindow()); }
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
static double NFBDefaultSplitScale(void) {
    id value=CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("DefaultSplitSizePercent"),CFSTR("local.notifybubbles")));
    double percent=[value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : 70;
    return NFBDefaultSplitScaleForPercent(percent);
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
static void NFBPlaceNewLandscapeWindow(UIView *window) {
    NSInteger scene=orientationOf(window,@"sceneOrientation");
    NSInteger container=orientationOf(window,@"containerOrientation");
    if ((scene!=3 && scene!=4) || (container!=3 && container!=4) ||
        boolStateOf(window,@"miniWindowModeEnabled")!=0 ||
        boolStateOf(window,@"isTransitioningFromMiniMode")!=0 || NFBKeyboardVisible()) return;
    if (!landscapeInitiallyPlaced) landscapeInitiallyPlaced=[NSHashTable weakObjectsHashTable];
    if ([landscapeInitiallyPlaced containsObject:window] || !window.window) return;
    UIWindow *host=window.window;
    CGRect frame=[window convertRect:window.bounds toView:host];
    CGFloat safeTop=host.safeAreaInsets.top;
    // Open overlay hosts can report zero safe area. Consult existing scene
    // windows only; never request a scene or create a replacement host.
    for (UIWindow *candidate in host.windowScene.windows)
        if (!candidate.hidden) safeTop=MAX(safeTop,candidate.safeAreaInsets.top);
    if (safeTop<=0 || CGRectIsEmpty(frame) || !isfinite(frame.origin.y)) return;
    UIView *parent=window.superview;
    if (!parent) return; // Never reposition the shared UIWindow itself.
    CGPoint before=[parent convertPoint:CGPointMake(0,CGRectGetMinY(frame)) fromView:host];
    CGPoint after=[parent convertPoint:CGPointMake(0,safeTop) fromView:host];
    CGPoint center=window.center; center.y+=after.y-before.y;
    window.center=center;
    [landscapeInitiallyPlaced addObject:window];
    NFBDebugLog(@"landscape-initial: top=%.1f frame=%@",safeTop,NSStringFromCGRect(window.frame));
}
void NFBObserveSplitPlacement(NSString *app) {
    if (!NSThread.isMainThread) return;
    if (!app.length) { NFBResetSplitPlacement(); return; }
    @try {
        id object = currentWindow();
        if (![object isKindOfClass:UIView.class]) return;
        UIView *view = object;
        NFBPlaceNewLandscapeWindow(view);
        if (lastWindow == view && [lastApp isEqual:app]) return;
        lastWindow = view; lastApp = [app copy];
        if (!initiallyPlacedWindows) initiallyPlacedWindows=[NSHashTable weakObjectsHashTable];
        if ([initiallyPlacedWindows containsObject:view]) return;
        double desiredScale=NFBDefaultSplitScale();
        __block BOOL applied=NO;
        NSUInteger generation = ++placementGeneration;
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
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
                UIView *window = weakWindow;
            if (applied) return;
            // Placement follows the actual current window, not the rail fallback.
            NSInteger scene = orientationOf(window, @"sceneOrientation");
            NSInteger container = orientationOf(window, @"containerOrientation");
            if (scene!=1 && scene!=2) return;
            if (container!=1 && container!=2) return;
            if (boolStateOf(window,@"miniWindowModeEnabled")!=0 ||
                boolStateOf(window,@"isTransitioningFromMiniMode")!=0) return;
            // Open owns portrait geometry while typing. A queued launch retry
            // must not restore default/bottom placement after keyboard adaptation.
            if (NFBKeyboardVisible()) {
                NFBDebugLog(@"placement: deferred %@ while keyboard visible", app);
                return;
            }
            if (!window || generation != placementGeneration || currentWindow() != window ||
                ![NFBTrollVisibleApp() isEqual:app] ||
                (!window.superview && ![window isKindOfClass:UIWindow.class])) return;
            @try {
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
                BOOL alreadyScaled = fabs(visualScale(window) - desiredScale) < 0.005;
                if (!alreadyScaled) ((void (*)(id, SEL, double))objc_msgSend)(window, scale, desiredScale);
                if (canSync) ((void (*)(id, SEL, BOOL))objc_msgSend)(window, sync, YES);
                [window setNeedsLayout]; [window layoutIfNeeded];
                UIView *parent = window.superview;
                CGRect area = parent ? [parent convertRect:parent.window.bounds fromView:parent.window]
                    : ((UIWindow *)window).screen.bounds;
                CGRect frame = window.frame;
                if (CGRectIsEmpty(frame) || CGRectIsEmpty(area)) return;
                // Adjust center using the rendered frame, preserving rotation/transform.
                CGPoint center = window.center;
                center.x += CGRectGetMinX(area) - CGRectGetMinX(frame);
                center.y += CGRectGetMaxY(area) - CGRectGetMaxY(frame);
                window.center = center;
                // A successful native layout consumes launch placement. Later
                // keyboard rechecks or switching back cannot overwrite user size.
                applied=YES; [initiallyPlacedWindows addObject:window];
                NFBDebugLog(@"placement: %@ requested scale=%.2f frame=%@", app, desiredScale, NSStringFromCGRect(window.frame));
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
        BOOL closed = NFBDispatchRightEdgeTap(window, tap);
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



// Read-only Open window observations; no layout ownership.
static BOOL NFBObservedLandscape(UIView *view) {
    NSInteger a = orientationOf(view, @"sceneOrientation"), b = orientationOf(view, @"containerOrientation");
    return a == 3 || a == 4 || b == 3 || b == 4;
}
static void NFBCollectOpenWindows(UIView *view, Class cls, NSMutableArray<UIView *> *out, NSMutableArray<UIView *> *minis) {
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
    for (UIView *child in view.subviews) NFBCollectOpenWindows(child, cls, out, minis);
}
@implementation NFBOpenWindowObservation @end
NFBOpenWindowObservation *NFBCaptureOpenWindows(void) {
    NSCAssert(NSThread.isMainThread,@"Open observations require main queue");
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
        for (UIWindow *window in ((UIWindowScene *)scene).windows) NFBCollectOpenWindows(window,cls,windows,minis);
    }
    observation.windows=windows; observation.miniWindows=minis;
    NSMutableArray<UIView *> *landscapes=[NSMutableArray array];
    for (UIView *view in windows) if (NFBObservedLandscape(view)) [landscapes addObject:view];
    observation.landscapeWindows=landscapes;
    UIView *portrait=attachmentWindow();
    if ([windows containsObject:portrait] && !NFBObservedLandscape(portrait)) observation.portrait=portrait;
    return observation;
}
