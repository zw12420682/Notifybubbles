#pragma once
#import <Foundation/Foundation.h>
// Main queue; queries Open live state, never blindly toggles an enabled mode.
void NFBEnableOpenMultiScreen(void (^completion)(BOOL success, NSString *message));
BOOL NFBOpenMultiScreenEnabled(void);
void NFBRefreshOpenMultiScreenState(void (^changed)(void));
