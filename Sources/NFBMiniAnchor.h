#pragma once
#include <math.h>
// The anchor fixes only location. The OS safe area is already in points.
static inline double NFBMiniLeft102(double screen,double width,unsigned slot) {
    double pitch=floor((screen-24)/3)+4;
    return fmax(0,fmin(screen-width,8+slot*pitch+(pitch-4-width)/2));
}
static inline double NFBMiniTopDelta102(double safe,double y) { return safe-y; }
