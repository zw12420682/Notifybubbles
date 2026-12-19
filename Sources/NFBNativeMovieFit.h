#pragma once
#import <UIKit/UIKit.h>
// NO means unavailable/not yet captured: caller keeps the conservative71 path.
BOOL NFBApplyNativeMovieFit(UIView *view, CGRect lower, CGRect area);
BOOL NFBNativeMovieFitCaptured(UIView *view);
void NFBEndNativeMovieFit(UIView *view);
void NFBInstallNativeMovieFit(void);
void NFBConfigureMovieSize(double percent);
