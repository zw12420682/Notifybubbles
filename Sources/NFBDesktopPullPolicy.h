#pragma once
#include <stdbool.h>
#include <math.h>
static inline bool NFBHoldSwitcherExit(bool owned,bool present,bool selected,bool absentBefore) {
    return owned && !present && !selected && !absentBefore;
}
typedef struct { double until; bool tracking,up; } NFBDesktopPullIntent;
static inline void NFBRecordDesktopPull(NFBDesktopPullIntent *s,unsigned phase,double now,double up,double lateral) {
    if (phase==0) *s=(NFBDesktopPullIntent){.tracking=true};
    if (phase==3 || !isfinite(now)) { *s=(NFBDesktopPullIntent){0};return; }
    if (!s->tracking) return;
    if (isfinite(up) && isfinite(lateral) && up>=6 && up>fabs(lateral)) s->up=true;
    s->until=now+(phase==2 ? .65 : 1.2);
    if (phase==2) s->tracking=false;
}
static inline bool NFBAllowSwitcher(NFBDesktopPullIntent s,double now,bool owned,bool visible) {
    return visible && (owned || (s.up && now<=s.until));
}
