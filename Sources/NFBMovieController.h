#pragma once
#import <UIKit/UIKit.h>
@class NFBOpenWindowObservation;
// Opt-in layout only; returns YES while a landscape floating scene is visible.
BOOL NFBUpdateMovieMode(BOOL enabled);
BOOL NFBMovieOwnsDesktopSession(void);
BOOL NFBCloseMovieUpperWindow(UIView *target);
BOOL NFBReplaceObservedSplitWithDesktop(UIView *window);

CGRect NFBMovieLowerFrameInView(UIView *root);

// Movie-only keyboard settling check, bypassing the 0.2s layout throttle.
void NFBRecheckMovieLayout(void);

// YES stops the bounded post-cleanup checks; NO means old pane is closing or retry is needed.
BOOL NFBRecheckMovieDesktopAfterCleanup(NSArray<NSString *> *clearedApps);

BOOL NFBApplyMovieObservation(BOOL enabled, NFBOpenWindowObservation *observation);
// Read-only bridge for ordinary attachment and bottom gestures.
UIView *NFBMovieAnchor(void);
BOOL NFBMovieActive(void);
BOOL NFBMovieProtectsSwipeTarget(UIView *window);
void NFBMovieNoteSwipe(UIView *window,NSUInteger sid,NSUInteger op);
