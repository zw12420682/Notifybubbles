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
        if (!success || !nfbMultiActive || nfbMultiToggles!=1) { done(@"first multi enable failed");return; }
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
                    if (unknown || nfbMultiToggles!=1) { done(@"unknown native state toggled mode");return; }
                    nfbMultiSupported=YES; nfbMultiActive=NO;
                    NFBRefreshOpenMultiScreenState(^{
                        done(!NFBOpenMultiScreenEnabled() && nfbMultiToggles==1 ? @"PASS" : @"external exit did not synchronize");
                    });
                });
            });
        });
    });
}
