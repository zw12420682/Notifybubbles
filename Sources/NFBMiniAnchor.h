#pragma once
#include <math.h>
// The anchor fixes only location. The OS safe area is already in points.
static inline double NFBMiniLeft102(double screen,double width,unsigned slot) {
    double pitch=floor((screen-24)/3)+4;
    return fmax(0,fmin(screen-width,8+slot*pitch+(pitch-4-width)/2));
}
static inline double NFBMiniTopDelta102(double safe,double y) { return safe-y; }

// Reference: 106% movie frame on 390x844 @3x. This is a visual anchor,
// not a physical cutout measurement. Never change native mini sizes.
static inline double NFBMovieTop103(double safe,double width,double height,double scale) {
    if (fabs(width-390)>.1 || fabs(height-844)>.1 || fabs(safe-47)>.1 || scale!=3) return safe;
    return round((139.2318758621216-209.00291494242353/2)*scale)/scale;
}

static inline double NFBMiniTop104(double safe,double width,double height,double scale) {
    return fmax(0,NFBMovieTop103(safe,width,height,scale)-2.0);
}

static inline int NFBMiniReady105(double stable, int pair, double elapsed) {
    return isfinite(stable) && (pair ? (stable>=.09 && elapsed>=.18) : stable>=.16);
}

// 0: wait, 1: hand off once, 2: abort on deadline.
static inline int NFBHandoff108(int ended,int committed,int stable,int fading,double age) {
    if (!isfinite(age) || age>=.45) return 2;
    return ended && committed && stable>=3 && !fading && age>=.25;
}
