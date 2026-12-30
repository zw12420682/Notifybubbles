#import "NFBMovieTrace.h"
#import "NFBMovieInternal.h"
#import "NFBDesktopHost.h"
#import "NFBDebugLog.h"
#import "NFBKeyboard.h"
#import "NFBSplitCoordinator.h"
#import "NFBWindowLease.h"

// No event injection, secondary hit testing or retained app views.
static __weak UIView *upper,*prior,*content;
static NSUInteger generation;
static NSString *lastState;
static CFTimeInterval lastSample,lastHit[4];
static BOOL tracing;
static NSString *NFBTraceClass(id obj) { return obj ? NSStringFromClass([obj class]) : @"none"; }
static UIView *NFBContentCandidate(UIView *view) {
    NSMutableArray *q=[NSMutableArray arrayWithObject:view];
    UIView *fallback=nil;
    for (NSUInteger i=0;i<q.count && i<48;i++) {
        UIView *v=q[i];NSString *name=NFBTraceClass(v);
        if ([name containsString:@"SceneLayerHost"] || [name containsString:@"ContextHost"]) return v;
        if ([name containsString:@"ScenePresentation"] || [name containsString:@"RemoteView"] || [name containsString:@"SceneView"]) { fallback=v;continue; }
        for (UIView *child in v.subviews) { if (q.count>=48) break;[q addObject:child]; }
    }
    return fallback;
}
static UIView *NFBBlockedAncestor(UIView *v) {
    for (NSUInteger depth=0;v && depth<24;depth++,v=v.superview)
        if (!v.userInteractionEnabled || v.hidden || v.alpha<.01) return v;
    return nil;
}
void NFBTraceMovieState(NSArray<UIView *> *roots) {
    if (!NSThread.isMainThread) return;
    @try {
        if (!NFBDebugLoggingEnabled()) { upper=nil;prior=nil;content=nil;lastState=nil;return; }
        UIView *v=NFBMovieState()->active && roots.count==1 ? roots.firstObject : nil;
        if (v!=upper || generation!=NFBMovieState()->generation) {
            if (upper && upper!=v) prior=upper;
            upper=v;content=nil;lastState=nil;generation=NFBMovieState()->generation;
            lastSample=0;memset(lastHit,0,sizeof(lastHit));
            NFBDebugLog(@"movie115: lifecycle gen=%lu upper=%p prior=%p attached=%d roots=%lu",(unsigned long)generation,v,prior,prior.window!=nil,(unsigned long)roots.count);
        }
        if (!v.window) return;
        UIWindow *host=v.window;UIWindow *key=nil;
        if ([NSStringFromClass(host.class) isEqual:@"TOJBFloatingHostWindow"]) NFBTraceEnsureHost(host);
        for (UIWindow *window in host.windowScene.windows) if (window.isKeyWindow) { key=window;break; }
        CFTimeInterval now=CACurrentMediaTime();
        if (now-lastSample>1 || (content && ![content isDescendantOfView:v])) { content=NFBContentCandidate(v);lastSample=now; }
        UIView *inner=content,*blocker=NFBBlockedAncestor(inner);
        CGRect box=[v convertRect:v.bounds toView:host];
        NSString *state=[NSString stringWithFormat:@"host=%p level=%.1f key=%@/%p parked=%d lease=%lu keyboard=%d box=%@ candidate=%@/%p blocker=%@/%p oldAttached=%d scene=%p",host,host.windowLevel,NFBTraceClass(key),key,NFBMovieDesktopParked(),(unsigned long)NFBSplitCoordinator.shared.windowLease.sessionIdentifier,NFBKeyboardVisible(),NSStringFromCGRect(CGRectIntegral(box)),NFBTraceClass(inner),inner,NFBTraceClass(blocker),blocker,prior.window!=nil,host.windowScene];
        if (![lastState isEqual:state]) { lastState=state;NFBDebugLog(@"movie115: state gen=%lu root=%p %@",(unsigned long)generation,v,state); }
    } @catch (__unused NSException *exception) { upper=nil;content=nil;lastState=nil; }
}
void NFBTraceMovieHit(UIWindow *window,CGPoint point,UIEvent *event,UIView *hit,NFBTraceRoute route) {
    if (!NSThread.isMainThread || tracing || !NFBDebugLoggingEnabled() || !upper || !event || (NSUInteger)route>=4) return;
    tracing=YES;
    @try {
        UIView *v=upper;UIWindow *host=v.window;
        if (!host || !window || window.windowScene!=host.windowScene || !NFBMovieState()->active || generation!=NFBMovieState()->generation || event.type!=UIEventTypeTouches) return;
        CGPoint local=[v convertPoint:point fromView:window];
        if (!CGRectContainsPoint(v.bounds,local)) return;
        CFTimeInterval now=CACurrentMediaTime();if (now-lastHit[route]<.12) return;lastHit[route]=now;
        BOOL inside=hit && (hit==v || [hit isDescendantOfView:v]);
        UIView *inner=content;
        if (inner && ![inner isDescendantOfView:v]) inner=nil;
        NSString *path=@"none";
        if (inside) {
            NSMutableArray *names=[NSMutableArray array];
            for (UIView *p=hit;p && names.count<8;p=p.superview) { [names addObject:NFBTraceClass(p)];if (p==v) break; }
            path=[names componentsJoinedByString:@"/"];
        }
        NFBDebugLog(@"movie115: hit gen=%lu via=%@ root=%p window=%@ level=%.1f key=%d local=%.2f,%.2f result=%@/%p inside=%d chain=%@ inner=%@ innerContains=%d blocker=%@",(unsigned long)generation,(@[@"overlay",@"desktop",@"leased",@"native"])[route],v,NFBTraceClass(window),window.windowLevel,window.isKeyWindow,local.x/v.bounds.size.width,local.y/v.bounds.size.height,NFBTraceClass(hit),hit,inside,path,NFBTraceClass(inner),inner && CGRectContainsPoint(inner.bounds,[inner convertPoint:local fromView:v]),NFBTraceClass(NFBBlockedAncestor(inner ?: v)));
    } @catch (__unused NSException *exception) {} @finally { tracing=NO; }
}
