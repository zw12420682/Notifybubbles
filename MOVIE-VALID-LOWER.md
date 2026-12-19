# 0.49.69 Full trial

Based exclusively on66/b8f21aa. No native automatic multiscreen/pause or Lite features.

Evidence DB6BD33A pid30310: keyboard lower0,151,390,693 alternates with offscreen -27.3,199.51,390,693 during native transitions.66 rejects latter and video falls back to standard lower, causing avoidable 390x219.5 vs261x147 fit jumps.

Narrow change: each upper movie record caches a validated lower CGRect in its existing parent coordinate system with weak lower object/parent/host and area identity. Valid live samples still win. Invalid sample for same identity reuses last valid lower instead of substituting standard desktop. New lower identity without any valid geometry defers fitting, not guessing from old app. Parent/orientation record recreation, no lower, movie exit/lock teardown naturally discard cache. Desktop anchor, .86 defaults and existing layout ownership unchanged.

Limitations: no stabilization of alternating but individually valid native geometry; keyboard notification/native geometry timing remains asynchronous. Does not fix underlying offscreen native pane, parent transform mismatch, early initial-placement completion or orientation/mode classification. Deferring new lower preserves previously rendered upper until valid sample; this is not proof overlap impossible. User-reported huge app screenshots are not fully explained or claimed fixed. Retained lower must be validated on real device; not a permanent native layout correction.

Tests: existing full portable suite, exact device geometry acceptance/rejection C samples, source guards for identity/parent/host/area isolation. Existing UIKit integration does not dynamically exercise new production movie fit cache because private Open is absent. Real Theos compile/package check required separately; actual device acceptance still required. Test keyboard show/hide with same pane, app switch, lower close desktop fallback, rotation/mini and lock. Look for movie-fit retained/defer logs alongside actual frame and video target.
