#import "NFBVirtualDisplayController.h"
#import "NFBVirtualRule.h"
#import "NFBWindowState.h"
#import "NFBInterfaces.h"
#import "NFBPrivate.h"
#import "NFBKeyboard.h"
#import "NFBDebugLog.h"
#import "NFBSystemDesktop.h"
#import <QuartzCore/QuartzCore.h>
#import <notify.h>

// Observe only; the preference describes an exclusion list, not live scene state.
static __weak UIView *tracked;
static NSString *bundle, *previous;
static NSUInteger sequence;
static CFTimeInterval departed;
static BOOL previousKeyboard;
static NSString *NFBReadRule(NSString *app,CFStringRef key) {
    id value=CFBridgingRelease(CFPreferencesCopyAppValue(key,CFSTR("com.charlieleung.trollopenjbprefs")));
    return NFBExclusionLabel(value,app);
}
static NSString *NFBVirtualGeometry(UIView *view) {
    SEL selector=NSSelectorFromString(@"fixedVirtualSceneFrame");
    NSMethodSignature *sig=NFBSignature(view,selector);
    if (!sig || sig.numberOfArguments!=2 || strcmp(sig.methodReturnType,@encode(CGRect))) return @"unknown";
    CGRect rect=CGRectNull;
    NSInvocation *call=[NSInvocation invocationWithMethodSignature:sig];call.selector=selector;
    [call invokeWithTarget:view];[call getReturnValue:&rect];
    return CGRectIsEmpty(rect) || CGRectIsInfinite(rect) ? @"unknown" : NSStringFromCGRect(rect);
}
static void NFBVirtualSample(UIView *view,NSString *app,NSString *phase,BOOL keyboard) {
    if (!view.window || !app.length || ![NFBCheckedObject(view,@"bundleID") isEqual:app]) return;
    CGRect frame=[view convertRect:view.bounds toView:view.window];
    NFBDebugLog(@"virtual117: id=%lu phase=%@ app=%@ view=%p keyboard=%d virtualExcluded=%@ ratioExcluded=%@ frame=%@ host=%@ virtualFrame=%@",(unsigned long)sequence,phase,app,view,keyboard,
        NFBReadRule(app,CFSTR("TOJBFloatingDisableForceDisplayConfigurationApplications")),
        NFBReadRule(app,CFSTR("TOJBFloatingDisableRatioAdjustApplications")),NSStringFromCGRect(frame),NSStringFromCGSize(view.window.bounds.size),NFBVirtualGeometry(view));
}
void NFBVirtualReset(void) {
    ++sequence;tracked=nil;bundle=nil;previous=nil;departed=0;previousKeyboard=NO;
}
void NFBVirtualObserve(NFBWindowState *state,BOOL allowed,NSString *event) {
    if (!NSThread.isMainThread) return;
    if (!allowed || !NFBDebugLoggingEnabled()) { if (bundle || previous) NFBVirtualReset();return; }
    @try {
        static dispatch_once_t once;
        static int prefsToken;
        dispatch_once(&once,^{
            notify_register_dispatch("com.charlieleung.trollopenjbprefs-updated",&prefsToken,dispatch_get_main_queue(),^(__unused int t){
                if (tracked && NFBDebugLoggingEnabled() && !NFBCheckedBool(NFBSingleton(@"SBLockScreenManager"),@"isUILocked",YES))
                    NFBVirtualObserve(NFBCurrentWindowState(),YES,@"open-prefs-notice");
            });
        });
        NSString *app=state.floatingApp;UIView *v=state.floatingWindow;
        BOOL valid=v.window && !state.mini && !v.hidden && v.alpha>.01 && app.length && !NFBIsSystemDesktop(app) && !NFBCheckedBool(v,@"isClosingWithKeepAliveAnimation",NO);
        CFTimeInterval now=CACurrentMediaTime();
        if (previous && now-departed>3) previous=nil;
        if (!valid) {
            if (bundle) { previous=bundle;departed=now;bundle=nil;tracked=nil;++sequence; }
            if (previous && [previous isEqual:state.frontApp] && state.fullscreen) {
                NFBDebugLog(@"virtual117: phase=front-observed app=%@ elapsed=%.3f",previous,now-departed);previous=nil;
            }
            return;
        }
        previous=nil;
        BOOL keyboard=NFBKeyboardVisible();
        BOOL fresh=tracked!=v || ![app isEqual:bundle];
        if (!fresh && !event && previousKeyboard==keyboard) return;
        tracked=v;bundle=[app copy];previousKeyboard=keyboard;
        NSString *phase=event ?: (fresh ? @"split" : (keyboard ? @"keyboard-up" : @"keyboard-down"));
        NSUInteger token=++sequence;
        NFBVirtualSample(v,app,phase,keyboard);
        __weak UIView *bound=v;
        for (NSNumber *ms in @[@350,@950]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,ms.longLongValue*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if (sequence!=token || !NFBDebugLoggingEnabled() || !bound || tracked!=bound) return;
                @try {
                    if (NFBCheckedBool(NFBSingleton(@"SBLockScreenManager"),@"isUILocked",YES)) return;
                    NFBWindowState *live=NFBCurrentWindowState();
                    if (live.floatingWindow!=bound || live.mini || ![live.floatingApp isEqual:app] || NFBKeyboardVisible()!=keyboard) return;
                    NFBVirtualSample(bound,app,[NSString stringWithFormat:@"%@+%@",phase,ms],keyboard);
                } @catch (__unused NSException *error) {}
            });
        }
    } @catch (__unused NSException *error) { NFBVirtualReset(); }
}
