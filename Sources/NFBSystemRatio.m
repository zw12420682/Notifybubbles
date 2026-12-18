#import "NFBSystemRatio.h"
#import "NFBInterfaces.h"
#import "NFBDebugLog.h"
#import "NFBWindowControls.h"
#import <objc/runtime.h>
#include <math.h>
#ifndef NFB_HOME_SWIPE_TEST
#import <substrate.h>
#else
extern void MSHookMessageEx(Class,SEL,IMP,IMP *);
#endif
static BOOL NFBSystemRatioEnabled, NFBSystemRatioSelected=YES, NFBSystemRatioInstalled;
static CGRect (*NFBOriginalVirtualFrame)(id,SEL);
CGFloat NFBDefaultPortraitScale(void) {
    return NFBSystemRatioEnabled && NFBSystemRatioSelected && NFBSystemRatioInstalled ? 0.70 : 0.86;
}
static BOOL NFBPortraitRatioTarget(id target) {
    if (!NFBSystemRatioEnabled || !NFBSystemRatioSelected ||
        NFBCheckedBool(target,@"miniWindowModeEnabled",YES)) return NO;
    for (NSString *key in @[@"sceneOrientation",@"containerOrientation"]) {
        SEL sel=NSSelectorFromString(key);
        NSMethodSignature *sig=NFBSignature(target,sel);
        if (sig.numberOfArguments!=2 || strcmp(sig.methodReturnType,@encode(NSInteger))) return NO;
        NSInteger orientation=((NSInteger(*)(id,SEL))objc_msgSend)(target,sel);
        if (orientation!=1 && orientation!=2) return NO;
    }
    return YES;
}
static CGRect NFBSystemVirtualFrame(id self, SEL cmd) {
    CGRect original=NFBOriginalVirtualFrame(self,cmd);
    if (!NSThread.isMainThread || !NFBPortraitRatioTarget(self)) return original;
    // Return a true virtual scene size. Open's existing scale/container/scene
    // update pipeline consumes it; no unequal x/y transform or scene relaunch.
    CGSize screen=UIScreen.mainScreen.bounds.size;
    CGFloat w=MIN(screen.width,screen.height), h=MAX(screen.width,screen.height);
    if (w<120 || h<180 || !isfinite(w) || !isfinite(h)) return original;
    return CGRectMake(0,0,w,h);
}
void NFBInstallSystemRatio(void) {
    if (NFBSystemRatioInstalled || !NSThread.isMainThread) return;
    Class cls=NSClassFromString(@"FloatingAppWindow");
    SEL selector=NSSelectorFromString(@"fixedVirtualSceneFrame");
    Method method=class_getInstanceMethod(cls,selector);
    if (!method) return;
    NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (sig.numberOfArguments!=2 || strcmp(sig.methodReturnType,@encode(CGRect))) {
        NFBErrorLog(@"system-ratio: incompatible virtual frame ABI"); return;
    }
    class_addMethod(cls,selector,method_getImplementation(method),method_getTypeEncoding(method));
    MSHookMessageEx(cls,selector,(IMP)NFBSystemVirtualFrame,(IMP *)&NFBOriginalVirtualFrame);
    NFBSystemRatioInstalled=YES;
    NFBInfoLog(@"system-ratio: native virtual-frame adapter installed");
}
void NFBConfigureSystemRatio(BOOL enabled, BOOL systemRatio) {
    NSCAssert(NSThread.isMainThread,@"system ratio requires main queue");
    BOOL changed=NFBSystemRatioEnabled!=enabled || NFBSystemRatioSelected!=systemRatio;
    NFBSystemRatioEnabled=enabled; NFBSystemRatioSelected=systemRatio;
    NFBInstallSystemRatio();
    if (changed) NFBResetSplitPlacement();
}
