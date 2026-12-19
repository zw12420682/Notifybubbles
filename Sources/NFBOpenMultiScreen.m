#import "NFBOpenMultiScreen.h"
#import "NFBInterfaces.h"
#import "NFBDebugLog.h"
#import "NFBPrivate.h"
static BOOL NFBMultiRequestPending, NFBMultiKnownEnabled;
static NSUInteger NFBMultiRequestToken, NFBPauseEpoch;
static BOOL NFBPauseLast;
BOOL NFBMultiPaused(void) {
    BOOL paused=NFBMultiRequestPending || NFBMultiKnownEnabled;
    if (paused!=NFBPauseLast) { NFBPauseLast=paused; ++NFBPauseEpoch; }
    return paused;
}
NSUInteger NFBMultiPauseEpoch(void) { (void)NFBMultiPaused(); return NFBPauseEpoch; }
static BOOL NFBMultiBridgeCompatible(id bridge) {
    NSMethodSignature *query=NFBSignature(bridge,NSSelectorFromString(@"queryBarGestureCommandState:completion:"));
    NSMethodSignature *toggle=NFBSignature(bridge,NSSelectorFromString(@"toggleMultiScreenMode"));
    return query.numberOfArguments==4 && !strcmp(query.methodReturnType,@encode(void)) &&
        !strcmp([query getArgumentTypeAtIndex:2],@encode(id)) &&
        !strcmp([query getArgumentTypeAtIndex:3],@encode(void (^)(BOOL,BOOL))) &&
        toggle.numberOfArguments==2 && !strcmp(toggle.methodReturnType,@encode(void));
}
static BOOL NFBMultiUnlocked(void) {
    id lock=NFBSingleton(@"SBLockScreenManager");
    return lock && !NFBCheckedBool(lock,@"isUILocked",YES);
}
static void NFBQueryMulti(id bridge, void (^completion)(BOOL,BOOL)) {
    ((void(*)(id,SEL,id,id))objc_msgSend)(bridge,
        NSSelectorFromString(@"queryBarGestureCommandState:completion:"),@"ToggleMultiScreenMode",completion);
}
BOOL NFBOpenMultiScreenEnabled(void) { return NFBMultiKnownEnabled; }
BOOL NFBOpenMultiScreenPending(void) { return NFBMultiRequestPending; }
void NFBEnableOpenMultiScreen(void (^completion)(BOOL,NSString *)) {
    if (!NSThread.isMainThread || !completion) return;
    id bridge=NSClassFromString(@"TOJBBarGestureBridge");
    if (!NFBMultiUnlocked() || !NFBMultiBridgeCompatible(bridge)) {
        completion(NO,@"Open 多屏接口不可用或设备已锁定，未更改设置");return;
    }
    if (NFBMultiRequestPending) { completion(NO,@"正在确认 Open 多屏状态");return; }
    NFBMultiRequestPending=YES; (void)NFBMultiPaused();
    NSUInteger token=++NFBMultiRequestToken;
    __block BOOL finished=NO, responded=NO;
    void (^finish)(BOOL,NSString *)=^(BOOL success,NSString *message){
        if (finished || token!=NFBMultiRequestToken) return;
        finished=YES;NFBMultiRequestPending=NO;(void)NFBMultiPaused();completion(success,message);
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        finish(NO,@"Open 多屏状态确认超时，未继续切换");
    });
    @try {
        NFBQueryMulti(bridge,^(BOOL supported,BOOL enabled){
            dispatch_async(dispatch_get_main_queue(),^{
                if (finished || responded || token!=NFBMultiRequestToken) return;
                responded=YES;
                if (!supported || !NFBMultiUnlocked()) { finish(NO,@"无法确认 Open 多屏状态，未切换");return; }
                NFBMultiKnownEnabled=enabled;
                if (enabled) { finish(YES,@"Open 多屏已经开启");return; }
                @try {
                    ((void(*)(id,SEL))objc_msgSend)(bridge,NSSelectorFromString(@"toggleMultiScreenMode"));
                    // Query after Open's queued native dispatcher. Never toggle again
                    // on failed confirmation: unknown is not evidence of disabled.
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,0.2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
                        @try { NFBQueryMulti(bridge,^(BOOL known,BOOL active){
                            dispatch_async(dispatch_get_main_queue(),^{
                                if (finished || token!=NFBMultiRequestToken) return;
                                if (known) NFBMultiKnownEnabled=active;
                                finish(known && active,known && active ? @"Open 多屏已开启" : @"已请求开启，尚未确认 Open 多屏生效");
                            });
                        }); } @catch (__unused NSException *error) { finish(NO,@"Open 多屏状态确认失败"); }
                    });
                } @catch (__unused NSException *error) { finish(NO,@"Open 多屏调用失败，未重试"); }
            });
        });
    } @catch (__unused NSException *error) { finish(NO,@"Open 多屏查询失败，未切换"); }
}

static NSHashTable *NFBAutoMultiSeen;
void NFBObserveNativeLandscapeMultiScreen(NSArray *windows) {
    if (!NSThread.isMainThread || !NFBMultiUnlocked()) return;
    if (!NFBAutoMultiSeen) NFBAutoMultiSeen=[NSHashTable weakObjectsHashTable];
    if (!windows.count) { [NFBAutoMultiSeen removeAllObjects];return; }
    BOOL fresh=NO;
    for (id window in windows) if (![NFBAutoMultiSeen containsObject:window]) fresh=YES;
    if (!fresh || NFBMultiRequestPending) return;
    for (id window in windows) [NFBAutoMultiSeen addObject:window];
    // One request per observed landscape session; failed state must not create
    // a periodic toggle/reopen loop. A later new landscape session may retry.
    NFBEnableOpenMultiScreen(^(BOOL success,NSString *message){
        NFBInfoLog(@"native-landscape-multi: success=%d %@",success,message);
    });
}

static BOOL NFBMultiRefreshPending;
static NSTimeInterval NFBMultiLastRefresh;
static NSUInteger NFBMultiRefreshToken;
void NFBRefreshOpenMultiScreenState(void (^changed)(void)) {
    if (!NSThread.isMainThread || NFBMultiRequestPending || !NFBMultiUnlocked()) return;
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if (NFBMultiRefreshPending || now-NFBMultiLastRefresh<0.5) return;
    id bridge=NSClassFromString(@"TOJBBarGestureBridge");
    if (!NFBMultiBridgeCompatible(bridge)) return;
    NFBMultiLastRefresh=now; NFBMultiRefreshPending=YES;
    NSUInteger token=++NFBMultiRefreshToken, operation=NFBMultiRequestToken;
    void (^finish)(void)=^{ if (token==NFBMultiRefreshToken) NFBMultiRefreshPending=NO; };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (token==NFBMultiRefreshToken && NFBMultiRefreshPending) {
            NFBMultiRefreshPending=NO; ++NFBMultiRefreshToken;
        }
    });
    @try { NFBQueryMulti(bridge,^(BOOL supported,BOOL active){
        dispatch_async(dispatch_get_main_queue(),^{
            if (token!=NFBMultiRefreshToken || !NFBMultiRefreshPending) return;
            finish();
            if (!supported || !NFBMultiUnlocked() || NFBMultiRequestPending || operation!=NFBMultiRequestToken) return;
            BOOL different=NFBMultiKnownEnabled!=active;
            NFBMultiKnownEnabled=active;
            (void)NFBMultiPaused();
            if (different && changed) changed();
        });
    }); } @catch (__unused NSException *error) { finish(); }
}
