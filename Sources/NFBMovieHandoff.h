#pragma once
#include <stdbool.h>
#include <math.h>
// A single startup sample is not proof of an expanded pane.
static inline bool NFBMovieHandoffReady(bool same, bool valid, double elapsed) {
    return valid && same && isfinite(elapsed) && elapsed>=.16;
}
static inline double NFBStableMovieTop(double actual,double standard,bool keyboard) {
    // Only round down to the tighter standard bound; never reduce clearance.
    return !keyboard && actual>=standard && actual-standard<1.0 ? standard : actual;
}

// Missing lower snapshots are common during Open scene/keyboard rebuilds.
static inline bool NFBHoldMissingLower(double elapsed,bool keyboard,bool swipe) {
    return !swipe && isfinite(elapsed) && elapsed>=0 && elapsed<(keyboard ? .85 : .24);
}
