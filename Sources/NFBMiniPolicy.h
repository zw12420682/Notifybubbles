#pragma once
#include <math.h>
static inline int NFBFreshScan(double age) { return age>=0 && age<.008; }
static inline int NFBPlacementNear(double a,double b) { return fabs(a-b)<=1.0; }
static inline int NFBRecoveryAllowed(int sameScene,int sameEpoch,int occupied,int conflict) {
    return sameScene && sameEpoch && occupied<3 && !conflict;
}

static inline int NFBMiniShouldRecover(double elapsed,int safe,int attempted) {
    return safe && !attempted && elapsed>=.45 && elapsed<1.6;
}
