#pragma once
#import <Foundation/Foundation.h>
// Main queue; queries Open live state, never blindly toggles an enabled mode.
void NFBEnableOpenMultiScreen(void (^completion)(BOOL success, NSString *message));
BOOL NFBOpenMultiScreenEnabled(void);
BOOL NFBOpenMultiScreenPending(void);

// Observe real expanded landscape identities; no resizing or placement.
void NFBObserveNativeLandscapeMultiScreen(NSArray *windows);

BOOL NFBMultiPaused(void);
NSUInteger NFBMultiPauseEpoch(void);
void NFBRefreshOpenMultiScreenState(void (^changed)(void));
