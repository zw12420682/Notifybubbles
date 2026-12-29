#import "NFBMovieController.h"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
CGRect NFBSplitFrameInView(UIView *root);
// True when the split framework classes are not resolvable yet (SpringBoard still
// starting): the watcher drops its cached probe and asks again next fire.
BOOL NFBSplitFrameClassUnavailable(void);
void NFBObserveSplitSwitch(NSString *app, BOOL enabled);
void NFBObserveSplitPlacement(NSString *app);
// Re-apply the split placement after the keyboard goes away.
void NFBRecheckSplitPlacement(void);
void NFBResetSplitPlacement(void);

// Layout target only; does not change TrollOpen action or close targets.
NSString *NFBSplitAttachmentApp(void);

// Execute the current window's original TrollOpen right-region single-tap action.
BOOL NFBCloseCurrentSplit(void);
// Strict gesture path: saved expanded window, native orange single tap only.
UIView *NFBHomeSwipeCloseWindow(void);
BOOL NFBCloseHomeSwipeWindow(UIView *window);

// The desktop button attaches only to an expanded portrait window.
UIView *NFBDesktopActionWindow(void);
CGRect NFBWindowFrameInView(UIView *window, UIView *root);

// placement: immediate apply, bounded retries, recheck on keyboard change

// One main-queue observation used synchronously by Open layout and snapshots.
@interface NFBOpenWindowObservation : NSObject
@property(nonatomic,copy) NSArray<UIView *> *windows, *landscapeWindows, *miniWindows;
@property(nonatomic,weak) UIView *portrait;
@property(nonatomic) BOOL classAvailable, sceneAvailable;
@end
NFBOpenWindowObservation *NFBCaptureOpenWindows(void);

void NFBRearmMiniPlacement(UIView *target,NSString *app);

NFBOpenWindowObservation *NFBPassiveMiniObservation(void);
