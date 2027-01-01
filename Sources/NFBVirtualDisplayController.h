#pragma once
#import <Foundation/Foundation.h>
@class NFBWindowState;
void NFBVirtualObserve(NFBWindowState *state,BOOL allowed,NSString *event);
void NFBVirtualReset(void);
