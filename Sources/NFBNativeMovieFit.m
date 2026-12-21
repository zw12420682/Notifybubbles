#import "NFBNativeMovieFit.h"
#import "NFBCenteredFitPolicy.h"
#import "NFBNativeFitOwnership.h"
#import "NFBInterfaces.h"
#import "NFBKeyboard.h"
#import "NFBDebugLog.h"
#import <objc/runtime.h>
#ifndef NFB_NATIVE_FIT_TEST
#import <substrate.h>
#else
extern void MSHookMessageEx(Class,SEL,IMP,IMP *);
#endif
@interface NFBNativeMovieLease : NSObject
@property(nonatomic) NFBNativeFitOwnership ownership;
@property(nonatomic,weak) UIView *parent;
@property(nonatomic,weak) UIWindow *host;
@property(nonatomic) NSInteger scene,container;
@property(nonatomic) NSUInteger sizeRevision;
@property(nonatomic) BOOL fitReady, keyboard, temporaryManualFit;
@property(nonatomic) CGRect fitArea, fitLower, fitUnit, fitBounds, hostBounds;
@property(nonatomic) NSInteger resolved;
@property(nonatomic) CGFloat safeY;
@property(nonatomic) double requested;
@property(nonatomic) CGAffineTransform appliedTransform;
@property(nonatomic) CFTimeInterval lastReasonLog;
@property(nonatomic) CGPoint originalCenter,appliedCenter;
@property(nonatomic) CGAffineTransform originalTransform;
@end
@implementation NFBNativeMovieLease @end
static NSMapTable<UIView *,NFBNativeMovieLease *> *NFBFitLeases;
// Manual intent survives a lease ending, but not a new slider revision.
static NSMapTable<UIView *,NSNumber *> *NFBFitManual;
static NSMapTable<UIView *,NSHashTable<UIGestureRecognizer *> *> *NFBActiveFitPans;
static BOOL NFBFitHooksReady;
static NSHashTable<UIView *> *NFBTouchedWindows;
BOOL NFBPlacementTrackingReady(void) { return NFBFitHooksReady; }
BOOL NFBHasManualWindowInput(UIView *view) {
    return [NFBTouchedWindows containsObject:view];
}
static double NFBMovieSizeFactor=1;
static NSUInteger NFBMovieSizeRevision;
void NFBConfigureMovieSize(double percent) {
    if (!NSThread.isMainThread) return;
    double factor=isfinite(percent) ? fmax(.5,fmin(1.5,percent/100.0)) : 1;
    if (fabs(factor-NFBMovieSizeFactor)>0.000001) {
        ++NFBMovieSizeRevision;
        NFBDebugLog(@"native-fit-slider: revision=%lu percent=%.2f",(unsigned long)NFBMovieSizeRevision,factor*100);
    }
    NFBMovieSizeFactor=factor;
}
static double NFBFitScale(id v) {
    return ((double(*)(id,SEL))objc_msgSend)(v,NSSelectorFromString(@"visualScale"));
}
static NSInteger NFBFitDirection(id v,NSString *name) {
    return ((NSInteger(*)(id,SEL))objc_msgSend)(v,NSSelectorFromString(name));
}
static BOOL NFBFitSignature(id v,NSString *name,const char *ret,const char *arg) {
    NSMethodSignature *s=NFBSignature(v,NSSelectorFromString(name));
    return s && s.numberOfArguments==(arg?3:2) && !strcmp(s.methodReturnType,ret) &&
        (!arg || !strcmp([s getArgumentTypeAtIndex:2],arg));
}
static BOOL NFBFitCompatible(id v) {
    return NFBFitHooksReady &&
        NFBFitSignature(v,@"visualScale",@encode(double),NULL) &&
        NFBFitSignature(v,@"setVisualScale:",@encode(void),@encode(double)) &&
        NFBFitSignature(v,@"refreshScaleLayoutForCurrentVisualScale",@encode(void),NULL) &&
        NFBFitSignature(v,@"fixedVirtualSceneFrame",@encode(CGRect),NULL) &&
        NFBFitSignature(v,@"sceneOrientation",@encode(NSInteger),NULL) &&
        NFBFitSignature(v,@"containerOrientation",@encode(NSInteger),NULL) &&
        NFBFitSignature(v,@"resolvedSceneOrientation",@encode(NSInteger),NULL);
}
static void NFBFitRefresh(id v,double scale) {
    ((void(*)(id,SEL,double))objc_msgSend)(v,NSSelectorFromString(@"setVisualScale:"),scale);
    ((void(*)(id,SEL))objc_msgSend)(v,NSSelectorFromString(@"refreshScaleLayoutForCurrentVisualScale"));
}
BOOL NFBNativeMovieFitCaptured(UIView *view) { return [NFBFitLeases objectForKey:view]!=nil; }
void NFBEndNativeMovieFit(UIView *view) {
    NFBNativeMovieLease *lease=[NFBFitLeases objectForKey:view];
    if (!lease) return;
    @try {
        NFBNativeFitOwnership state=lease.ownership;
        BOOL same=view.superview==lease.parent && view.window==lease.host &&
            NFBFitDirection(view,@"sceneOrientation")==lease.scene &&
            NFBFitDirection(view,@"containerOrientation")==lease.container;
        BOOL manual=[NFBFitManual objectForKey:view]!=nil && !lease.temporaryManualFit;
        if (NFBNativeFitCanRestore(&state,NFBFitScale(view),same,manual)) {
            BOOL ownCenter=CGPointEqualToPoint(view.center,lease.appliedCenter);
            NFBFitRefresh(view,state.original);
            if (ownCenter) view.center=lease.originalCenter;
            view.transform=lease.originalTransform;
        }
    } @catch (__unused NSException *error) {}
    [NFBFitLeases removeObjectForKey:view];
    // Manual marker remains through this window's lifetime: never re-capture
    // a user's size just because direction/parent changes within the same pane.
}
BOOL NFBApplyNativeMovieFit(UIView *view,CGRect lower,CGRect area) {
    NFBInstallNativeMovieFit(); // Open may load after our constructor.
    if (!NSThread.isMainThread || !view.superview || !view.window || !NFBFitCompatible(view)) {
        static CFTimeInterval logged;
        CFTimeInterval now=NSProcessInfo.processInfo.systemUptime;
        if (now-logged>3) { logged=now; NFBDebugLog(@"native-fit-unavailable: hooks=%d parent=%p host=%p compatible=%d",NFBFitHooksReady,view.superview,view.window,NFBFitCompatible(view)); }
        return NO;
    }
    @try {
        NFBNativeMovieLease *lease=[NFBFitLeases objectForKey:view];
        NSNumber *manualRevision=[NFBFitManual objectForKey:view];
        BOOL reapply=manualRevision ? manualRevision.unsignedIntegerValue!=NFBMovieSizeRevision :
            (lease && lease.sizeRevision!=NFBMovieSizeRevision);
        for (UIGestureRecognizer *pan in [NFBActiveFitPans objectForKey:view]) {
            if (pan.state==UIGestureRecognizerStateBegan || pan.state==UIGestureRecognizerStateChanged) return YES;
        }
        BOOL keyboard=NFBKeyboardVisible();
        BOOL temporary=manualRevision!=nil && !reapply;
        // A completed user gesture owns ordinary layout, but not the temporary
        // keyboard-safe rectangle. An active gesture has already returned above.
        if (temporary && !keyboard) {
            if (lease.temporaryManualFit) {
                NFBDebugLog(@"native-keyboard-restore: manual target=%p",view);
                NFBEndNativeMovieFit(view);
            }
            return YES;
        }
        NSInteger scene=NFBFitDirection(view,@"sceneOrientation"),container=NFBFitDirection(view,@"containerOrientation");
        if (lease && (lease.parent!=view.superview || lease.host!=view.window || lease.scene!=scene || lease.container!=container)) {
            NFBEndNativeMovieFit(view);return YES;
        }
        UIWindow *host=view.window;
        CGFloat top=host.safeAreaInsets.top;
        for (UIWindow *w in host.windowScene.windows) if (!w.hidden) top=MAX(top,w.safeAreaInsets.top);
        if (top<=0 || !isfinite(top)) return lease!=nil;
        CGPoint safe=[view.superview convertPoint:CGPointMake(0,top) fromView:host];
        CGRect unit=CGRectZero;
        SEL frameSelector=NSSelectorFromString(@"fixedVirtualSceneFrame");
#if defined(__x86_64__)
        ((void(*)(CGRect *,id,SEL))objc_msgSend_stret)(&unit,view,frameSelector);
#else
        unit=((CGRect(*)(id,SEL))objc_msgSend)(view,frameSelector);
#endif
        NSInteger resolved=NFBFitDirection(view,@"resolvedSceneOrientation");
        double uw=unit.size.width,uh=unit.size.height;
        if (resolved==3 || resolved==4) { double temp=uw;uw=uh;uh=temp; }

        // Before Open publishes keyboard geometry, reserve the full-width
        // portrait footprint (390x693 on the reported 390x844 device). Only
        // tighten the video boundary. Never move the actual portrait or anchor.
        if (keyboard) {
            CGFloat reserve=MIN(area.size.width*16.0/9.0,area.size.height*0.82);
            CGFloat limit=MAX(safe.y+36,CGRectGetMaxY(area)-reserve);
            lower.origin.y=MIN(lower.origin.y,limit);
        }
        NFBCenteredNativeTarget target=NFBCenteredNativeFit(area.origin.x,safe.y,area.size.width,lower.origin.y,4,uw,uh);
        if (!target.valid) return lease!=nil;
        double baselineBottom=target.y+target.height/2;
        // Keyboard fit is temporary. Never overwrite the user's slider value.
        double factor=keyboard ? MIN(1.0,NFBMovieSizeFactor) : NFBMovieSizeFactor;
        target.scale*=factor;
        if (!NFBFitLeases) NFBFitLeases=[NSMapTable weakToStrongObjectsMapTable];
        if (!lease) {
            lease=[NFBNativeMovieLease new];lease.parent=view.superview;lease.host=host;
            lease.scene=scene;lease.container=container;
            lease.originalCenter=view.center;lease.originalTransform=view.transform;
            lease.sizeRevision=NFBMovieSizeRevision;
            [NFBFitLeases setObject:lease forKey:view];
        }
        NFBNativeFitOwnership state=lease.ownership;
        if (temporary && !lease.temporaryManualFit) {
            double before=NFBFitScale(view);
            if (!NFBNativeFitScaleValid(before)) return YES;
            lease.originalCenter=view.center;lease.originalTransform=view.transform;
            state=(NFBNativeFitOwnership){0};lease.fitReady=NO;
            lease.temporaryManualFit=YES;
            NFBDebugLog(@"native-keyboard-borrow: target=%p original=%.5f",view,before);
        }
        if (reapply) {
            // Explicit setting change opts this pane back into automatic size.
            // Restore on exit to the user's CURRENT geometry, not pre-drag data.
            BOOL yielded=!lease.temporaryManualFit && (state.relinquished || manualRevision!=nil);
            lease.temporaryManualFit=NO;
            if (yielded) {
                lease.originalCenter=view.center;lease.originalTransform=view.transform;
                state=(NFBNativeFitOwnership){0};
            }
            lease.sizeRevision=NFBMovieSizeRevision;
            [NFBFitManual removeObjectForKey:view];
            NFBDebugLog(@"native-fit-reapply: target=%p revision=%lu",view,(unsigned long)NFBMovieSizeRevision);
        }
        double current=NFBFitScale(view);
        if (!NFBNativeFitScaleValid(current)) return YES;
        if (state.owns && !NFBNativeFitSameScale(current,state.applied)) {
            // No drag/resize callback: a scale mismatch is not a manual gesture.
            // Invalidate the applied result, never recapture the original scale.
            if (NSProcessInfo.processInfo.systemUptime-lease.lastReasonLog>3) {
                lease.lastReasonLog=NSProcessInfo.processInfo.systemUptime;
                NFBDebugLog(@"native-fit-drift: target=%p current=%.5f previous=%.5f keyboard=%d",view,current,state.applied,keyboard);
            }
            state.owns=false;lease.fitReady=NO;
        }
        if (!NFBNativeFitCanApply(&state,current,NO)) return YES;
        if (temporary) target.scale=MIN(target.scale,state.original);
        // A clamped result is stable only within its exact layout context.

        BOOL reuse=lease.fitReady && !reapply && state.owns && current==state.applied &&
            target.scale==lease.requested && lease.keyboard==keyboard && lease.safeY==safe.y &&
            lease.resolved==resolved && CGRectEqualToRect(lease.fitUnit,unit) &&
            CGRectEqualToRect(lease.fitArea,area) && lease.fitLower.origin.y==lower.origin.y &&
            CGRectEqualToRect(lease.hostBounds,host.bounds) && CGRectEqualToRect(lease.fitBounds,view.bounds) &&
            CGAffineTransformEqualToTransform(lease.appliedTransform,view.transform);
        if (reuse && CGPointEqualToPoint(view.center,lease.appliedCenter)) return YES;
        lease.fitReady=NO;
        double shrink=1;
        if (!reuse) {
            NFBFitRefresh(view,target.scale);
            double applied=NFBFitScale(view);
            if (!NFBNativeFitScaleValid(applied)) return YES;
            NFBNativeFitCommit(&state,applied);lease.ownership=state;
            CGRect actual=[view convertRect:view.bounds toView:view.superview];
            double room=lower.origin.y-4-safe.y;
            shrink=factor>1 ? 1 : fmin(1,fmin(area.size.width/MAX(1,actual.size.width),room/MAX(1,actual.size.height)));
            if (shrink<=0 || !isfinite(shrink)) return YES;
            if (shrink<0.999) view.transform=CGAffineTransformScale(view.transform,shrink,shrink);
            if (keyboard || lease.keyboard) NFBDebugLog(@"native-keyboard-fit: up=%d lower=%.2f requested=%.5f applied=%.5f shrink=%.4f",keyboard,lower.origin.y,target.scale,applied,shrink);
        }
        CGRect rendered=[view convertRect:view.bounds toView:view.superview];
        if (CGRectIsEmpty(rendered) || !isfinite(CGRectGetMaxY(rendered))) return YES;
        CGPoint anchored=CGPointMake(target.x,view.center.y+baselineBottom-CGRectGetMaxY(rendered));
        if (!isfinite(anchored.y)) return YES;
        if (fabs(view.center.x-anchored.x)>.001 || fabs(view.center.y-anchored.y)>.001) view.center=anchored;
        lease.appliedCenter=view.center;
        lease.requested=target.scale;lease.fitBounds=view.bounds;lease.hostBounds=host.bounds;
        lease.fitArea=area;lease.fitLower=lower;lease.fitUnit=unit;lease.safeY=safe.y;
        lease.keyboard=keyboard;lease.resolved=resolved;lease.appliedTransform=view.transform;
        lease.fitReady=YES;
        if (!reuse)
            NFBDebugLog(@"native-movie-fit: target=%p percent=%.0f requested=%.5f applied=%.5f unit=%.1fx%.1f safeTop=%.1f lowerTop=%.1f area=%@ bounds=%@ center=%@ shrink=%.5f",view,NFBMovieSizeFactor*100,target.scale,NFBFitScale(view),uw,uh,safe.y,lower.origin.y,NSStringFromCGRect(area),NSStringFromCGRect(view.bounds),NSStringFromCGPoint(view.center),shrink);
        return YES;
    } @catch (NSException *error) { NFBErrorLog(@"native-movie-fit: %@",error.name);return NFBNativeMovieFitCaptured(view); }
}
static void (*NFBOriginalManualPan[4])(id,SEL,id);
static void NFBFitManualAction(id self,SEL cmd,id gesture,NSUInteger index) {
    if (NSThread.isMainThread && [gesture isKindOfClass:UIGestureRecognizer.class]) {
        UIGestureRecognizerState state=[(UIGestureRecognizer *)gesture state];
        if (state==UIGestureRecognizerStateBegan || state==UIGestureRecognizerStateChanged) {
            NSHashTable *pans=[NFBActiveFitPans objectForKey:self];
            if (!pans) {
                pans=[NSHashTable weakObjectsHashTable];
                [NFBActiveFitPans setObject:pans forKey:self];
            }
            [pans addObject:gesture];
            [NFBTouchedWindows addObject:self];
            [NFBFitManual setObject:@(NFBMovieSizeRevision) forKey:self];
            NFBNativeMovieLease *lease=[NFBFitLeases objectForKey:self];
            if (lease) { lease.temporaryManualFit=NO; lease.fitReady=NO; NFBNativeFitOwnership own=lease.ownership;own.owns=NO;own.relinquished=YES;lease.ownership=own; }
        }
    }
    NFBOriginalManualPan[index](self,cmd,gesture);
}
static void NFBFitPan0(id s,SEL c,id g) { NFBFitManualAction(s,c,g,0); }
static void NFBFitPan1(id s,SEL c,id g) { NFBFitManualAction(s,c,g,1); }
static void NFBFitPan2(id s,SEL c,id g) { NFBFitManualAction(s,c,g,2); }
static void NFBFitPan3(id s,SEL c,id g) { NFBFitManualAction(s,c,g,3); }
void NFBInstallNativeMovieFit(void) {
    if (NFBFitHooksReady || !NSThread.isMainThread) return;
    Class cls=NSClassFromString(@"FloatingAppWindow");
    const char *names[]={"handlePan:","handleResizeRef:","tojb_scheduler_handleDragPan:","tojb_scheduler_handleResizeButtonPan:"};
    IMP replacements[]={(IMP)NFBFitPan0,(IMP)NFBFitPan1,(IMP)NFBFitPan2,(IMP)NFBFitPan3};
    Method methods[4];
    for (NSUInteger i=0;i<4;i++) {
        methods[i]=class_getInstanceMethod(cls,sel_registerName(names[i]));
        if (!methods[i]) return;
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(methods[i])];
        if (sig.numberOfArguments!=3 || strcmp(sig.methodReturnType,@encode(void)) || strcmp([sig getArgumentTypeAtIndex:2],@encode(id))) return;
    }
    NFBFitManual=[NSMapTable weakToStrongObjectsMapTable];
    NFBActiveFitPans=[NSMapTable weakToStrongObjectsMapTable];
    for (NSUInteger i=0;i<4;i++) {
        SEL sel=sel_registerName(names[i]);
        class_addMethod(cls,sel,method_getImplementation(methods[i]),method_getTypeEncoding(methods[i]));
        MSHookMessageEx(cls,sel,replacements[i],(IMP *)&NFBOriginalManualPan[i]);
    }
    NFBTouchedWindows=[NSHashTable weakObjectsHashTable];
    NFBFitHooksReady=YES;
}
