#pragma once
#include <math.h>
#include <stdbool.h>
// Reserve two padded 30pt icons, inter-column gap and outside margins.
static inline double NFBDualColumnDiameter(double room) {
    if (!isfinite(room) || room<100) return 0;
    return fmin(40,floor((room-12)/2)-14);
}
