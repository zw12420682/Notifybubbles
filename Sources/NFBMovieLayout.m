#import "NFBMovieInternal.h"
#import "NFBDesktopHost.h"
#import "NFBDebugLog.h"
#import "NFBLayoutLogGate.h"
#import "NFBNativeMovieFit.h"
#import "NFBSplitCoordinator.h"
#import "NFBSplitLayout.h"
#import "NFBMovieHandoff.h"
#import "NFBKeyboard.h"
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
void NFBReconcileMiniOrder(NSArray<UIView *> *minis, NSArray<UIView *> *uppers) {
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
void NFBMoviePrepareLayout(void) {
    if (!movieRecords) movieRecords = [NSMapTable weakToStrongObjectsMapTable];
}
void NFBMovieLayoutWindows(NFBOpenWindowObservation *observation,NSArray<UIView *> *windows,NSHashTable *active,NSHashTable *parents) {
    if (NFBMovieState()->active) for (UIView *view in windows) {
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
                if (!NFBMovieState()->anchor) {
                    NFBMovieState()->anchor = [UIView new];
                    NFBMovieState()->anchor.userInteractionEnabled = NO;
                }
                // Reparent before assigning parent-local coordinates.
                if (NFBMovieState()->anchor.superview != parent) [parent addSubview:NFBMovieState()->anchor];
                if (!CGRectEqualToRect(NFBMovieState()->anchor.frame,lower)) NFBMovieState()->anchor.frame = lower;
            }
            CGFloat standardTop=CGRectGetMinY(lower);
            // Keep the desktop anchor stable. Video fitting alone follows the
            // valid live lower app after manual resize/move or keyboard changes.
            if (NFBMovieState()->portrait.window) {
                CGRect keyboardLower=[NFBMovieState()->portrait convertRect:NFBMovieState()->portrait.bounds toView:parent];
                BOOL sameLower=record.fitLowerKnown && record.fitLowerWindow==NFBMovieState()->portrait &&
                    record.fitLowerParent==NFBMovieState()->portrait.superview && record.fitLowerHost==NFBMovieState()->portrait.window &&
                    CGRectEqualToRect(record.fitArea,area);
                if (NFBMovieValidLower(keyboardLower,area) &&
                    boolStateOf(NFBMovieState()->portrait,@"isTransitioningFromMiniMode")==0 &&
                    boolStateOf(NFBMovieState()->portrait,@"isClosingWithKeepAliveAnimation")==0) {
                    lower=keyboardLower;
                    record.fitLowerWindow=NFBMovieState()->portrait;
                    record.fitLowerParent=NFBMovieState()->portrait.superview;
                    record.fitLowerHost=NFBMovieState()->portrait.window;
                    record.fitLowerFrame=lower;record.fitArea=area;record.fitLowerKnown=YES;
                } else if (sameLower) {
                    // Native keyboard geometry can temporarily extend beyond
                    // screen. Never substitute the unrelated standard desktop.
                    lower=record.fitLowerFrame;
                    static CGRect sampleA0,sampleB0; static double sampleTime0;
                    if (NFBDebugLoggingEnabled() && NFBLayoutLogDue(keyboardLower,lower,&sampleA0,&sampleB0,&sampleTime0))
                        NFBDebugLog(@"movie-fit: retained lower app=%@ rejected=%@ accepted=%@",
                        appOfWindow(NFBMovieState()->portrait),NSStringFromCGRect(keyboardLower),NSStringFromCGRect(lower));
                } else {
                    record.fitLowerKnown=NO;
                    static CGRect sampleA1,sampleB1; static double sampleTime1;
                    if (NFBDebugLoggingEnabled() && NFBLayoutLogDue(keyboardLower,area,&sampleA1,&sampleB1,&sampleTime1))
                        NFBDebugLog(@"movie-fit: defer new lower app=%@ frame=%@",appOfWindow(NFBMovieState()->portrait),NSStringFromCGRect(keyboardLower));
                    continue; // No prior geometry for this identity: do not guess.
                }
            }
            if (!NFBMovieState()->portrait.window) record.fitLowerKnown=NO;
            if (NFBMovieState()->portrait && needsMovieAnchor && NFBMovieState()->ownsDesktop) {
                lower.origin.y=NFBStableMovieTop(lower.origin.y,standardTop,NFBKeyboardVisible());
            }
            NFBMovieState()->lowerScreen = [parent convertRect:lower toView:parent.window];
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
                if (NFBMovieState()->portrait) NFBAuditWindow(NFBMovieState()->portrait,@"movie-lower",YES);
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
        NFBMoviePlaceBlack(parent,area,windows);
    }
}
void NFBMovieReleaseUnused(NSHashTable *active) {
    for (UIView *view in movieRecords.keyEnumerator.allObjects)
        if (![active containsObject:view]) movieRestore(view);
}
void NFBMovieLogLayout(void) {
    for (UIView *view in movieRecords.keyEnumerator.allObjects) {
        NFBDebugLog(@"movie-keyboard: app=%@ view=%p window=%p class=%@ level=%.1f frame=%@ interaction=%d",
            appOfWindow(view), view, view.window, NSStringFromClass(view.window.class),
            view.window.windowLevel, NSStringFromCGRect(view.frame), view.userInteractionEnabled);
    }
}

// Read-only: diagnose disabled roots/ancestors and duplicate visible app IDs.
// Never make Open windows interactive, activate scenes or change audio.
void NFBMovieTraceInteraction(NFBOpenWindowObservation *observation) {
    if (!NFBDebugLoggingEnabled() || !NFBMovieState()->active || !observation.classAvailable || !observation.sceneAvailable) return;
    static NSMapTable<UIView *,NSString *> *reported;
    static NSUInteger priorGeneration;
    if (!reported || priorGeneration!=NFBMovieState()->generation) {
        reported=[NSMapTable weakToStrongObjectsMapTable];priorGeneration=NFBMovieState()->generation;
    }
    NSMutableDictionary<NSString *,NSNumber *> *counts=[NSMutableDictionary dictionary];
    NSMutableArray<UIView *> *all=[NSMutableArray arrayWithArray:observation.windows ?: @[]];
    [all addObjectsFromArray:observation.miniWindows ?: @[]];
    for (UIView *view in all) {
        NSString *app=appOfWindow(view);if (!app.length) continue;
        counts[app]=@([counts[app] unsignedIntegerValue]+1);
    }
    for (UIView *view in observation.landscapeWindows ?: @[]) {
        if (!view.window) continue;
        UIView *blocked=nil;NSUInteger depth=0;
        for (UIView *v=view;v && depth<24;v=v.superview,depth++) {
            if (v.hidden || v.alpha<.01 || !v.userInteractionEnabled) { blocked=v;break; }
            if (v==view.window) break;
        }
        NSString *app=appOfWindow(view) ?: @"?";
        NSString *stamp=[NSString stringWithFormat:@"%p|%p|%d|%d|%.2f|%d|%lu",view.window,blocked,view.userInteractionEnabled,view.hidden,view.alpha,view.window.userInteractionEnabled,(unsigned long)[counts[app] unsignedIntegerValue]];
        if ([stamp isEqual:[reported objectForKey:view]]) continue;
        [reported setObject:stamp forKey:view];
        NFBDebugLog(@"movie114: root=%p app=%@ host=%p rootInteraction=%d hidden=%d alpha=%.2f blocker=%@/%p hostInteraction=%d matchingVisible=%lu gen=%lu",view,app,view.window,view.userInteractionEnabled,view.hidden,view.alpha,NSStringFromClass(blocked.class),blocked,view.window.userInteractionEnabled,(unsigned long)[counts[app] unsignedIntegerValue],(unsigned long)NFBMovieState()->generation);
    }
}
