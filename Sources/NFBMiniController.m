#import "NFBMiniEdgeGuard.h"
#import "NFBMiniPolicy.h"
#import "NFBMiniController.h"
#import "NFBMiniTiming.h"
#import "NFBMiniAnchor.h"
#import "NFBDeckOrder.h"
#import "NFBWindowControls.h"
#import "NFBWindowState.h"
#import "NFBSplitCoordinator.h"
#import "NFBDesktopHost.h"
#import "NFBHomeSwipeClose.h"
#import "NFBPrivate.h"
#import "NFBKeyboard.h"
#import "NFBSystemDesktop.h"
#import "NFBSwitcher.h"
#import "NFBTrollOpen.h"
#import "NFBDebugLog.h"
#import <QuartzCore/QuartzCore.h>
#import <substrate.h>
@interface NFBMiniHitLayer : UIView @end
@implementation NFBMiniHitLayer
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit=[super hitTest:point withEvent:event];return hit==self?nil:hit;
}
@end

static __weak NFBMiniController *NFBActiveMiniController;
@interface NFBMiniController ()
@property(nonatomic,weak) id<NFBMiniHost> host;
@property(nonatomic,strong) NFBMiniEdgeGuard *edgeGuard;
@property(nonatomic,weak) UIView *lowerIdentity,*lowerParent;
@property(nonatomic,weak) UIWindow *lowerHost;
@property(nonatomic) BOOL lossAttempted,lowerClosing;
@property(nonatomic) NSUInteger lossEpoch;
@property(nonatomic,copy) NSString *evictedApp;
@property(nonatomic,strong) NSNumber *evictedPosition;
@property(nonatomic,weak) UIView *rollbackLower;
@property(nonatomic,weak) UIWindowScene *rollbackScene;
@property(nonatomic) NSUInteger rollbackEpoch,rollbackPhase;
@property(nonatomic) CFTimeInterval rollbackUntil;
- (void)nfbForgetEviction;
@property(nonatomic,readwrite) BOOL active;
@property(nonatomic,copy) NSString *nfbEntryApp;
@property(nonatomic) CFTimeInterval nfbEntryDeadline;
@property(nonatomic) NSUInteger nfbEpoch;
@property(nonatomic) BOOL nfbSent,nfbEntryShrunk,nfbRecover;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *nfbPositions;
@property(nonatomic,copy) NSString *nfbDragging;
@property(nonatomic,weak) UIPanGestureRecognizer *nfbPan;
@property(nonatomic) CFTimeInterval nfbRelease;
@property(nonatomic,strong) UIView *nfbAnimationCover;
@property(nonatomic,weak) UIView *nfbUp,*nfbDown;
@property(nonatomic) BOOL nfbEnded,nfbFading;
@property(nonatomic) CFTimeInterval nfbAnimationStart;
@property(nonatomic) NSUInteger nfbStable;
@property(nonatomic) CGRect nfbLowerRect,nfbUpperRect;
@property(nonatomic) NSUInteger nfbMotionToken;
@property(nonatomic) CFTimeInterval nfbRequestStart;
@property(nonatomic,strong) UIView *nfbDeck;
@property(nonatomic,strong) NSTimer *nfbMiniTimer;
@property(nonatomic,strong) NSHashTable<UIView *> *nfbCreated;
@property(nonatomic,strong) NSMapTable<UIView *,NSArray *> *nfbMiniGeometry;
@property(nonatomic,copy) NSArray<NSString *> *nfbSlots;
@property(nonatomic,readwrite,copy) NSString *lowerApp;
@property(nonatomic,copy) NSString *nfbWanted;
@property(nonatomic,strong) UIView *nfbBackdrop;
@property(nonatomic,strong) UIButton *nfbExit;
@property(nonatomic,strong) NSMutableOrderedSet<NSString *> *nfbArrivalOrder;
@property(nonatomic,strong) UIView *nfbStatus;
@property(nonatomic) CFTimeInterval nfbDeckDeadline,nfbDeckMiss,nfbMiniNext;
@property(nonatomic,strong) NSHashTable<UIView *> *nfbExisting;
@property(nonatomic,weak) UIView *nfbCandidate;
@property(nonatomic) CFTimeInterval nfbCandidateSince;
@property(nonatomic) CGFloat nfbBottom;
@property(nonatomic) BOOL nfbPreviousShrunk;
- (void)nfbSelectApp:(NSString *)app;
- (void)nfbTick;
- (void)nfbStop;
@end
@implementation NFBMiniController
- (instancetype)initWithHost:(id<NFBMiniHost>)host {
    if ((self=[super init])) _host=host;
    return self;
}
- (BOOL)pending { return self.nfbDeckMiss || self.nfbWanted || self.rollbackPhase; }
static NSString *NFBMiniBundle(UIView *v) {
    return NFBString(NFBCheckedObject(v,@"bundleID"));
}
static UIView *NFBMiniFindWindow(NSArray *list,NSString *app,UIWindowScene *scene) {
    for (UIView *v in list) if (v.window.windowScene==scene && [NFBMiniBundle(v) isEqual:app]) return v;
    return nil;
}
static void (*NFBMiniOriginalTap)(id,SEL,id);
static void (*NFBMiniOriginalPan)(id,SEL,id);
static BOOL NFBMiniHooksInstalled;
static BOOL NFBManagedMini(NFBMiniController *m,UIView *v) {
    return m.active && [v isKindOfClass:UIView.class] && v.window && v.window.windowScene==m.host.nfbOverlayWindow.windowScene &&
        [m.nfbSlots containsObject:NFBMiniBundle(v)] && NFBCheckedBool(v,@"miniWindowModeEnabled",NO);
}
static void NFBMiniTap(id object,SEL cmd,id gesture) {
    if (!NSThread.isMainThread) { NFBMiniOriginalTap(object,cmd,gesture);return; }
    NFBMiniController *m=NFBActiveMiniController;
    if (!NFBManagedMini(m,object) || ![gesture isKindOfClass:UITapGestureRecognizer.class]) {
        NFBMiniOriginalTap(object,cmd,gesture);return;
    }
    if ([(UITapGestureRecognizer *)gesture state]==UIGestureRecognizerStateEnded && !m.nfbWanted &&
        !m.nfbDragging && CACurrentMediaTime()>=m.nfbRelease && !NFBKeyboardVisible())
        [m nfbSelectApp:NFBMiniBundle(object)];
}
static void NFBMiniPan(id object,SEL cmd,id gesture) {
    if (!NSThread.isMainThread || ![gesture isKindOfClass:UIPanGestureRecognizer.class]) { NFBMiniOriginalPan(object,cmd,gesture);return; }
    NFBMiniController *m=NFBActiveMiniController;UIPanGestureRecognizer *pan=gesture;
    BOOL owned=m.nfbPan==pan || NFBManagedMini(m,object);
    if (owned && pan.state==UIGestureRecognizerStateBegan && !m.nfbDragging) {
        m.nfbDragging=NFBMiniBundle(object);m.nfbPan=pan;
        NFBDebugLog(@"mini: begin %@",m.nfbDragging);
    }
    BOOL end=m.nfbPan==pan && (pan.state==UIGestureRecognizerStateEnded || pan.state==UIGestureRecognizerStateCancelled || pan.state==UIGestureRecognizerStateFailed);
    NFBMiniOriginalPan(object,cmd,gesture);
    if (end && m.active) {
        m.nfbPan=nil;m.nfbRelease=CACurrentMediaTime()+.32;
        NFBDebugLog(@"mini: end %@ closing=%d",m.nfbDragging,NFBCheckedBool(object,@"isClosingWithKeepAliveAnimation",NO));
    }
}
static BOOL NFBInstallMiniGestures(UIView *v) {
    if (NFBMiniHooksInstalled) return YES;
    Class cls=NFBTrollFloatingWindowClass();
    if (!cls || ![v isKindOfClass:cls]) return NO;
    SEL tap=NSSelectorFromString(@"handleMiniModeOverlayTap:"),pan=NSSelectorFromString(@"handleMiniModeOverlayPan:");
    for (NSString *name in @[NSStringFromSelector(tap),NSStringFromSelector(pan)]) {
        SEL sel=NSSelectorFromString(name);Method method=class_getInstanceMethod(cls,sel);
        NSMethodSignature *sig=NFBSignature(v,sel);
        if (!method || sig.numberOfArguments!=3 || strcmp(sig.methodReturnType,"v") || [sig getArgumentTypeAtIndex:2][0]!='@') return NO;
    }
    MSHookMessageEx(cls,pan,(IMP)NFBMiniPan,(IMP *)&NFBMiniOriginalPan);
    MSHookMessageEx(cls,tap,(IMP)NFBMiniTap,(IMP *)&NFBMiniOriginalTap);
    NFBMiniHooksInstalled=NFBMiniOriginalPan && NFBMiniOriginalTap;
    NFBDebugLog(@"mini: native gestures=%d",NFBMiniHooksInstalled);return NFBMiniHooksInstalled;
}
- (void)nfbSyncSlots:(NSString *)selected {
    NSNumber *prior=selected?self.nfbPositions[selected]:nil;
    for (NSString *app in self.nfbPositions.allKeys) if (![self.nfbSlots containsObject:app]) [self.nfbPositions removeObjectForKey:app];
    for (NSString *app in self.nfbSlots) if (!self.nfbPositions[app]) {
        self.nfbPositions[app]=NFBMiniFreeSlot(self.nfbPositions.allValues,prior);prior=nil;
    }
}
- (BOOL)nfbDragBusy:(NFBOpenWindowObservation *)obs scene:(UIWindowScene *)scene now:(CFTimeInterval)now {
    NSString *app=self.nfbDragging;if (!app) return NO;
    UIPanGestureRecognizer *pan=self.nfbPan;
    if (pan && (pan.state==UIGestureRecognizerStateBegan || pan.state==UIGestureRecognizerStateChanged)) return YES;
    if (!self.nfbRelease) self.nfbRelease=now+.32;
    if (now<self.nfbRelease || !obs.sceneAvailable || !obs.classAvailable) return YES;
    UIView *mini=NFBMiniFindWindow(obs.miniWindows,app,scene);
    UIView *expanded=NFBMiniFindWindow(obs.windows,app,scene);
    if (!mini && !expanded) {
        if (now<self.nfbRelease+.36) return YES;
        NFBDebugLog(@"mini: closed %@ slot=%@",app,self.nfbPositions[app]);
        self.nfbSlots=NFBMiniExchangeOrRemove(self.nfbSlots,app,nil);[self.nfbArrivalOrder removeObject:app];[self nfbSyncSlots:nil];
        [self.host setNeedsRefresh];
    } else NFBDebugLog(@"mini: return %@ slot=%@",app,self.nfbPositions[app]);
    self.nfbDragging=nil;self.nfbPan=nil;self.nfbRelease=0;return NO;
}
static BOOL NFBSetMiniMode(UIView *v,BOOL mini) {
    if (!v.window || NFBCheckedBool(v,@"isClosingWithKeepAliveAnimation",YES) || NFBCheckedBool(v,@"isTransitioningFromMiniMode",YES)) return NO;
    @try {
        SEL action=NSSelectorFromString(@"setMiniWindowModeEnabled:animated:");
        NSMethodSignature *sig=NFBSignature(v,action);
        if (sig.numberOfArguments!=4 || strcmp(sig.methodReturnType,"v") ||
            strcmp([sig getArgumentTypeAtIndex:2],@encode(BOOL)) || strcmp([sig getArgumentTypeAtIndex:3],@encode(BOOL))) return NO;
        ((void(*)(id,SEL,BOOL,BOOL))objc_msgSend)(v,action,mini,NO);
        NFBInvalidateWindowState();return YES;
    } @catch (__unused NSException *e) { return NO; }
}
- (void)nfbRestoreMini:(UIView *)v {
    NSArray *record=[self.nfbMiniGeometry objectForKey:v];if (!record) return;
    [self.nfbMiniGeometry removeObjectForKey:v];
    if (!v.window || !NFBCheckedBool(v,@"miniWindowModeEnabled",NO)) return;
    if (CGPointEqualToPoint(v.center,[record[1] CGPointValue]) && [record[2] pointerValue]==(__bridge const void *)v.superview)
        v.center=[record[0] CGPointValue];
}
- (void)nfbEndMotion {
    self.nfbMotionToken++;
    self.nfbUp=nil;self.nfbDown=nil;self.nfbEnded=NO;self.nfbFading=NO;self.nfbStable=0;
    [self.nfbAnimationCover removeFromSuperview];self.nfbAnimationCover=nil;
    self.nfbRequestStart=0;
}
- (void)nfbCheckHandoff:(NSUInteger)token {
    UIView *cover=self.nfbAnimationCover;
    if (!cover || token!=self.nfbMotionToken || self.nfbFading) return;
    if (!self.active || !self.host.nfbCanUseMinis || self.host.nfbOverlayWindow.hidden || [self.host isLocked] || NFBKeyboardVisible() || NFBSplitCoordinator.shared.movieActive) { [self nfbEndMotion];return; }
    UIView *up=self.nfbUp,*down=self.nfbDown;
    BOOL committed=!self.nfbWanted && up.window && down.window && [NFBMiniBundle(down) isEqual:self.lowerApp] &&
        [self.nfbSlots containsObject:NFBMiniBundle(up) ?: @""];
    BOOL valid=committed && !up.hidden && !down.hidden && up.alpha>.98 && down.alpha>.98 &&
        NFBCheckedBool(up,@"miniWindowModeEnabled",NO) && !NFBCheckedBool(down,@"miniWindowModeEnabled",YES) &&
        !NFBCheckedBool(up,@"isTransitioningFromMiniMode",YES) && !NFBCheckedBool(down,@"isTransitioningFromMiniMode",YES);
    if (valid) {
        CGRect a=[down convertRect:down.bounds toView:cover], b=[up convertRect:up.bounds toView:cover];
        valid=!CGRectIsEmpty(a) && !CGRectIsEmpty(b) && a.size.width>b.size.width && CGRectGetMidY(a)>CGRectGetMidY(b) &&
            CGRectIntersectsRect(a,cover.bounds) && CGRectIntersectsRect(b,cover.bounds);
        if (valid) {
            BOOL same=CGRectEqualToRect(CGRectIntegral(a),CGRectIntegral(self.nfbLowerRect)) && CGRectEqualToRect(CGRectIntegral(b),CGRectIntegral(self.nfbUpperRect));
            self.nfbStable=same?self.nfbStable+1:1;self.nfbLowerRect=a;self.nfbUpperRect=b;
        }
    }
    if (!valid) self.nfbStable=0;
    double age=CACurrentMediaTime()-self.nfbAnimationStart;
    int state=NFBMiniHandoffState(self.nfbEnded,committed,(int)self.nfbStable,self.nfbFading,age);
    if (state==2) { [self nfbEndMotion];return; }
    if (!state) return;
    self.nfbFading=YES;
    UIView *railUp=[cover viewWithTag:10901],*railPlate=[cover viewWithTag:10902];
    if (railUp && railPlate) {
        [UIView animateWithDuration:NFBMotionFadeMS/1000.0 animations:^{railUp.frame=self.nfbUpperRect;railPlate.frame=self.nfbLowerRect;}];
    }
    NFBDebugLog(@"mini: handoff %.0fms stable=%lu",age*1000,(unsigned long)self.nfbStable);
    // Drop only the two temporary mattes while both snapshots remain opaque.
    [UIView performWithoutAnimation:^{
        for (UIView *v in cover.subviews) if (v.tag==10801) [v removeFromSuperview];
    }];
    [UIView animateWithDuration:NFBMotionFadeMS/1000.0 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{cover.alpha=0;}
        completion:^(__unused BOOL done){ if (token==self.nfbMotionToken && self.nfbAnimationCover==cover) [self nfbEndMotion]; }];
}
// Schedule only the next check. Skip expired slots on a busy main queue;
// never enqueue a burst of catch-up callbacks or retain an obsolete snapshot.
- (void)nfbSampleHandoff:(NSUInteger)token atMS:(int)ms {
    if (token!=self.nfbMotionToken || !self.nfbAnimationCover || self.nfbFading || ms<0) return;
    double age=CACurrentMediaTime()-self.nfbAnimationStart;
    if (!isfinite(age) || age<0 || age>=NFBMotionDeadlineMS/1000.0) return;
    int64_t wait=(int64_t)(fmax(0,ms/1000.0-age)*NSEC_PER_SEC);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,wait),dispatch_get_main_queue(),^{
        if (token!=self.nfbMotionToken || self.nfbFading || !self.nfbAnimationCover) return;
        @try {
            [self nfbCheckHandoff:token];
            if (token!=self.nfbMotionToken || self.nfbFading || !self.nfbAnimationCover) return;
            double elapsed=(CACurrentMediaTime()-self.nfbAnimationStart)*1000;
            if (elapsed>=0 && elapsed<NFBMotionLimitMS)
                [self nfbSampleHandoff:token atMS:NFBNextMotionSample(ms,(int)elapsed)];
        } @catch (__unused NSException *error) { if (token==self.nfbMotionToken) [self nfbEndMotion]; }
    });
}
- (void)nfbAnimateCover:(UIView *)cover lower:(CGRect)a upper:(CGRect)b changes:(void (^)(void))changes {
    self.nfbAnimationCover=cover;self.nfbAnimationStart=CACurrentMediaTime();self.nfbLowerRect=a;self.nfbUpperRect=b;
    NSUInteger token=self.nfbMotionToken;
    [UIView animateWithDuration:NFBMotionDurationMS/1000.0 delay:0
        options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionBeginFromCurrentState
        animations:changes completion:^(__unused BOOL done){
            if (token==self.nfbMotionToken && self.nfbAnimationCover==cover) self.nfbEnded=YES;
        }];
    [self nfbSampleHandoff:token atMS:NFBMotionFirstMS];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)NFBMotionDeadlineMS*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (token!=self.nfbMotionToken || !self.nfbAnimationCover) return;
        NFBDebugLog(@"mini: deadline stable=%lu fading=%d",(unsigned long)self.nfbStable,self.nfbFading);
        [self nfbEndMotion];
    });
}
- (void)nfbAnimateRail:(UIImageView *)source large:(UIView *)large observation:(NFBOpenWindowObservation *)obs {
    if (!large.window || !source.window || !source.image || self.host.nfbOverlayWindow.hidden || NFBKeyboardVisible() || UIAccessibilityIsReduceMotionEnabled()) return;
    NSNumber *slot=NFBMiniFreeSlot(self.nfbPositions.allValues,nil);
    if (!slot) return;
    UIView *root=self.host.nfbOverlayWindow.rootViewController.view;
    CGRect a=[large convertRect:large.bounds toView:root];
    CGRect icon=[source convertRect:source.bounds toView:root];
    if (CGRectIsEmpty(a) || CGRectIsEmpty(icon) || !CGRectIntersectsRect(root.bounds,icon) || !CGRectContainsRect(CGRectInset(root.bounds,-2,-2),a)) return;
    CGFloat width=root.bounds.size.width;
    CGFloat y=NFBMiniTop(MAX(root.safeAreaInsets.top,self.host.nfbOverlayWindow.safeAreaInsets.top),width,root.bounds.size.height,self.host.nfbOverlayWindow.screen.scale);
    CGSize size=CGSizeMake(width*.305,width*.305*16/9);
    for (UIView *sample in obs.miniWindows) {
        if (![self.nfbSlots containsObject:NFBMiniBundle(sample) ?: @""]) continue;
        CGRect prior=[sample convertRect:sample.bounds toView:root];
        if (prior.size.width>20 && prior.size.width<a.size.width && prior.size.height>30) {size=prior.size;break;}
    }
    CGRect b=CGRectMake(NFBMiniLeft(width,size.width,slot.unsignedIntValue),y,size.width,size.height);
    @try {
        UIView *up=[large snapshotViewAfterScreenUpdates:NO];
        if (!up || up==large || up.superview) return;
        UIView *cover=[[UIView alloc] initWithFrame:root.bounds];cover.userInteractionEnabled=NO;cover.accessibilityElementsHidden=YES;
        UIView *back=[[UIView alloc] initWithFrame:a];back.tag=10801;back.backgroundColor=UIColor.blackColor;[cover addSubview:back];
        up.frame=a;up.clipsToBounds=YES;up.tag=10901;[cover addSubview:up];
        UIView *plate=[[UIView alloc] initWithFrame:icon];plate.tag=10902;plate.clipsToBounds=YES;
        plate.backgroundColor=[UIColor colorWithWhite:.105 alpha:1];plate.layer.cornerRadius=icon.size.width*.23;
        UIImageView *mark=[[UIImageView alloc] initWithImage:source.image];mark.frame=plate.bounds;
        mark.layer.cornerRadius=icon.size.width*.23;mark.clipsToBounds=YES;[plate addSubview:mark];[cover addSubview:plate];[root addSubview:cover];
        [self nfbAnimateCover:cover lower:a upper:b changes:^{
            up.frame=b;plate.frame=a;plate.layer.cornerRadius=24;
            mark.frame=CGRectMake((a.size.width-56)/2,(a.size.height-56)/2,56,56);mark.layer.cornerRadius=13;
        }];
        NFBDebugLog(@"mini: rail app=%@ slot=%@",self.nfbWanted,slot);
    } @catch (__unused NSException *error) { [self nfbEndMotion]; }
}
- (void)nfbAnimatePair:(UIView *)large mini:(UIView *)small {
    if (!large.window || !small.window || UIAccessibilityIsReduceMotionEnabled() || NFBKeyboardVisible() || self.host.nfbOverlayWindow.hidden) return;
    UIView *root=self.host.nfbOverlayWindow.rootViewController.view;
    CGRect a=[large convertRect:large.bounds toView:root],b=[small convertRect:small.bounds toView:root];
    if (CGRectIsEmpty(a) || CGRectIsEmpty(b) || !CGRectContainsRect(CGRectInset(root.bounds,-2,-2),a) ||
        !CGRectContainsRect(root.bounds,b) || a.size.width<=b.size.width || CGRectGetMidY(a)<=CGRectGetMidY(b)) return;
    @try {
        UIView *down=[small snapshotViewAfterScreenUpdates:NO],*up=[large snapshotViewAfterScreenUpdates:NO];
        if (!down || !up || down==up || down.superview || up.superview || down==small || up==large) return;
        UIView *cover=[[UIView alloc] initWithFrame:root.bounds];
        cover.accessibilityElementsHidden=YES;cover.userInteractionEnabled=NO;
        for (NSValue *box in @[[NSValue valueWithCGRect:a],[NSValue valueWithCGRect:b]]) {
            UIView *back=[[UIView alloc] initWithFrame:box.CGRectValue];back.tag=10801;back.backgroundColor=UIColor.blackColor;[cover addSubview:back];
        }
        up.frame=a;down.frame=b;up.clipsToBounds=YES;down.clipsToBounds=YES;
        [cover addSubview:up];[cover addSubview:down];[root addSubview:cover];
        [self nfbAnimateCover:cover lower:a upper:b changes:^{
            up.frame=b;down.frame=a;
        }];
    } @catch (__unused NSException *ex) { [self nfbEndMotion]; }
}
- (void)nfbProbeApp:(NSString *)app token:(NSUInteger)token start:(CFTimeInterval)start afterMS:(int)previous {
    if (!self.active || token!=self.nfbMotionToken || ![self.nfbWanted isEqual:app]) return;
    double elapsed=(CACurrentMediaTime()-start)*1000;
    if (!isfinite(elapsed) || elapsed<0 || elapsed>=420) return;
    int next=NFBNextWindowProbe(previous,(int)elapsed);
    if (next<0) return;
    int64_t wait=(int64_t)((next-elapsed)*NSEC_PER_MSEC);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,wait),dispatch_get_main_queue(),^{
        if (!self.active || token!=self.nfbMotionToken || ![self.nfbWanted isEqual:app]) return;
        @try {
            NFBInvalidateWindowState();[self nfbTick];
            [self nfbProbeApp:app token:token start:start afterMS:next];
        } @catch (NSException *error) {
            NFBDebugLog(@"mini: probe %@",error.name);
            if (token==self.nfbMotionToken) [self nfbEndMotion];
        }
    });
}
- (void)nfbBindLower:(UIView *)view {
    if (!view || ![NFBMiniBundle(view) isEqual:self.lowerApp]) return;
    if (self.lowerIdentity!=view) {
        self.lowerIdentity=view;self.lossAttempted=NO;self.lowerClosing=NO;
        NFBDebugLog(@"mini116: bind app=%@ root=%p host=%p",self.lowerApp,view,view.window);
    }
    self.lowerParent=view.superview;self.lowerHost=view.window;
    [self.edgeGuard protect:view];
}
- (BOOL)nfbHoldLoss:(NFBOpenWindowObservation *)obs now:(CFTimeInterval)now {
    UIView *v=self.lowerIdentity;
    BOOL closing=v && NFBCheckedBool(v,@"isClosingWithKeepAliveAnimation",YES);
    BOOL mini=v && NFBCheckedBool(v,@"miniWindowModeEnabled",NO);
    BOOL same=v && v.superview && v.superview==self.lowerParent && v.window && v.window==self.lowerHost &&
        v.window.windowScene==self.host.nfbOverlayWindow.windowScene && [NFBMiniBundle(v) isEqual:self.lowerApp];
    if (closing) self.lowerClosing=YES;
    if (!self.nfbDeckMiss) {
        self.nfbDeckMiss=now;self.lossEpoch=NFBSplitCoordinator.shared.operationEpoch;
        [self.edgeGuard restore];
        NFBDebugLog(@"mini116: lost app=%@ root=%p host=%p parent=%p same=%d hidden=%d alpha=%.2f mini=%d closing=%d frame=%@",self.lowerApp,v,v.window,v.superview,same,v.hidden,v.alpha,mini,closing,NSStringFromCGRect(v.frame));
    }
    CFTimeInterval elapsed=now-self.nfbDeckMiss;
    BOOL safe=same && mini && [obs.miniWindows containsObject:v] && !obs.portrait && !self.lowerClosing &&
        ![self.nfbSlots containsObject:self.lowerApp] && ![self.host nfbIsClosing:self.lowerApp] &&
        !NFBKeyboardVisible() && !self.nfbDragging && !self.nfbEntryApp && !self.rollbackPhase &&
        !self.nfbWanted && self.lossEpoch==NFBSplitCoordinator.shared.operationEpoch &&
        !NFBCheckedBool(v,@"isTransitioningFromMiniMode",YES) &&
        ![NFBCurrentWindowState().frontApp isEqual:self.lowerApp] && !NFBCheckedObject(v,@"activePanRegion");
    if (NFBMiniShouldRecover(elapsed,safe,self.lossAttempted)) {
        self.lossAttempted=YES;
        BOOL sent=NFBSetMiniMode(v,NO);
        NFBDebugLog(@"mini116: restore existing app=%@ root=%p accepted=%d",self.lowerApp,v,sent);
    }
    if (elapsed<1.6 || (self.lossAttempted && elapsed<2.4)) return YES;
    NFBDebugLog(@"mini116: vacant app=%@ root=%p same=%d mini=%d closing=%d hidden=%d alpha=%.2f frame=%@",self.lowerApp,v,same,mini,self.lowerClosing,v.hidden,v.alpha,NSStringFromCGRect(v.frame));
    self.lowerIdentity=nil;self.lowerApp=nil;return NO;
}
- (void)nfbStop {
    [self.edgeGuard restore];self.edgeGuard=nil;self.lowerIdentity=nil;self.lowerHost=nil;self.lowerParent=nil;
    [self nfbForgetEviction];
    [self nfbEndMotion];
    [self.nfbBackdrop removeFromSuperview];self.nfbBackdrop=nil;
    [self.nfbExit removeFromSuperview];self.nfbExit=nil;
    NFBSetMiniSwipeBlocked(NO);
    [self.nfbStatus removeFromSuperview];self.nfbStatus=nil;
    self.nfbPositions=nil;self.nfbPan=nil;self.nfbDragging=nil;self.nfbRelease=0;
    if (NFBActiveMiniController==self) NFBActiveMiniController=nil;
    self.nfbEntryApp=nil;self.active=NO;[self.nfbMiniTimer invalidate];self.nfbMiniTimer=nil;
    [self.nfbDeck removeFromSuperview];self.nfbDeck=nil;
    for (UIView *v in self.nfbMiniGeometry.keyEnumerator.allObjects) [self nfbRestoreMini:v];
    for (UIView *v in self.nfbCreated.allObjects) {
        if (!v.window || [self.nfbExisting containsObject:v] || [NFBMiniBundle(v) isEqual:self.lowerApp] || !NFBCheckedBool(v,@"miniWindowModeEnabled",NO)) continue;
        @try {
            SEL close=NSSelectorFromString(@"closeWindowWithoutTerminatingProcessWithoutAnimation");
            NSMethodSignature *sig=NFBSignature(v,close);
            if (sig.numberOfArguments==2 && !strcmp(sig.methodReturnType,"v")) ((void(*)(id,SEL))objc_msgSend)(v,close);
        } @catch (__unused NSException *e) {}
    }
    self.nfbExisting=nil;self.nfbCandidate=nil;self.nfbPreviousShrunk=NO;
    self.nfbCreated=nil;self.nfbMiniGeometry=nil;self.nfbSlots=nil;self.lowerApp=nil;self.nfbWanted=nil;
    self.nfbDeckDeadline=0;self.nfbMiniNext=0;self.nfbArrivalOrder=nil;self.nfbDeckMiss=0;
    NFBInvalidateWindowState();[self.host setNeedsRefresh];
}
- (void)nfbBackdrop:(UIView *)win {
    UIView *parent=win.superview;UIWindow *host=win.window;
    if (!host || !parent || host.windowScene!=self.host.nfbOverlayWindow.windowScene) return;
    UIView *black=self.nfbBackdrop;
    if (!black) { black=[UIView new];black.backgroundColor=UIColor.blackColor;black.userInteractionEnabled=NO;black.accessibilityElementsHidden=YES;self.nfbBackdrop=black; }
    // Same backing plane as movie mode, below the lowest Open window.
    CGRect rect=host.bounds;
    CGRect backdrop=[parent convertRect:rect fromView:host];
    if (!CGRectEqualToRect(black.frame,backdrop)) black.frame=backdrop;
    // If the system status area is transparent, supply black under the
    // original glyphs using the wallpaper layer, never an upper overlay.
    CGFloat safe=MAX(self.host.nfbOverlayWindow.safeAreaInsets.top,host.safeAreaInsets.top);
    UIWindow *wall=nil;
    if (safe>0 && safe<rect.size.height/3) for (UIWindow *candidate in host.windowScene.windows) {
        if (!candidate.hidden && !candidate.userInteractionEnabled && candidate.windowLevel<UIWindowLevelNormal &&
            CGSizeEqualToSize(candidate.bounds.size,rect.size) && [NSStringFromClass(candidate.class) isEqual:@"_SBWallpaperSecureWindow"]) { wall=candidate;break; }
    }
    if (!wall || self.nfbStatus.superview!=wall) { [self.nfbStatus removeFromSuperview];self.nfbStatus=nil; }
    if (wall) {
        if (!self.nfbStatus) {
            UIView *band=[UIView new];band.backgroundColor=UIColor.blackColor;band.userInteractionEnabled=NO;band.accessibilityElementsHidden=YES;
            [wall addSubview:band];self.nfbStatus=band;
            NFBDebugLog(@"mini: status black height=%.2f",safe);
        }
        rect.size.height=safe;
        CGRect status=CGRectIntersection(wall.bounds,[wall convertRect:rect fromWindow:host]);
        if (!CGRectIsEmpty(status) && !CGRectEqualToRect(self.nfbStatus.frame,status)) self.nfbStatus.frame=status;
    }
    for (UIView *child in parent.subviews) {
        if (child==black) break;
        if ([child isKindOfClass:NFBTrollFloatingWindowClass()]) { [parent insertSubview:black belowSubview:child];break; }
    }
}
// A rollback ticket belongs to one user operation and one lower window.
// Only the window intentionally evicted by this controller can be reopened.
- (void)nfbForgetEviction {
    self.evictedApp=nil;self.evictedPosition=nil;self.rollbackPhase=0;
    self.rollbackLower=nil;self.rollbackScene=nil;self.rollbackUntil=0;
}
- (void)nfbBeginRollback {
    if (!self.evictedApp.length) return;
    self.rollbackPhase=1;self.rollbackUntil=CACurrentMediaTime()+3.5;
    self.nfbMiniNext=CACurrentMediaTime()+.25;
    NFBDebugLog(@"mini: rollback waiting %@",self.evictedApp);
}
- (BOOL)nfbRestoreEviction:(NFBOpenWindowObservation *)obs lower:(UIView *)main now:(CFTimeInterval)now {
    if (!self.rollbackPhase) return NO;
    NSString *app=self.evictedApp;
    UIWindowScene *scene=self.host.nfbOverlayWindow.windowScene;
    UIView *small=NFBMiniFindWindow(obs.miniWindows,app,scene);
    UIView *large=NFBMiniFindWindow(obs.windows,app,scene);
    NSString *focus=NFBMiniBundle(obs.portrait);
    BOOL conflict=(focus.length && ![focus isEqual:self.lowerApp] && ![focus isEqual:app]);
    if (!NFBRecoveryAllowed(scene && scene==self.rollbackScene,self.rollbackEpoch==NFBSplitCoordinator.shared.operationEpoch,(int)self.nfbSlots.count,conflict) ||
        !app.length || !self.rollbackLower ||
        (main && main!=self.rollbackLower) || self.nfbDragging ||
        [self.host nfbIsClosing:app] ||
        [self.nfbSlots containsObject:app]) {
        NFBDebugLog(@"mini: rollback cancelled %@",app);[self nfbForgetEviction];return NO;
    }
    if (small && main && !large && !NFBCheckedBool(small,@"isClosingWithKeepAliveAnimation",YES)) {
        NSNumber *position=NFBMiniFreeSlot(self.nfbPositions.allValues,self.evictedPosition);
        if (position) {
            self.nfbSlots=NFBMiniPlace(self.nfbSlots,nil,app);
            self.nfbPositions[app]=position;[self.nfbArrivalOrder removeObject:app];[self.nfbArrivalOrder insertObject:app atIndex:0];
            [self.nfbCreated addObject:small];
            NFBDebugLog(@"mini: rollback restored %@ slot=%@",app,position);
            [self nfbForgetEviction];[self.host setNeedsRefresh];return NO;
        }
    }
    if (now>=self.rollbackUntil) {
        // Only dispose of a replacement created by this rollback, never a user window.
        if (self.rollbackPhase>=2 && large && main && large!=main && [focus isEqual:app] && ![self.nfbExisting containsObject:large]) {
            SEL close=NSSelectorFromString(@"closeWindowWithoutTerminatingProcessWithoutAnimation");
            NSMethodSignature *sig=NFBSignature(large,close);
            if (sig.numberOfArguments==2 && !strcmp(sig.methodReturnType,"v")) ((void(*)(id,SEL))objc_msgSend)(large,close);
            NFBInvalidateWindowState();[self nfbForgetEviction];[self.host showOpenNotice:@"小窗恢复失败，保留原下窗"];return YES;
        }
        NFBDebugLog(@"mini: rollback expired %@ phase=%lu",app,(unsigned long)self.rollbackPhase);
        [self nfbForgetEviction];[self.host showOpenNotice:@"未能恢复原小窗，已停止重试"];return NO;
    }
    if (!main || NFBKeyboardVisible() || !obs.sceneAvailable || !obs.classAvailable) return YES;
    if (large && self.rollbackPhase==2 && large!=main && large.bounds.size.width>80 && large.bounds.size.height>100) {
        self.rollbackPhase=3;
        if (!NFBSetMiniMode(large,YES)) self.rollbackUntil=now+.5;
        return YES;
    }
    if (self.rollbackPhase==1 && !large && !small && obs.portrait==main) {
        NFBInvalidateWindowState();NFBWindowState *state=NFBCurrentWindowState();
        if ([state.frontApp isEqual:app] || ![NFBReadSwitcherApps() containsObject:app]) {
            [self nfbForgetEviction];return NO;
        }
        self.rollbackPhase=2;self.nfbMiniNext=now+.35;
        if (!NFBOpenTrollApp(app)) { [self nfbForgetEviction];[self.host showOpenNotice:@"Open 未接受恢复小窗请求"];return NO; }
        NFBDebugLog(@"mini: rollback submitted %@",app);
    }
    return YES;
}
- (BOOL)nfbEvictOldest:(NFBOpenWindowObservation *)obs {
    if (self.nfbSlots.count<3) return YES;
    NSString *app=self.nfbArrivalOrder.firstObject;
    if (!app || ![self.nfbSlots containsObject:app]) return NO;
    UIView *v=NFBMiniFindWindow(obs.miniWindows,app,self.host.nfbOverlayWindow.windowScene);
    if (!v || ![self.nfbCreated containsObject:v] || [self.nfbExisting containsObject:v]) return NO;
    SEL sel=NSSelectorFromString(@"closeWindowWithoutTerminatingProcessWithoutAnimation");
    NSMethodSignature *sig=NFBSignature(v,sel);
    if (sig.numberOfArguments!=2 || strcmp(sig.methodReturnType,"v")) return NO;
    @try {
        [self nfbRestoreMini:v];((void(*)(id,SEL))objc_msgSend)(v,sel);
        self.evictedApp=app;self.evictedPosition=self.nfbPositions[app];
        self.rollbackLower=NFBMiniFindWindow(obs.windows,self.lowerApp,self.host.nfbOverlayWindow.windowScene);
        self.rollbackScene=self.host.nfbOverlayWindow.windowScene;self.rollbackEpoch=NFBSplitCoordinator.shared.operationEpoch;
        [self.nfbCreated removeObject:v];[self.nfbArrivalOrder removeObject:app];
        self.nfbSlots=NFBMiniExchangeOrRemove(self.nfbSlots,app,nil);[self nfbSyncSlots:nil];
        NFBDebugLog(@"mini: evict %@",app);return YES;
    } @catch (__unused NSException *ex) { return NO; }
}
- (void)nfbMiniTap:(UIButton *)sender {
    if (sender.superview==self.nfbDeck) [self nfbSelectApp:sender.accessibilityIdentifier];
}
- (BOOL)nfbOpenApp:(NSString *)app sourceIcon:(UIImageView *)source {
    if (self.rollbackPhase || self.nfbEntryApp || self.nfbDragging || !self.active || !self.host.nfbCanUseMinis || [self.host isLocked] || self.nfbWanted ||
        NFBSplitCoordinator.shared.movieActive || NFBDesktopSplitActive()) return NO;
    if ((!app.length || NFBIsSystemDesktop(app) || [self.host nfbIsClosing:app] || [self.lowerApp isEqual:app])) return NO;
    NFBInvalidateWindowState();NFBOpenWindowObservation *obs=NFBCaptureOpenWindows();UIWindowScene *scene=self.host.nfbOverlayWindow.windowScene;
    UIView *large=NFBMiniFindWindow(obs.windows,self.lowerApp,scene);
    if (!scene || !obs.sceneAvailable || !obs.classAvailable || obs.landscapeWindows.count ||
        (self.lowerApp.length && !large) || obs.portrait!=large) return NO;
    UIView *small=app?NFBMiniFindWindow(obs.miniWindows,app,scene):nil;
    BOOL slot=app && [self.nfbSlots containsObject:app];
    if (slot && !small) return NO;
    if (![self.host acceptGestureForKey:@"miniGesture"]) return NO;
    [self nfbForgetEviction];
    [NFBSplitCoordinator.shared beginUserWindowOperation];
    if (large && !slot && ![self nfbEvictOldest:obs]) { [self.host showOpenNotice:@"无法安全移出最早的小窗"];return NO; }
    [self nfbEndMotion];
    self.nfbRequestStart=CACurrentMediaTime();
    self.nfbWanted=app;self.nfbDeckDeadline=self.nfbRequestStart+3.5;
    if (slot && large && small) [self nfbAnimatePair:large mini:small];
    else if (!slot && source) [self nfbAnimateRail:source large:large observation:obs];
    self.nfbCandidate=nil;self.nfbDeck.hidden=YES;self.nfbMiniNext=CACurrentMediaTime()+.035;
    [self.edgeGuard restore];
    BOOL ok=!large || NFBSetMiniMode(large,YES);
    if (ok && small) {
        // No intermediate move to Open's corner before expansion.
        ok=NFBSetMiniMode(small,NO);
    }
    else if (ok && app) {
        BOOL front=!NFBCurrentWindowState().home && [NFBCurrentWindowState().frontApp isEqual:app];
        ok=front?NFBSplitTrollFrontmostApp():NFBOpenTrollApp(app);
    }
    if (ok) [self nfbProbeApp:app token:self.nfbMotionToken start:CACurrentMediaTime() afterMS:0];else [self nfbEndMotion];
    NFBDebugLog(@"mini: request %@ -> %@ accepted=%d",self.lowerApp,app,ok);
    if (!ok) {
        if (large && NFBCheckedBool(large,@"miniWindowModeEnabled",NO)) NFBSetMiniMode(large,NO);
        self.nfbWanted=nil;self.nfbDeckDeadline=0;[self nfbBeginRollback];[self.host showOpenNotice:@"Open 未接受切换"]; }
    return ok;
}
- (void)nfbSelectApp:(NSString *)app { [self nfbOpenApp:app sourceIcon:nil]; }
- (void)nfbCloseVacant { [self nfbStop]; }
- (void)nfbStartWithWindow:(UIView *)target {
    NSString *main=NFBMiniBundle(target);
    if (!main.length || !target.window) return;
    NFBInvalidateWindowState();
    NFBWindowState *entry=NFBCurrentWindowState();
    NSString *front=entry.frontApp;
    if (NFBMiniFrontEligible(entry.home,front,main) && ![self.host nfbIsClosing:front]) {
        self.nfbEntryApp=front;self.nfbEntryDeadline=CACurrentMediaTime()+3.5;
        self.nfbSent=NO;self.nfbEntryShrunk=NO;self.nfbRecover=NO;
        self.nfbEpoch=NFBSplitCoordinator.shared.operationEpoch;
    }
    NFBDebugLog(@"mini: entry home=%d front=%@ lower=%@",entry.home,front,main);
    NSArray *slots=@[];self.nfbArrivalOrder=[NSMutableOrderedSet orderedSet];
    self.nfbExit=[UIButton buttonWithType:UIButtonTypeSystem];self.nfbExit.hidden=YES;
    [self.nfbExit setImage:[UIImage systemImageNamed:@"rectangle.stack.fill"] forState:UIControlStateNormal];
    self.nfbExit.backgroundColor=UIColor.secondarySystemBackgroundColor;self.nfbExit.layer.cornerRadius=12;
    self.nfbExit.accessibilityLabel=@"退出三小窗";
    [self.nfbExit addTarget:self action:@selector(nfbCloseVacant) forControlEvents:UIControlEventTouchUpInside];
    [self.host.nfbOverlayWindow addSubview:self.nfbExit];[self nfbBackdrop:target];
    self.nfbExisting=[NSHashTable weakObjectsHashTable];
    for (UIView *existing in NFBCaptureOpenWindows().miniWindows) [self.nfbExisting addObject:existing];
    self.nfbBottom=CGRectGetMinY(NFBWindowFrameInView(target,self.host.nfbOverlayWindow.rootViewController.view))-5;
    self.nfbPositions=[NSMutableDictionary dictionary];NFBInstallMiniGestures(target);
    self.edgeGuard=[NFBMiniEdgeGuard new];
    self.lowerApp=main;self.nfbSlots=slots;NFBActiveMiniController=self;self.active=YES;NFBSetMiniSwipeBlocked(YES);
    self.nfbCreated=[NSHashTable weakObjectsHashTable];self.nfbMiniGeometry=[NSMapTable weakToStrongObjectsMapTable];
    self.nfbDeck=[NFBMiniHitLayer new];self.nfbDeck.backgroundColor=UIColor.clearColor;
    [self.host.nfbOverlayWindow.rootViewController.view addSubview:self.nfbDeck];
    __weak typeof(self) weakSelf=self;
    self.nfbMiniTimer=[NSTimer scheduledTimerWithTimeInterval:.2 repeats:YES block:^(NSTimer *timer){
        if (!weakSelf) { [timer invalidate];return; }
        @try { [weakSelf nfbTick]; } @catch (NSException *exception) { NFBErrorLog(@"mini: %@",exception.name);[weakSelf nfbStop]; }
    }];
    [self nfbBindLower:target];
    NFBDebugLog(@"mini: start main=%@ slots=%@",main,slots);
}
- (BOOL)nfbStageFront:(NFBOpenWindowObservation *)obs lower:(UIView *)main now:(CFTimeInterval)now {
    NSString *app=self.nfbEntryApp;
    if (!app) return NO;
    UIWindowScene *scene=self.host.nfbOverlayWindow.windowScene;
    UIView *mini=NFBMiniFindWindow(obs.miniWindows,app,scene);
    UIView *open=NFBMiniFindWindow(obs.windows,app,scene);
    NSString *other=NFBMiniBundle(obs.portrait);
    if (self.nfbEpoch!=NFBSplitCoordinator.shared.operationEpoch ||
        (other.length && ![other isEqual:self.lowerApp] && ![other isEqual:app])) {
        self.nfbEntryApp=nil;NFBDebugLog(@"mini: cancelled focus=%@",other);return NO;
    }
    if (mini && main) {
        if (self.nfbSent && ![self.nfbExisting containsObject:mini]) [self.nfbCreated addObject:mini];
        self.nfbSlots=NFBMiniPlace(self.nfbSlots,nil,app);[self.nfbArrivalOrder addObject:app];[self nfbSyncSlots:nil];
        self.nfbEntryApp=nil;NFBInvalidateWindowState();[self.host setNeedsRefresh];
        NFBDebugLog(@"mini: parked %@ slot=%@ lower=%@",app,self.nfbPositions[app],self.lowerApp);return NO;
    }
    if (now>=self.nfbEntryDeadline) {
        self.nfbEntryApp=nil;NFBDebugLog(@"mini: timeout %@ main=%d",app,main!=nil);
        if (open || !main) [self nfbStop];
        [self.host showOpenNotice:@"Open 未确认全屏应用收纳，请检查窗口数量限制"];return YES;
    }
    if (!self.nfbSent) {
        NFBInvalidateWindowState();NFBWindowState *fresh=NFBCurrentWindowState();
        if (!main || open || fresh.home || ![fresh.frontApp isEqual:app] || NFBKeyboardVisible()) { self.nfbEntryApp=nil;return NO; }
        self.nfbSent=YES;BOOL ok=NFBSplitTrollFrontmostApp();
        NFBDebugLog(@"mini: split %@ accepted=%d",app,ok);
        if (!ok) { self.nfbEntryApp=nil;[self.host showOpenNotice:@"Open 未接受全屏转小窗"]; }
        self.nfbMiniNext=now+.35;return YES;
    }
    if (open && !self.nfbEntryShrunk && open!=main && open.bounds.size.width>80 && open.bounds.size.height>100) {
        self.nfbEntryShrunk=NFBSetMiniMode(open,YES);
        NFBDebugLog(@"mini: shrink %@ submitted=%d",app,self.nfbEntryShrunk);
        self.nfbMiniNext=now+.25;return YES;
    }
    if (mini && !main && !self.nfbRecover) {
        UIView *previous=NFBMiniFindWindow(obs.miniWindows,self.lowerApp,scene);
        if (previous) { self.nfbRecover=YES;NFBSetMiniMode(previous,NO); }
    }
    return YES;
}
- (void)nfbTick {
    if (!self.active) return;
    if (!self.host.nfbCanUseMinis || [self.host isLocked] || NFBSplitCoordinator.shared.movieActive || NFBDesktopSplitActive()) { [self nfbStop];return; }
    CFTimeInterval now=CACurrentMediaTime();if (now<self.nfbMiniNext) return;
    // Drag callbacks own geometry. A full tree walk cannot help until release.
    UIPanGestureRecognizer *drag=self.nfbPan;
    if (self.nfbDragging && drag && (drag.state==UIGestureRecognizerStateBegan || drag.state==UIGestureRecognizerStateChanged)) return;
    BOOL passive=!self.nfbWanted && !self.nfbEntryApp && !self.rollbackPhase && !self.nfbDragging && !self.nfbCandidate && !self.nfbDeckMiss;
    NFBOpenWindowObservation *obs=passive ? NFBPassiveMiniObservation() : NFBCaptureOpenWindows();
    UIWindowScene *scene=self.host.nfbOverlayWindow.windowScene;
    UIView *main=NFBMiniFindWindow(obs.windows,self.lowerApp,scene);
    if (!scene || obs.landscapeWindows.count) { [self nfbStop];return; }
    if (!obs.classAvailable || !obs.sceneAvailable) {
        if (self.rollbackPhase && now>=self.rollbackUntil) [self nfbForgetEviction];
        return;
    }
    if (main && !self.nfbWanted && !self.nfbCandidate) [self nfbBindLower:main];
    if (self.nfbWanted && obs.portrait && [NFBMiniBundle(obs.portrait) isEqual:self.nfbWanted]) [self.edgeGuard protect:obs.portrait];
    if ([self nfbRestoreEviction:obs lower:main now:now]) return;
    if ([self nfbStageFront:obs lower:main now:now]) return;
    if ([self nfbDragBusy:obs scene:scene now:now]) return;
    UIView *actual=obs.portrait;
    NSString *focus=NFBMiniBundle(actual);
    if (actual.window.windowScene!=scene || NFBCheckedBool(actual,@"isTransitioningFromMiniMode",YES) || NFBCheckedBool(actual,@"miniWindowModeEnabled",YES)) focus=nil;
    UIView *oldMini=NFBMiniFindWindow(obs.miniWindows,self.lowerApp,scene);
    if (focus.length && ![focus isEqual:self.lowerApp] &&
        (!self.nfbWanted || [focus isEqual:self.nfbWanted] || now>=self.nfbDeckDeadline)) {
        if (self.nfbCandidate!=actual) { self.nfbCandidate=actual;self.nfbCandidateSince=now;return; }
        BOOL pair=self.nfbWanted && oldMini && [self.nfbSlots containsObject:focus] &&
            [self.nfbWanted isEqual:focus] && [focus isEqual:NFBTrollVisibleApp()] && self.nfbRequestStart>0;
        if (!NFBMiniReady(now-self.nfbCandidateSince,pair,now-self.nfbRequestStart)) return;
        if (main && main!=actual && !self.nfbPreviousShrunk) {
            self.nfbPreviousShrunk=YES;
            if (([self.nfbSlots containsObject:focus] || [self nfbEvictOldest:obs]) && NFBSetMiniMode(main,YES)) { self.nfbMiniNext=now+.4;return; }
        }
        if (self.nfbWanted && self.lowerApp.length && !oldMini && now<self.nfbDeckDeadline) return;
        if (oldMini && self.nfbSlots.count==3 && ![self.nfbSlots containsObject:focus] && ![self nfbEvictOldest:obs]) oldMini=nil;
        [self nfbForgetEviction];
        [self.nfbArrivalOrder removeObject:focus];
        if (oldMini) { [self.nfbCreated addObject:oldMini];[self.nfbArrivalOrder addObject:self.lowerApp]; }
        self.nfbSlots=NFBMiniPlace(self.nfbSlots,focus,oldMini?self.lowerApp:nil);
        [self nfbSyncSlots:focus];
        [self.nfbMiniGeometry removeObjectForKey:actual];self.lowerApp=focus;main=actual;
        self.nfbDeckMiss=0;[self nfbBindLower:actual];
        self.nfbWanted=nil;self.nfbDeckDeadline=0;self.nfbPreviousShrunk=NO;self.nfbCandidate=nil;
        NFBInvalidateWindowState();NFBRearmMiniPlacement(actual,focus);[self.host setNeedsRefresh];
        CFTimeInterval elapsed=self.nfbRequestStart>0?now-self.nfbRequestStart:0;
        NFBDebugLog(@"mini: commit %@ count=%lu pair=%d motion=%d ms=%.0f",focus,(unsigned long)self.nfbSlots.count,pair,self.nfbAnimationCover!=nil,elapsed*1000);
        if (self.nfbAnimationCover) { self.nfbUp=oldMini;self.nfbDown=actual; }
        self.nfbRequestStart=0;
    } else self.nfbCandidate=nil;
    if (!self.nfbWanted && self.evictedApp && !self.rollbackPhase && main) [self nfbBeginRollback];
    if (self.nfbWanted) {
        if (now<self.nfbDeckDeadline) return;
        if (!main && oldMini) NFBSetMiniMode(oldMini,NO);
        self.nfbWanted=nil;self.nfbPreviousShrunk=NO;self.nfbDeckDeadline=0;self.nfbMiniNext=now+.4;
        [self nfbBeginRollback];[self.host showOpenNotice:@"未确认切换，已尝试恢复原窗口"];return;
    }
    if (!main && self.lowerApp.length && [self nfbHoldLoss:obs now:now]) return;
    if (main && self.nfbDeckMiss) {
        NFBDebugLog(@"mini116: returned app=%@ root=%p elapsed=%.3f",self.lowerApp,main,now-self.nfbDeckMiss);
        if (self.lossAttempted && self.lowerIdentity==main) NFBRearmMiniPlacement(main,self.lowerApp);
    }
    self.nfbDeckMiss=0;
    UIView *anchor=main;
    for (NSString *app in self.nfbSlots) if (!anchor) anchor=NFBMiniFindWindow(obs.miniWindows,app,scene);
    if (!anchor) { [self nfbStop];return; }
    [self nfbBackdrop:anchor];
    if (self.nfbExit.hidden!=(main!=nil)) self.nfbExit.hidden=main!=nil;
    if (!main) {
        CGRect exitFrame=CGRectMake(self.host.nfbOverlayWindow.bounds.size.width/2-22,self.nfbBottom+18,44,44);
        if (!CGRectEqualToRect(self.nfbExit.frame,exitFrame)) self.nfbExit.frame=exitFrame;
    }
    if (NFBKeyboardVisible() || !self.nfbSlots.count) { self.nfbDeck.hidden=YES;return; }
    UIView *root=self.host.nfbOverlayWindow.rootViewController.view;
    CGFloat safe=MAX(root.safeAreaInsets.top,self.host.nfbOverlayWindow.safeAreaInsets.top);
    CGFloat top=NFBMiniTop(safe,root.bounds.size.width,root.bounds.size.height,self.host.nfbOverlayWindow.screen.scale);
    CGFloat screen=CGRectGetWidth(root.bounds);
    if (screen<150 || screen>=CGRectGetHeight(root.bounds) || top<=0) { self.nfbDeck.hidden=YES;return; }
    if (main) self.nfbBottom=CGRectGetMinY([main convertRect:main.bounds toView:root])-5;
    if (!CGRectEqualToRect(self.nfbDeck.frame,root.bounds)) self.nfbDeck.frame=root.bounds;
    self.nfbDeck.hidden=NO;
    for (UIView *tile in self.nfbDeck.subviews) if (tile.tag>=9901+(NSInteger)self.nfbSlots.count) [tile removeFromSuperview];
    for (NSUInteger slotIndex=0;slotIndex<self.nfbSlots.count;slotIndex++) {
        NSString *app=self.nfbSlots[slotIndex];NSUInteger i=self.nfbPositions[app].unsignedIntegerValue;UIView *v=NFBMiniFindWindow(obs.miniWindows,app,scene);
        UIButton *button=(UIButton *)[self.nfbDeck viewWithTag:9901+slotIndex];
        if (!v) { button.hidden=YES;continue; }
        if (!button) {
            button=[UIButton buttonWithType:UIButtonTypeCustom];button.tag=9901+slotIndex;
            [button addTarget:self action:@selector(nfbMiniTap:) forControlEvents:UIControlEventTouchUpInside];[self.nfbDeck addSubview:button];
        }
        UIView *overlay=NFBCheckedObject(v,@"miniModeOverlayView");
        BOOL usesNativeDrag=NFBMiniHooksInstalled && [overlay isKindOfClass:UIView.class] && overlay.window==v.window && !overlay.hidden && overlay.userInteractionEnabled && overlay.alpha>.01;
        if (button.hidden!=usesNativeDrag) button.hidden=usesNativeDrag;
        if (![button.accessibilityIdentifier isEqual:app]) { button.accessibilityIdentifier=app;button.accessibilityLabel=app; }
        // Work in screen coordinates even if Open's view has a transformed parent.
        CGRect actual=[v convertRect:v.bounds toView:root];
        if (!v.superview || CGRectIsEmpty(actual) || !isfinite(actual.size.width) || !isfinite(actual.size.height) ||
            !isfinite(actual.origin.x) || !isfinite(actual.origin.y) || actual.size.width<10 || actual.size.height<10) { button.hidden=YES;continue; }
        CGFloat dx=NFBMiniLeft(screen,actual.size.width,(unsigned)i)-CGRectGetMinX(actual);
        CGFloat dy=NFBMiniTopDelta(top,CGRectGetMinY(actual));
        NSArray *record=[self.nfbMiniGeometry objectForKey:v];
        if (fabs(dx)>.01 || fabs(dy)>.01) {
            CGPoint origin=[root convertPoint:CGPointZero toView:v.superview];
            CGPoint shift=[root convertPoint:CGPointMake(dx,dy) toView:v.superview];
            CGPoint center=CGPointMake(v.center.x+shift.x-origin.x,v.center.y+shift.y-origin.y);
            if (!isfinite(center.x) || !isfinite(center.y)) { button.hidden=YES;continue; }
            NSValue *start=(record && [record[2] pointerValue]==(__bridge const void *)v.superview)?record[0]:[NSValue valueWithCGPoint:v.center];
            [UIView performWithoutAnimation:^{ v.center=center; }];
            [self.nfbMiniGeometry setObject:@[start,[NSValue valueWithCGPoint:center],[NSValue valueWithPointer:(__bridge const void *)v.superview]] forKey:v];
            actual=[v convertRect:v.bounds toView:root];
        }
        CGRect hit=CGRectIntersection(actual,CGRectMake(i*screen/3,top,screen/3,MAX(0,MIN(CGRectGetHeight(root.bounds),self.nfbBottom+5)-top)));
        if (CGRectIsEmpty(hit) || CGRectIsNull(hit)) { button.hidden=YES;continue; }
        CGFloat pixel=self.host.nfbOverlayWindow.screen.scale;
        hit=CGRectMake(round(hit.origin.x*pixel)/pixel,round(hit.origin.y*pixel)/pixel,
                       round(hit.size.width*pixel)/pixel,round(hit.size.height*pixel)/pixel);
        CGRect priorHit=button.frame;
        if (fabs(priorHit.origin.x-hit.origin.x)>.25 || fabs(priorHit.origin.y-hit.origin.y)>.25 ||
            fabs(priorHit.size.width-hit.size.width)>.25 || fabs(priorHit.size.height-hit.size.height)>.25) {
            button.frame=hit;
            NFBDebugLog(@"mini: slot=%lu app=%@ drag=%d safe=%.2f top=%.2f native=%@",(unsigned long)i,app,usesNativeDrag,safe,top,NSStringFromCGRect(actual));
        }
    }
}
@end
