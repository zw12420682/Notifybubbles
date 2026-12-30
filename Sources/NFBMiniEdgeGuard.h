#pragma once
#import <UIKit/UIKit.h>
@interface NFBMiniEdgeGuard : NSObject
- (void)protect:(UIView *)lower;
- (void)restore;
@end
