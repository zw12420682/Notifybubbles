# Lite 0.49.65 trial

Based64/4e644bf. Swap columns: existing right background+notification list becomes left, favorites right. House above left; dedicated chevron fold above right favorites. Both lists retain original membership and scrolling.

Fold action sets presentation-only dualUserFolded and edgeExpanded=NO. Does not close Open, kill app, invoke orange action or enter full stow. Standard edge unfold clears flag and restores corner split/two-column presentation when space permits. Flag clears when actual lower attachment disappears. Multi hides whole plugin window; lock/master/privacy gates unchanged.

Edge visual budget max34pt, independent of 48pt ordinary split plan and historical cached split metrics; clamp cache to34. No record fallback also34. Full-stow tile image frame reasserted34 inside48pt handle in case bubble subview layout changes it. This is a code-level correction for large edge visuals; no device log establishing one unique cause of user's screenshot.

25 portable scripts plus existing UIKit native multi/swipe and actual build required. Device: two columns left backgrounds/right favorites; favorites-top chevron folds to ordinary edge without moving/closing app; edge tap/left swipe restores; no extra permanently visible fold button in edge/single-column; edge icons no longer 48pt after large-space split; native multi hides all; previous default size, first landscape safe top and moved-away mode retained. CI is not a real-device validation.
