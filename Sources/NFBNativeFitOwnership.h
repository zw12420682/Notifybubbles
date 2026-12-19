#pragma once
#include <stdbool.h>
#include <math.h>
typedef struct { double original,applied; bool captured,owns,relinquished; } NFBNativeFitOwnership;
static inline bool NFBNativeFitScaleValid(double scale) { return isfinite(scale) && scale>0; }
static inline bool NFBNativeFitSameScale(double a,double b) {
 return NFBNativeFitScaleValid(a)&&NFBNativeFitScaleValid(b)&&fabs(a-b)<=0.0005;
}
// Read current native scale BEFORE writing. External changes permanently yield
// this session; never capture the changed value as a new plugin baseline.
static inline bool NFBNativeFitCanApply(NFBNativeFitOwnership *state,double current,bool manual) {
 if (!state || state->relinquished || !NFBNativeFitScaleValid(current)) return false;
 if (manual || (state->owns && !NFBNativeFitSameScale(current,state->applied))) {
  state->owns=false;state->relinquished=true;return false;
 }
 if (!state->captured) { state->original=current;state->captured=true; }
 return true;
}
static inline void NFBNativeFitCommit(NFBNativeFitOwnership *state,double actual) {
 if (!state || !state->captured || state->relinquished || !NFBNativeFitScaleValid(actual)) return;
 state->applied=actual;state->owns=true;
}
// Must run before destroying record. Reparent/orientation changes are native
// ownership transitions: don't write an old orientation's scale into a new one.
static inline bool NFBNativeFitCanRestore(NFBNativeFitOwnership *state,double current,bool sameContext,bool manual) {
 if (!state || !state->captured || !state->owns || state->relinquished) return false;
 if (!sameContext || manual || !NFBNativeFitSameScale(current,state->applied)) {
  state->owns=false;state->relinquished=true;return false;
 }
 return true;
}
