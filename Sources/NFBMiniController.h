#pragma once
#import <UIKit/UIKit.h>
// Main-thread integration boundary. No access to notification records or preferences.
@protocol NFBMiniHost <NSObject>
- (UIWindow *)nfbOverlayWindow;
- (BOOL)nfbCanUseMinis;
- (BOOL)nfbIsClosing:(NSString *)app;
- (BOOL)isLocked;
- (BOOL)acceptGestureForKey:(NSString *)key;
- (void)setNeedsRefresh;
- (void)showOpenNotice:(NSString *)message;
@end
@interface NFBMiniController : NSObject
- (instancetype)initWithHost:(id<NFBMiniHost>)host;
@property(nonatomic,readonly) BOOL active;
@property(nonatomic,readonly) BOOL pending;
@property(nonatomic,readonly,copy) NSString *lowerApp;
- (void)nfbStartWithWindow:(UIView *)target;
- (void)nfbStop;
- (BOOL)nfbOpenApp:(NSString *)app sourceIcon:(UIImageView *)source;
@end
