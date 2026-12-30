#include "NFBMiniPolicy.h"
#include "NFBMiniTiming.h"
#include "NFBMiniAnchor.h"
#include "NFBDesktopGeometry.h"
#include "NFBHotspotPolicy.h"
#include "NFBOpenConsolePolicy.h"
#include "NFBTransitionPolicy.h"
#include <assert.h>
#include <stdio.h>
#include "NFBDesktopPullPolicy.h"
#include "NFBMovieHandoff.h"
int main(void) {
    assert(!NFBMiniShouldRecover(.1,1,0));
    assert(NFBMiniShouldRecover(.5,1,0));
    assert(!NFBMiniShouldRecover(.5,0,0));
    assert(!NFBMiniShouldRecover(.5,1,1));
    assert(!NFBMiniShouldRecover(1.6,1,0));
    assert(NFBRecoveryAllowed(1,1,2,0));
    assert(!NFBRecoveryAllowed(1,0,2,0) && !NFBRecoveryAllowed(0,1,2,0));
    assert(!NFBRecoveryAllowed(1,1,3,0) && !NFBRecoveryAllowed(1,1,2,1));
    assert(NFBFreshScan(.001) && !NFBFreshScan(.008) && !NFBFreshScan(-1));
    assert(NFBPlacementNear(248,248.02) && !NFBPlacementNear(248,151) && !NFBPlacementNear(NAN,0));
    assert(NFBMotionDurationMS==220 && NFBMotionFadeMS==55 && NFBMotionDeadlineMS==450);
    assert(NFBNextMotionSample(224,224)==241);
    assert(NFBNextMotionSample(224,275)==292);
    assert(NFBNextMotionSample(428,429)==-1);
    assert(NFBNextWindowProbe(0,0)==45 && NFBNextWindowProbe(45,45)==95);
    assert(NFBNextWindowProbe(45,180)==190 && NFBNextWindowProbe(355,420)==-1);
    int probes=0;
    for (int t=NFBNextWindowProbe(0,0);t>=0;t=NFBNextWindowProbe(t,t)) { ++probes;assert(probes<=8); }
    assert(probes==8);
    assert(!NFBMiniHandoffState(0,1,3,0,.26));
    assert(!NFBMiniHandoffState(1,0,3,0,.26));
    assert(!NFBMiniHandoffState(1,1,2,0,.26));
    assert(!NFBMiniHandoffState(1,1,3,0,.22));
    assert(NFBMiniHandoffState(1,1,3,0,.26)==1);
    assert(!NFBMiniHandoffState(1,1,3,1,.28));
    assert(NFBMiniHandoffState(1,0,0,0,.45)==2);
    assert(NFBMiniHandoffState(1,1,3,1,NAN)==2);
    assert(!NFBMiniReady(.18,1,.17));
    assert(!NFBMiniReady(.04,1,.3));
    assert(NFBMiniReady(.1,1,.19));
    assert(!NFBMiniReady(.1,0,.2));
    assert(NFBMiniReady(.17,0,.25));
    assert(fabs(NFBMiniTop(47,390,844,3)*3-98)<.001);
    assert(NFBMiniTop(0,390,844,3)==0);
    double top103=NFBMiniMovieReferenceTop(47,390,844,3);
    assert(fabs(top103*3-104)<.001);
    assert(fabs(47+NFBMiniTopDelta(top103,47)-top103)<.001);
    assert(NFBMiniMovieReferenceTop(59,393,852,3)==59);
    assert(NFBMiniMovieReferenceTop(47,844,390,3)==47);
    assert(NFBMiniMovieReferenceTop(0,390,844,3)==0);
    assert(NFBMiniTopDelta(47,49)==-2);
    assert(NFBMiniTopDelta(47,47)==0);
    assert(NFBMiniTopDelta(59,47)==12);
    for (int width=60;width<=130;width+=5) {
        assert(NFBMiniLeft(390,width,0)>=0);
        assert(NFBMiniLeft(390,width,1)+width/2.0==195);
        assert(NFBMiniLeft(390,width,2)+width<=390);
    }
    assert(!NFBMovieHandoffReady(true,true,.107));
    assert(!NFBMovieHandoffReady(false,true,.2));
    assert(!NFBMovieHandoffReady(true,false,.2));
    assert(NFBMovieHandoffReady(true,true,.17));
    assert(NFBHoldMissingLower(0,false,false));
    assert(NFBHoldMissingLower(.22,false,false));
    assert(!NFBHoldMissingLower(.25,false,false));
    assert(NFBHoldMissingLower(.25,true,false));
    assert(NFBHoldMissingLower(.8,true,false));
    assert(!NFBHoldMissingLower(.87,true,false));
    assert(!NFBHoldMissingLower(0,true,true));
    assert(!NFBHoldMissingLower(0,false,true));
    assert(!NFBHoldMissingLower(NAN,true,false));
    assert(NFBHoldSwitcherExit(true,false,false,false));
    assert(!NFBHoldSwitcherExit(true,false,false,true));
    assert(!NFBHoldSwitcherExit(true,true,false,false));
    assert(!NFBHoldSwitcherExit(true,false,true,false));
    assert(!NFBHoldSwitcherExit(false,false,false,false));
    assert(NFBStableMovieTop(248.02,247.73,false)==247.73);
    assert(NFBStableMovieTop(248.02,247.73,true)==248.02);
    assert(NFBStableMovieTop(151,247.73,false)==151);
    assert(NFBStableMovieTop(300,247.73,false)==300);
    NFBDesktopPullIntent pull={0};
    assert(!NFBAllowSwitcher(pull,1,false,true));
    NFBRecordDesktopPull(&pull,1,1,40,1);assert(!pull.up);
    NFBRecordDesktopPull(&pull,0,2,1,15);assert(!NFBAllowSwitcher(pull,2,false,true));
    NFBRecordDesktopPull(&pull,1,2.1,45,1);assert(NFBAllowSwitcher(pull,2.2,false,true));
    assert(!NFBAllowSwitcher(pull,2.2,false,false));
    NFBRecordDesktopPull(&pull,3,2.3,45,1);assert(!NFBAllowSwitcher(pull,2.3,false,true));
    NFBRecordDesktopPull(&pull,0,3,10,0);NFBRecordDesktopPull(&pull,2,3.2,100,1);
    assert(NFBAllowSwitcher(pull,3.4,false,true));assert(!NFBAllowSwitcher(pull,4,false,true));
    assert(NFBAllowSwitcher(pull,10,true,true));assert(!NFBAllowSwitcher(pull,10,true,false));
    assert(fabs(NFBDesktopScale(390,844,195,422)-0.5)<1e-9);
    assert(fabs(NFBDesktopScale(390,844,250,422)-0.5)<1e-9);
    assert(fabs(NFBDesktopScale(390,844,195,600)-0.5)<1e-9);
    assert(NFBDesktopScale(0,844,195,422)==0);
    assert(NFBDesktopScale(1e-300,1e-300,1e300,1e300)==0);
    assert(NFBDesktopScale(390,844,NAN,422)==0);
    assert(NFBDesktopScale(390,844,195,INFINITY)==0);
    assert(!NFBTransitionStable(10.05, 10));
    assert(NFBTransitionStable(10.13, 10));
    for (int enabled = 0; enabled < 2; enabled++)
    for (int split = 0; split < 2; split++)
    for (int keyboard = 0; keyboard < 2; keyboard++)
        assert(NFBEdgeShouldHide(enabled,split,keyboard) == (enabled && (split || keyboard)));
    assert(NFBRestoreAfterKeyboard(true,true,false,true));
    assert(!NFBRestoreAfterKeyboard(true,true,false,false)); /* scene changed while typing */
    assert(!NFBRestoreAfterKeyboard(true,true,true,true)); /* split bubbles still visible */
    assert(!NFBRestoreAfterKeyboard(true,false,false,true));
    uint8_t unknown[16] = {0};
    assert(!NFBConsoleTargetForImage(0x0100000c,0,unknown));
    const uint8_t uuid0[16] = {0x6f,0xea,0xd8,0x04,0xf1,0xc9,0x33,0x60,0xb3,0x5e,0xed,0xeb,0x38,0x63,0x20,0xfb};
    const uint8_t uuid2[16] = {0x3a,0x86,0xa9,0x83,0xe7,0x81,0x3d,0x47,0xa5,0x99,0xa8,0x14,0x88,0xb1,0xe9,0x07};
    const NFBConsoleTarget *console = NFBConsoleTargetForImage(0x0100000c,0,uuid0);
    assert(console && console->address == 0x7aa24);
    assert(NFBConsoleTargetForImage(0x0100000c,0x80000002,uuid2));
    assert(!NFBConsoleTargetForImage(0x0100000c,2,uuid0));
    assert(!NFBConsoleTargetForImage(7,0,uuid0));
    uint8_t code[20]; memcpy(code,console->code,20);
    assert(NFBConsoleCodeMatches(console,code));
    code[19] ^= 1; assert(!NFBConsoleCodeMatches(console,code));
    NFBHotspotPolicy hotspot={0};
    assert(!NFBHotspotShouldClose(&hotspot,true,1,0,100,60));
    assert(!NFBHotspotShouldClose(&hotspot,true,1,0,159,60));
    assert(NFBHotspotShouldClose(&hotspot,true,1,0,160,60));
    hotspot.submitted=true; assert(!NFBHotspotShouldClose(&hotspot,true,1,0,200,60));
    assert(!NFBHotspotShouldClose(&hotspot,true,1,1,201,60));
    assert(!NFBHotspotShouldClose(&hotspot,true,1,0,202,60));
    assert(!NFBHotspotShouldClose(&hotspot,true,1,0,261,60));
    assert(NFBHotspotShouldClose(&hotspot,true,1,0,262,60));
    assert(!NFBHotspotShouldClose(&hotspot,true,1,-1,263,60)); /* unknown count resets */
    assert(!NFBHotspotShouldClose(&hotspot,true,1,0,300,60));
    assert(!NFBHotspotShouldClose(&hotspot,true,-1,0,301,60)); /* unknown state resets */
    assert(!NFBHotspotShouldClose(&hotspot,true,0,0,302,60));
    assert(!NFBHotspotShouldClose(&hotspot,false,1,0,303,60));
    assert(!NFBHotspotShouldClose(&hotspot,true,1,0,400,60));
    assert(!NFBHotspotShouldClose(&hotspot,true,1,0,10,60)); /* clock change restarts */
    assert(!NFBHotspotShouldClose(&hotspot,true,1,0,NAN,60));
    uint64_t epoch = 1, applied = 0;
    assert(NFBTransitionNeedsAction(epoch, applied));
    applied = epoch; /* successful scene action */
    for (int refresh = 0; refresh < 100; refresh++) assert(!NFBTransitionNeedsAction(epoch, applied));
    epoch++; assert(NFBTransitionNeedsAction(epoch, applied));
    applied = epoch; /* manual collapse during pending scene consumes that action */
    assert(!NFBTransitionNeedsAction(epoch, applied));
    for (int enabled = 0; enabled < 2; enabled++)
    for (int reopened = 0; reopened < 2; reopened++)
    for (int protected = 0; protected < 2; protected++) {
        assert(NFBExitStillCurrent(7,7,enabled,reopened,protected) == (enabled && !reopened && !protected));
        assert(!NFBExitStillCurrent(7,8,enabled,reopened,protected));
    }
    assert(NFBExitStillCurrent(7,7,true,false,false)); /* intentional active-app exit */
    assert(!NFBShouldRetryRestore(false,false,false,false));
    assert(!NFBShouldRetryRestore(true,true,false,false));
    assert(NFBShouldRetryRestore(true,false,false,true)); /* late owner registration */
    assert(NFBShouldRetryRestore(true,false,true,false));
    assert(!NFBShouldRetryRestore(true,false,true,true)); /* stop after success / manual collapse */
    puts("PASS: transition consumption, debounce, exit races, keyboard restore and console binary guards");
    return 0;
}
