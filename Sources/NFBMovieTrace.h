#pragma once
#import <UIKit/UIKit.h>
typedef NS_ENUM(NSUInteger,NFBTraceRoute) { NFBTraceOverlay,NFBTraceDesktop,NFBTraceLeased,NFBTraceNative };
void NFBTraceMovieState(NSArray<UIView *> *roots);
void NFBTraceMovieHit(UIWindow *window,CGPoint point,UIEvent *event,UIView *hit,NFBTraceRoute route);
void NFBTraceEnsureHost(UIWindow *host);
