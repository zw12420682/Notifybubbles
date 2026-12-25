// Regression tests: the policies below are the ones the manager itself the policies below are the ones the manager itself
// runs (Sources/*Policy.h are pure C, no UIKit/Foundation).
//
// Built (and built with -Werror) on every platform by scripts/test_policies.py,
// which is also a CI step; the header-only policies mean the test exercises the
// exact code the tweak compiles, with no copies and no mocks of the logic.
#include <stdio.h>
#include <stdbool.h>
#include <math.h>

static int debug_line;
#define check(c, w) (debug_line = __LINE__, check_impl((c), (w)))

#define NFBRailLayoutPort 1
#include "NFBEdgeSections.h"
#include "NFBContainerLayout.h"
#include "NFBBackgroundScroll.h"
#include "NFBDesktopActionPolicy.h"
#include "NFBBurstPolicy.h"
#include "NFBFavoriteDragPolicy.h"
#include "NFBProbePolicy.h"
#include "NFBColumnMotionPolicy.h"
#include "NFBRailMetricQueue.h"
#include "NFBTickReconcile.h"

static int failures;

static void check_impl(bool condition, const char *what) {
    if (condition) return;
    ++failures;
    printf("FAIL: %s (line %d)\n", what, debug_line);
}

static NFBRailMetric metric(double top, double diameter, double width) {
    NFBRailMetric m;
    m.top = top;
    m.diameter = diameter;
    m.screenWidth = width;
    return m;
}

static void testDesktopActionAnimation(void) {
    // Every target identical: the 20 Hz passes must not submit an animation.
    NFBDesktopActionInput same = {false, 100, 60, 62, 62, 100, 60, 62, 62, 1, 1, 48, 48};
    check(!NFBDesktopActionNeedsAnimation(same), "identical targets must not animate");
    NFBDesktopActionInput hidden = same;
    hidden.alpha = 0; hidden.targetAlpha = 0;
    check(!NFBDesktopActionNeedsAnimation(hidden), "identical hidden targets must not animate");
    // A real move/alpha/appearance still animates (the existing curve applies).
    NFBDesktopActionInput moved = same;
    moved.targetY = 61.5;
    check(NFBDesktopActionNeedsAnimation(moved), "a moved slot must animate");
    NFBDesktopActionInput faded = same;
    faded.targetAlpha = 0.5;
    check(NFBDesktopActionNeedsAnimation(faded), "a parked fade must animate");
    NFBDesktopActionInput gone = same;
    gone.targetAlpha = 0;
    check(NFBDesktopActionNeedsAnimation(gone), "hiding must animate");
    NFBDesktopActionInput growing = same;
    growing.targetImageWidth = 34;
    check(NFBDesktopActionNeedsAnimation(growing), "an icon resize must animate");
    NFBDesktopActionInput appearing = same;
    appearing.appearing = true;
    check(NFBDesktopActionNeedsAnimation(appearing), "appearing from hidden must animate");
    NFBDesktopActionInput subpixel = same;
    subpixel.targetX = 100.0005;
    check(!NFBDesktopActionNeedsAnimation(subpixel), "sub-0.001 jitter must not animate");
    NFBDesktopActionInput nan = same;
    nan.targetX = NAN;
    check(!NFBDesktopActionNeedsAnimation(nan), "a NaN target is never animated");
}

static void testBurst(void) {
    NFBBurstEffectInput in = {true, true, true, false, false, true};
    check(NFBBurstShouldShake(in), "split reminder shakes a placed bubble");
    NFBBurstEffectInput beforeLayout = in;
    beforeLayout.hasBubble = false;
    check(!NFBBurstShouldShake(beforeLayout), "no shake before the bubble is laid out");
    NFBBurstEffectInput noSplit = in;
    noSplit.inSplit = false;
    check(!NFBBurstShouldShake(noSplit), "no shake outside a split");
    NFBBurstEffectInput reduce = in;
    reduce.reduceMotion = true;
    check(!NFBBurstShouldShake(reduce), "reduce motion keeps its old rule");
    NFBBurstEffectInput clearAll = in;
    clearAll.synthetic = true;
    check(!NFBBurstShouldShake(clearAll), "the clear-all control never shakes");
    NFBBurstEffectInput hidden = in;
    hidden.windowVisible = false;
    check(!NFBBurstShouldShake(hidden) && !NFBBurstShouldScroll(hidden),
        "a hidden column runs neither effect");
    check(NFBBurstShouldScroll(in) == false, "a visible row is not scrolled");
    NFBBurstEffectInput offscreen = in;
    offscreen.rowVisible = false;
    check(NFBBurstShouldScroll(offscreen), "an offscreen row is scrolled into view");
}

static void testFavoriteDrag(void) {
    // Middle of the list, nothing to auto-scroll: no idle clock at all.
    NFBFavoriteDragInput middle = {true, 200, 300, 1200, 100, false};
    check(!NFBFavoriteIdleClockActive(middle, 44), "no clock outside the edge zones");
    check(!NFBFavoriteEdgeNeedsMove(middle), "the clock does nothing outside the zones");
    // Top edge with room to scroll up (offset > 0): clock runs.
    NFBFavoriteDragInput top = {true, 10, 300, 1200, 100, false};
    check(NFBFavoriteIdleClockActive(top, 44), "top edge with room starts the clock");
    check(NFBFavoriteEdgeNeedsMove(top), "top edge keeps moving every frame");
    // Top edge already at the very top: one frame source only (the finger).
    NFBFavoriteDragInput topAtZero = {true, 10, 300, 1200, 0, false};
    check(!NFBFavoriteIdleClockActive(topAtZero, 44), "top edge at offset 0 needs no clock");
    NFBFavoriteDragInput topAtZeroMoved = topAtZero;
    topAtZeroMoved.fingerMoved = true;
    check(NFBFavoriteEdgeNeedsMove(topAtZeroMoved), "a moved finger still moves the row");
    NFBFavoriteDragInput bottom = {true, 290, 300, 1200, 800, false};
    check(NFBFavoriteIdleClockActive(bottom, 44) && NFBFavoriteEdgeNeedsMove(bottom),
        "bottom edge with room starts the clock");
    NFBFavoriteDragInput bottomEnd = {true, 290, 300, 1200, 900, false};
    check(!NFBFavoriteIdleClockActive(bottomEnd, 44), "bottom edge at the end needs no clock");
    NFBFavoriteDragInput shortList = {true, 5, 300, 200, 0, false};
    check(!NFBFavoriteIdleClockActive(shortList, 44), "a list that fits never auto-scrolls");
    NFBFavoriteDragInput idle = {false, 5, 300, 1200, 0, false};
    check(!NFBFavoriteIdleClockActive(idle, 44), "no clock without a drag");
    // Half-open edge zones: exactly 44pt is no longer the zone.
    NFBFavoriteDragInput boundary = {true, 44, 300, 1200, 100, false};
    check(!NFBFavoriteIdleClockActive(boundary, 44), "edge boundary is half-open");
}

static void testLatestPendingMetric(void) {
    NFBRailMetricQueue q = NFBRailMetricQueueLoaded(NFBRailMetricNoRecord(), false);
    NFBRailMetric a = metric(100, 48, 390), b = metric(104, 48, 390), c = metric(108, 48, 390);
    check(NFBRailMetricQueueOffer(&q, a), "A starts the debounce clock");
    check(!NFBRailMetricQueueOffer(&q, b), "B joins the running clock");
    check(!NFBRailMetricQueueOffer(&q, c), "C joins the running clock");
    NFBRailMetric out = NFBRailMetricNoRecord();
    check(NFBRailMetricQueueDrain(&q, &out), "the clock has a pending metric");
    check(NFBRailMetricEqual(out, c), "A,B,C => C is written, not the first captured");
    NFBRailMetricQueueCommitted(&q, out);
    // Returning to the committed geometry: nothing to write, no clock.
    check(!NFBRailMetricQueueOffer(&q, c), "equal to disk needs no write");
    NFBRailMetricQueueCommitted(&q, b);
    // Invalid geometry is ignored and never cancels a pending valid write.
    check(NFBRailMetricQueueOffer(&q, a), "a real change starts a new clock");
    NFBRailMetricQueueCommitted(&q, a);
    NFBRailMetric bad = metric(-5, 48, 390);
    check(!NFBRailMetricQueueOffer(&q, bad), "unusable geometry is ignored");
    check(q.pending, "an unusable offer keeps the pending write");
    NFBRailMetric nan = metric(NAN, 48, 390);
    check(!NFBRailMetricQueueOffer(&q, nan), "NaN geometry is ignored");
    NFBRailMetric tiny = metric(10, 2, 390);
    check(!NFBRailMetricQueueOffer(&q, tiny), "an impossible icon size is ignored");
    // Still pending after the invalid offers: it is the same write, no new clock.
    check(!NFBRailMetricQueueOffer(&q, a), "the pending write already holds A");
    check(q.pending, "A is still the pending write");
    // With an empty clock a valid change starts it again.
    {
        NFBRailMetric drained = NFBRailMetricNoRecord();
        NFBRailMetricQueueDrain(&q, &drained);
    }
    // Invalid while valid is pending: the pending write survives untouched.
    check(NFBRailMetricQueueOffer(&q, b), "B starts a clock");
    NFBRailMetricQueueOffer(&q, bad);
    NFBRailMetricQueueDrain(&q, &out);
    check(NFBRailMetricEqual(out, b), "an invalid offer does not replace the pending metric");
    check(!q.pending, "the clock is consumed");
    check(!NFBRailMetricQueueDrain(&q, &out), "an empty clock yields nothing");
}

// Column slide + keyboard visibility (rapid show/hide flashing).
static void testColumnSlide(void) {
    // Duplicates are no-ops: a repeated request for the committed state never
    // starts a slide, and an idle column that already matches stays untouched.
    check(!NFBColumnSlideNeeded(true, true), "repeat off-screen request is not a new slide");
    check(!NFBColumnSlideNeeded(false, false), "repeat on-screen request is not a new slide");
    check(NFBColumnSlideNeeded(true, false), "hide from a shown column slides");
    check(NFBColumnSlideNeeded(false, true), "show from a parked column slides");
    // Idle is only the settled, committed state; a slide in flight is never idle,
    // so a reversal is allowed to interrupt it.
    check(NFBColumnMotionIdle(false, true, true, true, false), "a visible settled column at identity is idle");
    check(NFBColumnMotionIdle(false, true, true, false, true), "a hidden column at identity is idle");
    check(!NFBColumnMotionIdle(true, true, true, false, false), "a slide in flight is not idle");
    check(NFBColumnMotionIdle(false, true, true, true, true), "a hidden settled column is idle (park flag is bookkeeping)");
    // Reduce motion / no root never touched the transform: the identity read is
    // meaningless, the hidden flag is the whole state.
    check(NFBColumnMotionIdle(false, false, false, false, true), "hidden without touch state is idle");
    check(!NFBColumnMotionIdle(false, false, false, false, false), "visible without touch state is not idle");
    // Reveal start: only a truly parked column enters from the edge.
    check(NFBColumnRevealStartAway(true, true, true), "parked at identity enters from the edge");
    check(!NFBColumnRevealStartAway(true, false, true), "mid-slide reversal keeps its position");
    check(!NFBColumnRevealStartAway(true, true, false), "a column that is not parked never snaps away");
    check(!NFBColumnRevealStartAway(false, true, true), "unknown transform never snaps away");
    // Completions: the latest token wins, and only for its own direction.
    check(NFBColumnCompletionApplies(7, 7, true, true), "latest hide completion applies");
    check(!NFBColumnCompletionApplies(6, 7, true, true), "an old completion is ignored");
    check(!NFBColumnCompletionApplies(7, 7, false, true), "a hide completion cannot commit a revealed column");
    check(!NFBColumnCompletionApplies(7, 7, true, false), "a reveal completion cannot commit a hidden column");
    check(NFBColumnCompletionApplies(8, 8, false, false), "latest reveal completion applies");
    check(NFBColumnTransformMatches(false, false) && NFBColumnTransformMatches(true, true),
          "a completion accepts the transform its slide was built from");
    check(!NFBColumnTransformMatches(false, true), "a rebuilt render tree is not committed over");
}

static void testKeyboardState(void) {
    NFBKeyboardTrack t = {false, false, false};
    // Show sequence: Will wins immediately; the duplicate DidShow does not restart.
    t = NFBKeyboardShow(t, false);
    check(t.notified && !t.hiddenSince, "WillShow marks the keyboard up");
    t = NFBKeyboardShow(t, false);
    check(t.notified, "duplicate DidShow keeps it up");
    check(NFBKeyboardCombined(t, false, false), "a notified keyboard is visible without probes");
    // Hide: WillHide starts the collapse; a second WillHide is a duplicate.
    check(!NFBKeyboardWillHideIsDuplicate(t), "first WillHide is accepted");
    t = NFBKeyboardWillHide(t);
    check(!t.notified && t.hiddenSince, "WillHide announces the collapse");
    check(!NFBKeyboardCombined(t, true, true), "during the grace window the probes are muted");
    check(NFBKeyboardCombined(t, true, false), "after the grace window a still-up probe wins");
    check(NFBKeyboardWillHideIsDuplicate(t), "duplicate WillHide is ignored");
    check(NFBKeyboardDidShowIsDuplicate(t), "a DidShow after WillHide is a duplicate");
    bool confirmed = false;
    t = NFBKeyboardDidHide(t, &confirmed);
    check(confirmed && !t.hiddenSince && !t.notified, "DidHide confirms the announced hide");
    check(!NFBKeyboardCombined(t, false, false), "a confirmed hide is down");
    check(NFBKeyboardCombined(t, true, false), "an app keyboard with no notification still shows through the probe");
    // Remote-only: no notification at all, the probe alone recovers and releases.
    NFBKeyboardTrack remote = {false, false, false};
    check(NFBKeyboardCombined(remote, true, false), "probe-only keyboard is visible");
    check(!NFBKeyboardCombined(remote, false, false), "probe-only keyboard releases when the probe says down");
    // Latest wins: a new WillShow outranks a DidHide still travelling from the
    // previous keyboard (stale DidHide must not clear the new show).
    NFBKeyboardTrack stale = {false, false, false};
    stale = NFBKeyboardDidHide(stale, &confirmed);
    check(!confirmed && stale.staleDidHide && !stale.notified, "unannounced DidHide is stale and changes nothing");
    stale.notified = true; stale.staleDidHide = false;   // a newer WillShow just landed
    stale = NFBKeyboardDidHide(stale, &confirmed);
    check(!confirmed && stale.notified, "a stale DidHide does not clear a newer show");
    // Show/hide/show/hide rapid sequence settles on the latest intent.
    NFBKeyboardTrack rapid = {false, false, false};
    rapid = NFBKeyboardShow(rapid, false);
    rapid = NFBKeyboardWillHide(rapid);
    // The DidShow that follows the announced hide is a duplicate and must not
    // restart anything ...
    rapid = NFBKeyboardShow(rapid, NFBKeyboardDidShowIsDuplicate(rapid));
    check(!rapid.notified && rapid.hiddenSince, "a duplicate DidShow does not restart the announced hide");
    // ... a real WillShow does, and it also cancels the probe grace (the caller
    // resets the hidden-since stamp, so no grace window remains).
    rapid = NFBKeyboardShow(rapid, false);
    check(rapid.notified && !rapid.hiddenSince, "a show during a hide announcement settles up");
    check(NFBKeyboardCombined(rapid, false, NFBKeyboardHiddenGrace(1.0, 0.0)), "a new show cancels the hide grace");
    rapid = NFBKeyboardWillHide(rapid);
    rapid = NFBKeyboardDidHide(rapid, &confirmed);
    check(confirmed && !rapid.notified, "the final hide settles down");
    // Probe contradiction: a probe still up right after WillHide is muted for the
    // grace window and only then counted; a probe already down never blocks it.
    NFBKeyboardTrack contradiction = NFBKeyboardWillHide((NFBKeyboardTrack){false, false, false});
    check(!NFBKeyboardCombined(contradiction, true, NFBKeyboardHiddenGrace(0.2, 0.1)),
          "contradicting probe is muted inside the grace window");
    check(NFBKeyboardCombined(contradiction, true, NFBKeyboardHiddenGrace(0.6, 0.1)),
          "the same probe settles up once the window expires");
    check(!NFBKeyboardHiddenGrace(0.0, 0.0), "no hide announcement means no grace window");
    check(NFBKeyboardHiddenGrace(0.4, 0.01) && !NFBKeyboardHiddenGrace(0.46, 0.01),
          "the grace window is 0.45s");
}


static void testProbeReuse(void) {
    double now = 100.0;
    NFBProbeStamp none = {false, false, NULL, 0};
    int roundA = 1, roundB = 2;
    check(!NFBProbeReusable(none, &roundA, 0, now), "an unrun probe is never reused");
    NFBProbeStamp stamp = NFBProbeRecord(none, true, &roundA, now);
    check(NFBProbeReusable(stamp, &roundA, 0, now + 0.001), "same round is reused");
    check(!NFBProbeReusable(stamp, &roundB, 0, now + 0.05), "next round probes again");
    check(!NFBProbeReusable(stamp, NULL, 0, now), "without a round identity nothing is reused");
    check(!NFBProbeReusable(stamp, &roundA, now + 0.2, now), "a late retry suppresses reuse");
    NFBProbeStamp nilAnswer = NFBProbeRecord(stamp, false, &roundA, now);
    check(!NFBProbeReusable(nilAnswer, &roundA, 0, now), "a nil answer is never reused");
}

static void testTickReconcile(void) {
    NFBTickState base = {"com.example.app", false, 2, false, false, false, false, false, true};
    check(!NFBTickNeedsLayout(&base, &base, false, false), "an unchanged tick must not lay out");
    check(NFBTickNeedsLayout(&base, &base, true, false), "a forced refresh always lays out");
    check(NFBTickNeedsLayout(NULL, &base, false, false), "no previous state lays out once");
    check(NFBTickNeedsLayout(&base, &base, false, true), "the first tick lays out");
    // The frontmost app alone is an edge: entering or leaving the column.
    NFBTickState other = base; other.front = "com.example.other";
    check(NFBTickNeedsLayout(&base, &other, false, false), "a front app change lays out");
    NFBTickState none = base; none.front = NULL;
    check(NFBTickNeedsLayout(&base, &none, false, false), "front app -> no front app lays out");
    NFBTickState empty = base; empty.front = "";
    check(!NFBTickNeedsLayout(&none, &empty, false, false), "NULL and empty read as the same");
    // Home screen is state even when the front app is unreadable (NULL/empty).
    NFBTickState home = none; home.home = true;
    check(NFBTickNeedsLayout(&none, &home, false, false), "home appearing lays out");
    check(NFBTickNeedsLayout(&home, &none, false, false), "leaving home lays out");
    // A badge count that changes without a new record.
    NFBTickState badge = base; badge.unread = 3;
    check(NFBTickNeedsLayout(&base, &badge, false, false), "an unread count change lays out");
    NFBTickState zero = base; zero.unread = 0;
    check(NFBTickNeedsLayout(&base, &zero, false, false), "clearing unread lays out");
    // Every remaining field is compared, not assumed.
    NFBTickState lock = base; lock.locked = true;
    check(NFBTickNeedsLayout(&base, &lock, false, false), "lock lays out");
    NFBTickState keyboard = base; keyboard.keyboard = true;
    check(NFBTickNeedsLayout(&base, &keyboard, false, false), "keyboard lays out");
    NFBTickState expanded = base; expanded.expanded = true;
    check(NFBTickNeedsLayout(&base, &expanded, false, false), "expand/fold lays out");
    NFBTickState split = base; split.split = true;
    check(NFBTickNeedsLayout(&base, &split, false, false), "split lays out");
    NFBTickState incomplete = base; incomplete.incomplete = true;
    check(NFBTickNeedsLayout(&base, &incomplete, false, false), "an incomplete layout lays out");
    NFBTickState capture = base; capture.captureHidden = false;
    check(NFBTickNeedsLayout(&base, &capture, false, false), "a privacy change lays out");
    // An identical *copy* (different storage) is still equal: by value, not by pointer.
    NFBTickState copy = base;
    char front[32] = "com.example.app";
    copy.front = front;
    check(!NFBTickNeedsLayout(&base, &copy, false, false), "equal ids from different storage lay out never");

    // Bounded reconciliation (NFBTickReconcile.h): identical state, but a full
    // layout is forced at least every NFBTickReconcileInterval seconds, so a badge
    // that changed outside our records cannot stay stale forever. The bound is
    // aggressive enough that a 2 Hz tick hits it within a few ticks, and it never
    // fires below the interval.
    check(!NFBTickReconcileDue(0.5), "half a second of identical state does not force a layout");
    check(!NFBTickReconcileDue(1.999), "just under the bound still dedupes");
    check(NFBTickReconcileDue(NFBTickReconcileInterval), "the bound forces a layout");
    check(NFBTickReconcileDue(5.0), "a long quiet stretch forces one at every tick after the bound");
    check(NFBTickReconcileInterval <= 2.0, "the backstop is at most 2s, not a nominal guard");
    // A quiet stretch: the tick counts from the last real layout, which it stamps
    // itself when the backstop forces one, so 10 ticks over 5s lay out 2 times
    // (t=2.0 and t=4.0) instead of 10.
    int forced = 0;
    double lastLayout = 0;
    for (int tick = 1; tick <= 10; ++tick) {
        double now = tick * 0.5;
        if (NFBTickReconcileDue(now - lastLayout)) { ++forced; lastLayout = now; }
    }
    check(forced == 2, "a 10-tick (5s) quiet stretch forces exactly 2 full layouts");
    // `forced` (the tick's own dirty state) and the backstop are independent reasons.
    check(NFBTickNeedsLayout(&base, &base, true, false), "the reconcile reason alone lays out");
}

static void testFixedBackgroundSections(void) {
    for (int d = 32; d <= 56; d += 8) {
        double side = d + 14, step = d + 9;
        for (unsigned long unread = 0; unread < 8; ++unread) {
            NFBEdgeSections p = NFBEdgeSectionLayout(4000, side, step, unread, 6);

            if (unread) check(fabs(p.unreadHeight - NFBEdgeViewportHeight(unread, NFBUnreadVisibleRows, side, step)) < 0.01,
                              "unread viewport shows one row per app up to three");
            check(fabs(p.backgroundHeight - NFBEdgeViewportHeight(6, NFBBackgroundVisibleRows, side, step)) < 0.01,
                  "background viewport shows one row per app up to four");
            if (unread) {
                check(p.backgroundOffset >= p.unreadHeight + 9 - 0.01,
                      "with unread present the two viewports keep their 9pt gap");
            } else {
                check(p.backgroundOffset >= p.unreadHeight - 0.01,
                      "an empty unread viewport does not overlap the backgrounds");
            }
        }
        for (unsigned long n = 1; n <= 4; ++n) {
            NFBEdgeSections shrink = NFBEdgeSectionLayout(4000, side, step, 0, n);
            check(fabs(shrink.backgroundHeight - NFBEdgeRowsHeight(n, side, step)) < 0.01,
                  "background viewport grows one row per app until the cap");
        }
        NFBEdgeSections empty = NFBEdgeSectionLayout(4000, side, step, 0, 6);
        check(empty.backgroundOffset == 0 && empty.unreadHeight == 0,
              "without unread the background viewport starts at the top");
        NFBEdgeSections noBg = NFBEdgeSectionLayout(4000, side, step, 5, 0);
        check(noBg.backgroundHeight == 0, "an empty background group reserves no space");
        double tight = NFBEdgeRowsHeight(4, side, step) + 9;
        NFBEdgeSections squeezed = NFBEdgeSectionLayout(tight, side, step, 5, 6);
        check(fabs(squeezed.backgroundHeight - NFBEdgeViewportHeight(6, NFBBackgroundVisibleRows, side, step)) < 0.01,
              "backgrounds keep their capped viewport when the budget is tight");
        check(squeezed.totalHeight <= tight + 0.01, "fixed viewports stay inside the budget");
    }
}

static void testSplitRowCap(void) {
    double side = 62, step = 57;
    NFBContainerHeights seven = NFBFitContainersCapped(2000, side, step, 0, 7, 3);
    NFBContainerHeights three = NFBFitContainersCapped(2000, side, step, 0, 3, 3);
    check(fabs(seven.regular - three.regular) < 0.01,
          "a long list shows the same height as three rows");
    NFBContainerHeights splitFour = NFBFitContainersCapped(510, side, step, 8, 6, 4);
    check(fabs(splitFour.regular - (3 * step + side)) < 0.01, "split shows four background icons with eight favorites and room for four");
    check(fabs(three.regular - (2 * step + side)) < 0.01, "three rows means two steps plus one icon");
    NFBContainerHeights two = NFBFitContainersCapped(2000, side, step, 0, 2, 3);
    check(two.regular < three.regular, "fewer apps still take less height");
    NFBContainerHeights uncapped = NFBFitContainersCapped(2000, side, step, 0, 7, 0);
    check(uncapped.regular <= 2 * step + side + 0.01,
          "without a cap the shared two-row limit still applies");
}

static void testBackgroundRowTop(void) {
    double step = 57;
    // index 0 (oldest) is at the bottom of the content, the newest at the top.
    check(NFBBackgroundRowTop(6, 0, step) == 5 * step, "index 0 sits at the content bottom");
    check(NFBBackgroundRowTop(6, 5, step) == 0, "the last index is the content top");
    check(NFBBackgroundRowTop(6, 5, step) < NFBBackgroundRowTop(6, 0, step),
          "a newer app is higher up the content");
    // Scrolling to a newer (higher) row decreases the offset.
    double content = 6 * 57 + 62;
    double newest = NFBBackgroundScrollTarget(NFBBackgroundRowTop(6, 5, step), 62, 204, 200, content);
    double oldest = NFBBackgroundScrollTarget(NFBBackgroundRowTop(6, 0, step), 62, 204, 200, content);
    check(newest < oldest, "a newer app scrolls upward, not downward");
    check(newest == 0, "the newest row lands on the content top");
}

static void testBackgroundScrollTarget(void) {
    // A fully visible row is never moved, whatever the current offset is.
    check(NFBBackgroundRowFullyVisible(100, 62, 80, 300), "row inside the viewport is visible");
    check(!NFBBackgroundRowFullyVisible(300, 62, 0, 300), "row crossing the bottom edge is not visible");
    check(!NFBBackgroundRowFullyVisible(10, 62, 80, 300), "row above the viewport is not visible");
    double content = 6 * 57 + 62;
    check(NFBBackgroundScrollTarget(150, 62, 100, 200, content) == 100,
          "an already visible row keeps the offset");
    // Content is 404 tall with a 200 viewport, so the last page starts at 204:
    // a "400" request is clamped there, never past the scroll range.
    check(NFBBackgroundScrollTarget(400, 62, 0, 200, content) == 204,
          "a row below the viewport scrolls to it within the scroll range");
    check(NFBBackgroundScrollTarget(150, 62, 0, 200, content) == 150,
          "a row below the viewport but inside range scrolls to its top");
    double top = NFBBackgroundScrollTarget(10, 62, 300, 200, content);
    check(top >= 0 && top <= NFBBackgroundScrollTarget(0, 0, 0, 200, content), "an above row scrolls back");
    check(fabs(NFBBackgroundBottomTarget(content, 200) - (content - 200)) < 0.01,
          "bottom target lands on the last page");
    check(NFBBackgroundBottomTarget(100, 200) == 0, "content shorter than the viewport stays at zero");
    // A row taller than the viewport still resolves to a real offset inside the range.
    double tall = NFBBackgroundScrollTarget(0, 400, 0, 200, 1000);
    check(tall >= 0 && tall <= 800, "oversized row target stays inside the scroll range");
}

int main(void) {
    testBackgroundScrollTarget();
    testBackgroundRowTop();
    check(fabs(NFBSharedRailOffset97(83.2,41.6,57,500)-114)<.001,"same third row across widths");
    check(fabs(NFBSharedRailOffset97(85.5,57,41.6,500)-62.4)<.001,"fractional scroll roundtrip");
    check(NFBSharedRailOffset97(199,42,42,120)==120,"clamp after closing apps");
    check(NFBSharedRailOffset97(199,0,42,120)==0,"fresh viewport starts at top");
    testSplitRowCap();
    testFixedBackgroundSections();
    testDesktopActionAnimation();
    testBurst();
    testFavoriteDrag();
    testLatestPendingMetric();
    testTickReconcile();
    testProbeReuse();
    testColumnSlide();
    testKeyboardState();
    if (failures) {
        printf("FAIL: %d policy checks\n", failures);
        return 1;
    }
    printf("PASS: layout/burst/drag/metric/tick/probe/column/keyboard policies\n");
    return 0;
}
