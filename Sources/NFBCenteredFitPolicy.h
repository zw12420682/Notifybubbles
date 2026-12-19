#pragma once
#include <stdbool.h>
#include <math.h>
typedef struct { double scale,x,y,width,height; bool valid; } NFBCenteredNativeTarget;
// Inputs are absolute native unit-scale dimensions, NEVER transformed bounds.
static inline NFBCenteredNativeTarget NFBCenteredNativeFit(double x,double safeTop,
 double areaWidth,double lowerTop,double gap,double unitWidth,double unitHeight) {
 NFBCenteredNativeTarget t={0};
 double v[]={x,safeTop,areaWidth,lowerTop,gap,unitWidth,unitHeight};
 for(unsigned i=0;i<sizeof(v)/sizeof(*v);++i) if(!isfinite(v[i])) return t;
 double available=lowerTop-gap-safeTop;
 if(areaWidth<=0 || available<=0 || gap<0 || unitWidth<=0 || unitHeight<=0) return t;
 t.scale=fmin(areaWidth/unitWidth,available/unitHeight);
 if(!isfinite(t.scale) || t.scale<=0) return t;
 t.width=unitWidth*t.scale;t.height=unitHeight*t.scale;
 t.x=x+areaWidth/2;t.y=safeTop+available/2;t.valid=true;
 return t;
}
