# Full 0.49.71 no-upscale trial

Based70/8f03139 diagnostic with full69 behavior retained except movie planner now caps absolute outer scale at1.0. Device evidence DD40D055 same upper object bounds shrink320->263->216 while transforms rise1.218->1.483->1.806. Target rendered outer frame stayed390x219, so do not misdescribe as progressively growing outer frame; visible content zoom likely scene/container mapping interaction.

This conservative correction stops enlargement above native outer bounds, rather than repeatedly compensating native frame rewrites with larger transforms. Video may remain narrower than screen (e.g.320pt instead of390) when native scale is smaller; centered horizontally and bottom-aligned above lower pane as before. Oversized native windows still shrink-to-fit. No native visualScale/scene size writes or hook guesses. Restart SpringBoard/install into clean session before test: old running inflated scene state is not repaired by editing its bounds.

Production planner regression repeats50 frame-rewrite cycles and asserts no outer enlargement; existing portable suite/ UIKit regression/real package compile separate. Does not prove Open internal video content maps correctly under all shrinking cases. Does not fix lower opening intermediate valid sizes, early completion or all positioning errors. Keep debug chain for before/after validation. No Lite/native-auto-multi/PiP introduced, desktop original footprint untouched.

Device: open movie fresh, switch lower apps10 times, confirm content no cumulative zoom; video may be smaller by design. Check keyboard shrink, lower close desktop, rotate/mini restore. If enlarging still occurs with transform<=1, need inspect native content-size synchronization, not raise cap or restore repeated external enlargement.
