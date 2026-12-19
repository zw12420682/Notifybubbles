# Lite 0.49.63 default split size

Based on Lite62/3eb2b06. Adds DefaultSplitSizePercent slider 30..100, default70, same preference domain. Uses existing ABI-checked Open visualScale path; no aspect ratio or virtual scene changes.

Read preference once per newly observed window and capture value for bounded launch attempts. Weak window set marks first successful native layout; subsequent observations, switching back and keyboard restore rechecks cannot reapply initial size/placement to that same object. Landscape, mini, transitioning and keyboard-visible windows rejected/deferred. The existing bounded startup correction window remains; no permanent size polling or live resize from changing slider. Open's own minimum/maximum clamp may affect actual visible size. A reopened app using an identical recycled window object is deliberately treated as existing rather than risk overwriting manual sizing.

Preserve62: moved pane uses ordinary edge presentation; actual Open pane not closed; corner return restores split rail; native multi hides whole plugin rail; no movie/desktop hosting/system ratio.

Tests: portable clamp/NaN settings contract, first-application consumption guards, previous full regression, UIKit native multi/swipe and actual Theos compile. Device acceptance still required: default70 initial open, slider30/100 new apps, manual resize then keyboard roundtrip/switch-back not reset, setting change doesn't resize current app, mini/landscape/native multi unaffected. Runtime tests do not establish actual Open scale clamp on device.
