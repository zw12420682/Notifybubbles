#pragma once
#include <math.h>
// One clock for paired swaps and rail launches. All values below in ms.
enum { NFBMotionDurationMS=220, NFBMotionFirstMS=224, NFBMotionStepMS=17,
       NFBMotionLimitMS=435, NFBMotionDeadlineMS=450, NFBMotionFadeMS=55 };
static inline int NFBNextMotionSample(int last,int elapsed) {
    if (elapsed<0 || elapsed>=NFBMotionLimitMS || last>=NFBMotionLimitMS) return -1;
    int next=last+NFBMotionStepMS;
    while (next<=elapsed) next+=NFBMotionStepMS;
    return next<NFBMotionLimitMS ? next : -1;
}
static inline int NFBNextWindowProbe(int last,int elapsed) {
    const int steps[]={45,95,145,190,235,290,355,420};
    for (unsigned i=0;i<sizeof(steps)/sizeof(steps[0]);i++)
        if (steps[i]>last && steps[i]>elapsed) return steps[i];
    return -1;
}
static inline int NFBMiniReady(double stable, int pair, double elapsed) {
    return isfinite(stable) && (pair ? (stable>=.09 && elapsed>=.18) : stable>=.16);
}

// 0: wait, 1: hand off once, 2: abort on deadline.
static inline int NFBMiniHandoffState(int ended,int committed,int stable,int fading,double age) {
    if (!isfinite(age) || age>=NFBMotionDeadlineMS/1000.0) return 2;
    return ended && committed && stable>=3 && !fading && age>=.25;
}
