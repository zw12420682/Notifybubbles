#pragma once
#import "NFBWindowControls.h"
#import "NFBMovieGeometryPolicy.h"
#import "NFBInterfaces.h"
#import <QuartzCore/QuartzCore.h>
// Single main-queue state shared by the movie modules only. Observation,
// desktop mutation and notification handling remain separate owners.
typedef struct {
    BOOL active, ownsDesktop, attempted, recoveryUsed;
    NSUInteger desktopSession, generation;
    CFTimeInterval readAt;
    UIView *__strong anchor;
    UIView *__weak portrait;
    CGRect lowerScreen;
} NFBMovieSession;
NFBMovieSession *NFBMovieState(void);
void NFBAuditWindow(UIView *target, NSString *phase, BOOL detail);
void NFBMoviePrepareLayout(void);
void NFBMovieTraceInteraction(NFBOpenWindowObservation *observation);
void NFBMoviePrepareBackdrop(void);
BOOL NFBMovieAdvanceDesktop(BOOL enabled,BOOL explicitlyClosed,NFBOpenWindowObservation *observation,CFTimeInterval now);
void NFBMovieEnsureDesktop(NFBOpenWindowObservation *observation,NSArray<UIView *> *windows,BOOL nfbEnteringMovie,BOOL classAvailable,BOOL sceneAvailable);
void NFBMovieLayoutWindows(NFBOpenWindowObservation *observation,NSArray<UIView *> *windows,NSHashTable *active,NSHashTable *parents);
void NFBMoviePlaceBlack(UIView *parent,CGRect area,NSArray<UIView *> *windows);
void NFBMovieMaskBlack(NSArray<UIWindow *> *touchHosts);
void NFBMoviePruneBlack(NSHashTable *parents);
void NFBMovieReleaseUnused(NSHashTable *active);
void NFBReconcileMiniOrder(NSArray<UIView *> *minis, NSArray<UIView *> *uppers);
void NFBMovieLogLayout(void);
static inline BOOL NFBMovieValidLower(CGRect frame, CGRect area) {
    return NFBMovieLowerGeometryValid(frame.origin.x,frame.origin.y,frame.size.width,frame.size.height,
        area.origin.x,area.origin.y,area.size.width,area.size.height);
}
static inline CGRect NFBMovieStandardPane(CGRect area) {
    CGFloat height=NFBMoviePaneHeight(area.size.width,area.size.height);
    return CGRectMake(CGRectGetMinX(area),CGRectGetMaxY(area)-height,
        area.size.width*NFBMoviePortraitScale,height);
}
static inline NSInteger orientationOf(id window, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    NSMethodSignature *sig = NFBSignature(window, selector);
    if (sig.numberOfArguments != 2 || strcmp(sig.methodReturnType, @encode(NSInteger))) return 0;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(window, selector);
}
static inline NSInteger boolStateOf(id window, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    NSMethodSignature *sig = NFBSignature(window, selector);
    if (sig.numberOfArguments != 2 ||
        (sig.methodReturnType[0] != 'B' && sig.methodReturnType[0] != 'c')) return -1;
    return ((BOOL (*)(id, SEL))objc_msgSend)(window, selector) ? 1 : 0;
}
// Search the actual visible view hierarchy, front to back. No window activation
// or lifecycle action is performed while choosing an attachment target.
static inline NSString *appOfWindow(UIView *view) {
    SEL selector = NSSelectorFromString(@"bundleID");
    NSMethodSignature *sig = NFBSignature(view, selector);
    if (sig.numberOfArguments != 2 || sig.methodReturnType[0] != '@') return nil;
    id app = ((id (*)(id, SEL))objc_msgSend)(view, selector);
    return [app isKindOfClass:NSString.class] ? app : nil;
}
static inline BOOL visibleView(UIView *view) {
    if (!view.window || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview)
        if (ancestor.hidden || ancestor.alpha < 0.01) return NO;
    CGRect rect = [view convertRect:view.bounds toView:view.window];
    return CGRectIntersectsRect(rect, view.window.bounds);
}
