#import "NFBOpenMultiScreen.h"
static BOOL nfbMultiActive, nfbMultiSupported=YES;
static NSUInteger nfbMultiToggles;
@interface TOJBBarGestureBridge : NSObject
+ (void)queryBarGestureCommandState:(id)command completion:(void (^)(BOOL,BOOL))completion;
+ (void)toggleMultiScreenMode;
@end
@implementation TOJBBarGestureBridge
+ (void)queryBarGestureCommandState:(id)command completion:(void (^)(BOOL,BOOL))completion {
    NFBCheck([command isEqual:@"ToggleMultiScreenMode"],@"verified native multi command");
    completion(nfbMultiSupported,nfbMultiActive);
}
+ (void)toggleMultiScreenMode { ++nfbMultiToggles;nfbMultiActive=!nfbMultiActive; }
@end
static void NFBRunMultiTests(void (^done)(NSString *)) {
    NFBEnableOpenMultiScreen(^(BOOL success,NSString *message){
        (void)message;
        if (!success || !NFBMultiPaused() || !nfbMultiActive || nfbMultiToggles!=1) { done(@"first multi enable failed");return; }
        NFBEnableOpenMultiScreen(^(BOOL again,NSString *text){
            (void)text;
            if (!again || nfbMultiToggles!=1) { done(@"already enabled mode toggled off");return; }
            locked=YES;
            NFBEnableOpenMultiScreen(^(BOOL denied,NSString *why){
                (void)why;locked=NO;
                if (denied || nfbMultiToggles!=1) { done(@"locked multi operation was not rejected");return; }
                nfbMultiSupported=NO;
                NFBEnableOpenMultiScreen(^(BOOL unknown,NSString *reason){
                    (void)reason;
                    if (unknown || nfbMultiToggles!=1 || !NFBMultiPaused()) { done(@"unknown query incorrectly resumed integration");return; }
                    NSUInteger epoch=NFBMultiPauseEpoch();
                    nfbMultiSupported=YES;nfbMultiActive=NO;
                    NFBRefreshOpenMultiScreenState(^{
                        done(!NFBMultiPaused() && NFBMultiPauseEpoch()>epoch && nfbMultiToggles==1 ? @"PASS" : @"external multi exit did not resume/read-only");
                    });
                });
            });
        });
    });
}
