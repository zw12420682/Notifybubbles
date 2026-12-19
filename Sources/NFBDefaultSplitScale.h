#pragma once
#include <math.h>
static inline double NFBDefaultSplitScaleForPercent(double percent) {
    if (!isfinite(percent)) percent=70;
    return fmax(30,fmin(100,percent))/100.0;
}
