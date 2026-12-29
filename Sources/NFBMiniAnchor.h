#pragma once
#include <math.h>
// The anchor fixes only location. The OS safe area is already in points.
static inline double NFBMiniLeft(double screen,double width,unsigned slot) {
    double pitch=floor((screen-24)/3)+4;
    return fmax(0,fmin(screen-width,8+slot*pitch+(pitch-4-width)/2));
}
static inline double NFBMiniTopDelta(double safe,double y) { return safe-y; }

// Reference: 106% movie frame on 390x844 @3x. This is a visual anchor,
// not a physical cutout measurement. Never change native mini sizes.
static inline double NFBMiniMovieReferenceTop(double safe,double width,double height,double scale) {
    if (fabs(width-390)>.1 || fabs(height-844)>.1 || fabs(safe-47)>.1 || scale!=3) return safe;
    return round((139.2318758621216-209.00291494242353/2)*scale)/scale;
}

static inline double NFBMiniTop(double safe,double width,double height,double scale) {
    return fmax(0,NFBMiniMovieReferenceTop(safe,width,height,scale)-2.0);
}
